"""Exports the JIT-MPE streaming step (system S): flat weights for the C step, Core ML and TFLite forms.

From PyTorch (needs torch, onnx, onnxruntime, soundfile, coremltools, tensorflow and github.com/Frieve-A/jit-mpe
installed, pip install -e .):

    python tool/export_mpe.py --out assets/mpe                    every form, calibration, head selection
    python tool/export_mpe.py --fixture test/fixtures/mpe         test wav and its PyTorch reference

Without torch, from an exported ONNX step or from the flat weights (needs numpy; onnx and onnxruntime to read an
ONNX, coremltools for --coreml, tensorflow for --tflite):

    python tool/export_mpe.py --from jit_mpe_s.onnx --out assets/mpe [--coreml] [--tflite]
    python tool/export_mpe.py --from assets/mpe/jit_mpe_s.weights --out assets/mpe --coreml --tflite

The step: x [2, 300] (short, long asymmetric window features of one hop, not standardised) and the state s0..s8
-> presence logits [88, 5] and the new state. The ONNX form has a leading 1 on each. Feed each state output back
as the same input.

jit_mpe_s.weights (read by src/mpe_cpu.c): magic 'MPEW', uint32 version, uint32 float count, uint32 0, then
little-endian float32 tensors in LAYOUT order.
"""
import argparse
import json
import shutil
import struct
import tempfile
from pathlib import Path

import numpy as np

EVERY = 5  # reference rows kept
VERSION = 1
BANDS, NOTES, C, D, R, H, HEADS = 300, 88, 24, 64, 16, 64, 5
DILATIONS = (1, 1, 2, 4, 8, 16, 32, 64)
HARMONICS = (0.5, 1, 1.5) + tuple(range(2, 17))
HARMONIC_BANDS = tuple(1 + int(np.floor(36 * np.log2(h) + 0.5)) for h in HARMONICS)
OFFSETS = (0, 1, -1, 2, -2, 5, -5, 7, -7, 12, -12, 19, -19, 24, -24)
STATE = [(2, 2, BANDS)] + [(C, 2, BANDS)] * 7 + [(NOTES, H)]

LAYOUT = [('mean', (2, BANDS)), ('std', (2, BANDS)), ('conv0.w', (C, 2, 3, 7)), ('conv0.b', (C,))]
for _i in range(1, 8):
    LAYOUT += [(f'dw{_i}.w', (C, 3, 7)), (f'dw{_i}.b', (C,)), (f'pw{_i}.w', (C, C)), (f'pw{_i}.b', (C,))]
LAYOUT += [('gather.w', (len(HARMONICS), C, D)), ('gather.b', (D,)), ('note.b', (NOTES, D)),
           ('interval.w', (len(OFFSETS), D, R)), ('interval.b', (R,)), ('interval_out.w', (R, D)),
           ('interval_out.b', (D,)), ('norm.w', (D,)), ('norm.b', (D,)),
           ('gru.w', (3 * H, D)), ('gru.r', (3 * H, H)), ('gru.wb', (3 * H,)), ('gru.rb', (3 * H,)),
           ('presence.w', (HEADS, H)), ('presence.b', (HEADS,)), ('presence_bias', (NOTES, HEADS))]


def weights_from_onnx(path):
    """The LAYOUT tensors of an exported ONNX step. GRU gates stay in ONNX order (z, r, n), the reset applied
    after the recurrent product (linear_before_reset)."""
    import onnx
    from onnx import numpy_helper
    g = onnx.load(str(path)).graph
    init = {t.name: numpy_helper.to_array(t) for t in g.initializer}
    e = 'model.encoder.'
    w = {'mean': init[e + 'affine.mean'], 'std': init[e + 'affine.std'],
         'conv0.w': init[e + 'layers.0.weight'], 'conv0.b': init[e + 'layers.0.bias']}
    for i in range(1, 8):
        w[f'dw{i}.w'] = init[f'{e}layers.{i}.dw.weight']
        w[f'dw{i}.b'] = init[f'{e}layers.{i}.dw.bias']
        w[f'pw{i}.w'] = init[f'{e}layers.{i}.pw.weight']
        w[f'pw{i}.b'] = init[f'{e}layers.{i}.pw.bias']
    w['gather.w'], w['gather.b'] = init[e + 'gather_weight'], init[e + 'gather_bias']
    interval, note, out = [], None, None
    for n in g.node:
        attrs = {a.name: onnx.helper.get_attribute_value(a) for a in n.attribute}
        for name in n.input:
            a = init.get(name)
            if a is None or name.startswith('model.'):
                continue
            # Unnamed constants in graph order: the interval taps follow OFFSETS.
            if n.op_type == 'Gemm' and a.shape == (D, R):
                interval.append(a)
            elif n.op_type == 'Add' and a.shape == (NOTES, 1, D):
                note = a
            elif n.op_type == 'MatMul' and a.shape == (R, D):
                out = a
        if n.op_type == 'GRU':
            assert attrs.get('linear_before_reset') == 1 and attrs['hidden_size'] == H
            w['gru.w'], w['gru.r'] = init[n.input[1]][0], init[n.input[2]][0]
            w['gru.wb'], w['gru.rb'] = np.split(init[n.input[3]][0], 2)
        if n.op_type == 'LayerNormalization':
            assert abs(attrs['epsilon'] - 1e-5) < 1e-9
    assert len(interval) == len(OFFSETS) and note is not None and out is not None
    w['note.b'], w['interval.w'], w['interval.b'] = note, np.stack(interval), init[e + 'interval_bias']
    w['interval_out.w'], w['interval_out.b'] = out, init[e + 'interval_out.bias']
    w['norm.w'], w['norm.b'] = init[e + 'norm.weight'], init[e + 'norm.bias']
    w['presence.w'], w['presence.b'] = init['model.presence.weight'], init['model.presence.bias']
    w['presence_bias'] = init['model.presence_bias']
    return {k: w[k].reshape(shape).astype(np.float32) for k, shape in LAYOUT}


def write_weights(w, path):
    flat = np.concatenate([w[k].ravel() for k, _ in LAYOUT]).astype('<f4')
    path.write_bytes(b'MPEW' + struct.pack('<III', VERSION, flat.size, 0) + flat.tobytes())
    print(f'weights: {path} {flat.size} floats')


def read_weights(path):
    raw = Path(path).read_bytes()
    version, count, _ = struct.unpack('<III', raw[4:16])
    assert raw[:4] == b'MPEW' and version == VERSION
    flat, w, at = np.frombuffer(raw[16:], '<f4', count), {}, 0
    for k, shape in LAYOUT:
        n = int(np.prod(shape))
        w[k], at = flat[at:at + n].reshape(shape), at + n
    assert at == count
    return w


def zero_state():
    return [np.zeros(s, np.float32) for s in STATE]


def _sigmoid(x):
    return 1 / (1 + np.exp(-x))


def step(w, x, state):
    """The step in numpy, float64 inside: x [2, 300] -> logits [88, 5] and the new state."""
    conv, h = state[:8], state[8].astype(np.float64)
    a = (x - w['mean']) / w['std']
    new = []
    for i in range(8):
        d = DILATIONS[i]
        frames = np.concatenate([conv[i], a[:, None]], 1).astype(np.float64)
        new.append(frames[:, 1:].astype(np.float32))
        padded = np.pad(frames, ((0, 0), (0, 0), (3 * d, 3 * d)))
        taps = np.stack([padded[:, :, k * d:k * d + BANDS] for k in range(7)], 2)  # [Cin, 3, 7, 300]
        if i == 0:
            a = np.maximum(np.einsum('ctkf,octk->of', taps, w['conv0.w']) + w['conv0.b'][:, None], 0)
        else:
            y = np.einsum('ctkf,ctk->cf', taps, w[f'dw{i}.w']) + w[f'dw{i}.b'][:, None]
            a = a + np.maximum(w[f'pw{i}.w'] @ y + w[f'pw{i}.b'][:, None], 0)
    v = np.zeros((NOTES, D))
    for k, s in enumerate(HARMONIC_BANDS):
        for p in range(NOTES):
            if 0 <= s + 3 * p < BANDS:
                v[p] += a[:, s + 3 * p] @ w['gather.w'][k]
    v = np.maximum(v + w['gather.b'] + w['note.b'], 0)
    m = np.zeros((NOTES, R))
    for k, o in enumerate(OFFSETS):
        for p in range(NOTES):
            if 0 <= p + o < NOTES:
                m[p] += v[p + o] @ w['interval.w'][k]
    m = np.maximum(m + w['interval.b'], 0)
    v = v + m @ w['interval_out.w'] + w['interval_out.b']
    mu, var = v.mean(1, keepdims=True), v.var(1, keepdims=True)
    v = (v - mu) / np.sqrt(var + 1e-5) * w['norm.w'] + w['norm.b']
    gi, gh = v @ w['gru.w'].T + w['gru.wb'], h @ w['gru.r'].T + w['gru.rb']
    z, r = _sigmoid(gi[:, :H] + gh[:, :H]), _sigmoid(gi[:, H:2 * H] + gh[:, H:2 * H])
    n = np.tanh(gi[:, 2 * H:] + r * gh[:, 2 * H:])
    h = (1 - z) * n + z * h
    logits = h @ w['presence.w'].T + w['presence.b'] + w['presence_bias']
    return logits.astype(np.float32), new + [h.astype(np.float32)]


def check_weights(onnx_path, w, rows=40):
    """Largest difference between the numpy step on the flat weights and ONNX Runtime over random features."""
    import onnxruntime
    session = onnxruntime.InferenceSession(str(onnx_path))
    rng = np.random.default_rng(3)
    ours, theirs, worst = zero_state(), zero_state(), 0.0
    for _ in range(rows):
        x = (rng.random((2, BANDS)) * 6).astype(np.float32)
        got, ours = step(w, x, ours)
        feeds = {'x': x[None, None], **{f's{i}': s[None] for i, s in enumerate(theirs)}}
        want, *theirs = session.run(None, feeds)
        theirs = [s[0] for s in theirs]
        worst = max(worst, float(np.abs(got - want).max()))
    print(f'numpy step vs onnx max abs diff {worst:.2e}')
    return worst


def _mil_step(mb, w, x, state):
    """The step as MIL ops: x [2, 300] and the state -> logits [88, 5] and the new state."""
    conv, s8 = state[:8], state[8]
    a = mb.real_div(x=mb.sub(x=x, y=w['mean']), y=w['std'])
    new = []
    for i in range(8):
        d = DILATIONS[i]
        frames = mb.concat(values=[conv[i], mb.expand_dims(x=a, axes=[1])], axis=1)
        new.append(mb.slice_by_index(x=frames, begin=[0, 1, 0], end=[0, 3, BANDS],
                                     begin_mask=[True, False, True], end_mask=[True, False, True]))
        image = mb.expand_dims(x=frames, axes=[0])
        if i == 0:
            y = mb.conv(x=image, weight=w['conv0.w'], bias=w['conv0.b'], pad_type='custom', pad=[0, 0, 3, 3])
            a = mb.relu(x=mb.squeeze(x=y, axes=[0, 2]))
        else:
            y = mb.conv(x=image, weight=w[f'dw{i}.w'][:, None], bias=w[f'dw{i}.b'], pad_type='custom',
                        pad=[0, 0, 3 * d, 3 * d], dilations=[1, d], groups=C)
            y = mb.conv(x=y, weight=w[f'pw{i}.w'][:, :, None, None], bias=w[f'pw{i}.b'])
            a = mb.add(x=a, y=mb.relu(x=mb.squeeze(x=y, axes=[0, 2])))
    lo, hi = -min(HARMONIC_BANDS), max(HARMONIC_BANDS) + 3 * NOTES - BANDS
    padded = mb.pad(x=mb.transpose(x=a, perm=[1, 0]), pad=[lo, hi, 0, 0])
    v = None
    for k, s in enumerate(HARMONIC_BANDS):
        rows = mb.slice_by_index(x=padded, begin=[s + lo, 0], end=[s + lo + 3 * NOTES, C], stride=[3, 1])
        t = mb.matmul(x=rows, y=w['gather.w'][k])
        v = t if v is None else mb.add(x=v, y=t)
    v = mb.relu(x=mb.add(x=v, y=w['gather.b'] + w['note.b']))
    span = max(abs(o) for o in OFFSETS)
    vp = mb.pad(x=v, pad=[span, span, 0, 0])
    m = None
    for k, o in enumerate(OFFSETS):
        rows = mb.slice_by_index(x=vp, begin=[span + o, 0], end=[span + o + NOTES, D])
        t = mb.matmul(x=rows, y=w['interval.w'][k])
        m = t if m is None else mb.add(x=m, y=t)
    m = mb.relu(x=mb.add(x=m, y=w['interval.b']))
    v = mb.add(x=v, y=mb.add(x=mb.matmul(x=m, y=w['interval_out.w']), y=w['interval_out.b']))
    v = mb.layer_norm(x=v, axes=[1], gamma=w['norm.w'], beta=w['norm.b'], epsilon=1e-5)
    gi = mb.add(x=mb.matmul(x=v, y=np.ascontiguousarray(w['gru.w'].T)), y=w['gru.wb'])
    gh = mb.add(x=mb.matmul(x=s8, y=np.ascontiguousarray(w['gru.r'].T)), y=w['gru.rb'])
    gi_z, gi_r, gi_n = mb.split(x=gi, num_splits=3, axis=1)
    gh_z, gh_r, gh_n = mb.split(x=gh, num_splits=3, axis=1)
    z = mb.sigmoid(x=mb.add(x=gi_z, y=gh_z))
    r = mb.sigmoid(x=mb.add(x=gi_r, y=gh_r))
    n = mb.tanh(x=mb.add(x=gi_n, y=mb.mul(x=r, y=gh_n)))
    h = mb.add(x=n, y=mb.mul(x=z, y=mb.sub(x=s8, y=n)))
    logits = mb.add(x=mb.matmul(x=h, y=np.ascontiguousarray(w['presence.w'].T)),
                    y=w['presence.b'] + w['presence_bias'])
    return logits, new + [h]


def check_mil(w, rows=4):
    """Core ML does not run off Apple systems, so the MIL ops are checked by coremltools' own value inference
    on constant inputs, against the numpy step."""
    import coremltools as ct
    from coremltools.converters.mil import Builder as mb
    from coremltools.converters.mil.mil import types
    from coremltools.converters.mil.mil.ops.defs.iOS15.conv import conv

    def conv_value(op):
        """conv has no value inference of its own: NCHW, OIHW weights, custom pads, dilations, groups."""
        x, wt = op.x.val.astype(np.float64), op.weight.val.astype(np.float64)
        pt, pb, pl, pr = op.pad.val
        dh, dw = op.dilations.val
        g = op.groups.val
        x = np.pad(x, ((0, 0), (0, 0), (pt, pb), (pl, pr)))
        n, ci, hh, ww = x.shape
        co, cig, kh, kw = wt.shape
        oh, ow = hh - dh * (kh - 1), ww - dw * (kw - 1)
        y = np.zeros((n, co, oh, ow))
        for o in range(co):
            grp = o // (co // g)
            for i in range(cig):
                for a in range(kh):
                    for b in range(kw):
                        y[:, o] += wt[o, i, a, b] * x[:, grp * cig + i, a * dh:a * dh + oh, b * dw:b * dw + ow]
        if op.bias is not None:
            y += op.bias.val[None, :, None, None]
        return y.astype(np.float32)

    original, conv.value_inference = conv.value_inference, conv_value
    try:
        return _check_mil(mb, ct, types, w, rows)
    finally:
        conv.value_inference = original


def _check_mil(mb, ct, types, w, rows):
    rng = np.random.default_rng(9)
    ours, theirs, worst = zero_state(), zero_state(), 0.0
    for _ in range(rows):
        x = (rng.random((2, BANDS)) * 6).astype(np.float32)
        want, ours = step(w, x, ours)
        got = {}

        @mb.program(input_specs=[mb.TensorSpec(shape=(1,), dtype=types.fp32)], opset_version=ct.target.iOS16)
        def probe(unused):
            logits, new = _mil_step(mb, w, mb.const(val=x), [mb.const(val=s) for s in theirs])
            got['logits'], got['state'] = logits.val, [t.val for t in new]
            return unused

        theirs = [np.asarray(s, np.float32) for s in got['state']]
        worst = max(worst, float(np.abs(got['logits'] - want).max()))
    print(f'core ml (mil value inference) vs numpy max abs diff {worst:.2e}')
    assert worst < 1e-4


def coreml(w, out):
    """Core ML ML program of the step, state as explicit inputs and outputs (x, s0..s8 -> presence,
    s0_next..s8_next). The app's assets are flat files, so the .mlpackage directory goes into jit_mpe_s.mlpack:
    'MPEP', uint32 file count, then per file uint32 name length, the path inside the package, uint64 size, bytes.
    src/mpe_coreml.m unpacks and compiles it on the device."""
    import coremltools as ct
    from coremltools.converters.mil import Builder as mb
    from coremltools.converters.mil.mil import types

    specs = [mb.TensorSpec(shape=(2, BANDS), dtype=types.fp32)]
    specs += [mb.TensorSpec(shape=s, dtype=types.fp32) for s in STATE]

    @mb.program(input_specs=specs, opset_version=ct.target.iOS16)
    def prog(x, s0, s1, s2, s3, s4, s5, s6, s7, s8):
        logits, new = _mil_step(mb, w, x, [s0, s1, s2, s3, s4, s5, s6, s7, s8])
        outs = [mb.identity(x=logits, name='presence')]
        return tuple(outs + [mb.identity(x=t, name=f's{i}_next') for i, t in enumerate(new)])

    check_mil(w)
    model = ct.convert(prog, convert_to='mlprogram', minimum_deployment_target=ct.target.iOS16,
                       compute_precision=ct.precision.FLOAT32, compute_units=ct.ComputeUnit.ALL)
    with tempfile.TemporaryDirectory() as tmp:
        pkg = Path(tmp) / 'jit_mpe_s.mlpackage'
        model.save(str(pkg))
        files = sorted(f for f in pkg.rglob('*') if f.is_file())
        blob = b'MPEP' + struct.pack('<I', len(files))
        for f in files:
            name, data = f.relative_to(pkg).as_posix().encode(), f.read_bytes()
            blob += struct.pack('<I', len(name)) + name + struct.pack('<Q', len(data)) + data
    (out / 'jit_mpe_s.mlpack').write_bytes(blob)
    print(f'core ml: {out / "jit_mpe_s.mlpack"} {len(blob)} bytes, {len(files)} files')


def tflite(w, out, rows=20):
    """TFLite form of the step, state as explicit inputs and outputs in the order above. Every tensor is 4-D
    NHWC with batch 1 and every product a convolution, which is what the GPU delegate takes whole; the
    state is channels-last ([1, 2, 300, Cin] per conv layer, [1, 1, 300, 2] for the input) so no transpose is
    left either: the OpenGL backend has none. OpenGL also takes only per-channel constants, so the input
    comes standardised and the per-note biases come as inputs nb and pb; src/mpe_android.c does both and
    converts the state at a backend handover."""
    import tensorflow as tf

    f32 = np.float32

    def conv1x1(t, m, stride=1):
        return tf.nn.conv2d(t, m.astype(f32)[None, None], [1, 1, stride, 1], 'VALID')

    def grouped(slices, mats, stride=1):
        # Four slices per convolution, side by side in channels: a fused sum of every slice would need more
        # buffers than an OpenGL shader may bind.
        total = 0
        for g in range(0, len(slices), 4):
            t = slices[g] if g + 1 == min(g + 4, len(slices)) else tf.concat(slices[g:g + 4], 3)
            total = total + conv1x1(t, np.concatenate(mats[g:g + 4], 0), stride)
        return total

    def make(x, *state):
        conv, h, note_bias, presence_bias, half = state[:8], state[8], state[9], state[10], state[11]
        a = x
        new = []
        for i in range(8):
            d = DILATIONS[i]
            frames = tf.concat([conv[i], a], 1)  # [1, 3, 300, Cin]
            new.append(tf.slice(frames, [0, 1, 0, 0], [1, 2, BANDS, frames.shape[3]]))
            if i == 0:
                y = tf.nn.conv2d(tf.pad(frames, [[0, 0], [0, 0], [3, 3], [0, 0]]),
                                 np.transpose(w['conv0.w'], (2, 3, 1, 0)).astype(f32), 1, 'VALID')
                a = tf.nn.relu(y + w['conv0.b'].astype(f32))
            else:
                y = tf.nn.depthwise_conv2d(tf.pad(frames, [[0, 0], [0, 0], [3 * d, 3 * d], [0, 0]]),
                                           np.transpose(w[f'dw{i}.w'], (1, 2, 0))[..., None].astype(f32),
                                           [1, 1, 1, 1], 'VALID', dilations=[1, d])
                y = y + w[f'dw{i}.b'].astype(f32)
                a = a + tf.nn.relu(conv1x1(y, w[f'pw{i}.w'].T) + w[f'pw{i}.b'].astype(f32))
        # Note p reads band s + 3p of each harmonic: a 1x1 convolution with stride 3 per harmonic.
        lo, hi = -min(HARMONIC_BANDS), max(HARMONIC_BANDS) + 3 * NOTES - BANDS
        padded = tf.pad(a, [[0, 0], [0, 0], [lo, hi], [0, 0]])
        v = tf.nn.relu(note_bias + grouped(
            [tf.slice(padded, [0, 0, s + lo, 0], [1, 1, 3 * NOTES - 2, C]) for s in HARMONIC_BANDS],
            list(w['gather.w']), 3))
        span = max(abs(o) for o in OFFSETS)
        vp = tf.pad(v, [[0, 0], [0, 0], [span, span], [0, 0]])
        m = w['interval.b'].astype(f32) + grouped(
            [tf.slice(vp, [0, 0, span + o, 0], [1, 1, NOTES, D]) for o in OFFSETS], list(w['interval.w']))
        v = v + conv1x1(tf.nn.relu(m), w['interval_out.w']) + w['interval_out.b'].astype(f32)
        # Channel means through a 1x1 convolution, already spread over every channel.
        avg = np.full((D, D), 1.0 / D)
        centred = v - conv1x1(v, avg)
        # OpenGL's RSQRT, SQRT and LOG each declare nan, which fails a fused shader, and the converter turns a
        # POW by a constant -0.5 back into RSQRT: the exponent comes in as input e.
        v = centred * tf.pow(conv1x1(centred * centred, avg) + 1e-5, half) * w['norm.w'].astype(f32)
        v = v + w['norm.b'].astype(f32)

        def gate(g):
            rows = slice(g * H, (g + 1) * H)
            return (conv1x1(v, w['gru.w'][rows].T) + w['gru.wb'][rows].astype(f32),
                    conv1x1(h, w['gru.r'][rows].T) + w['gru.rb'][rows].astype(f32))

        (zi, zh), (ri, rh), (ni, nh) = gate(0), gate(1), gate(2)
        z, r = tf.sigmoid(zi + zh), tf.sigmoid(ri + rh)
        n = tf.tanh(ni + r * nh)
        h = n + z * (h - n)
        logits = conv1x1(h, w['presence.w'].T) + presence_bias
        return (tf.identity(logits, 'presence'), *new, h)

    specs = [tf.TensorSpec((1, 1, BANDS, 2), tf.float32, name='x')]
    specs += [tf.TensorSpec((1, s[1], s[2], s[0]) if i < 8 else (1, 1, *s), tf.float32, name=f's{i}')
              for i, s in enumerate(STATE)]
    specs += [tf.TensorSpec((1, 1, NOTES, D), tf.float32, name='nb'),
              tf.TensorSpec((1, 1, NOTES, HEADS), tf.float32, name='pb'),
              tf.TensorSpec((1, 1, NOTES, D), tf.float32, name='e')]
    fn = tf.function(make, input_signature=specs)
    converter = tf.lite.TFLiteConverter.from_concrete_functions([fn.get_concrete_function()], fn)
    path = out / 'jit_mpe_s.tflite'
    path.write_bytes(converter.convert())
    interp = tf.lite.Interpreter(model_path=str(path))
    interp.allocate_tensors()
    ins, outs = interp.get_input_details(), interp.get_output_details()
    rng = np.random.default_rng(5)
    ours, theirs, worst = zero_state(), zero_state(), 0.0
    consts = (w['note.b'] + w['gather.b'], w['presence_bias'] + w['presence.b'], np.full((NOTES, D), -0.5))
    for _ in range(rows):
        x = (rng.random((2, BANDS)) * 6).astype(np.float32)
        want, ours = step(w, x, ours)
        for d, v in zip(ins, [((x - w['mean']) / w['std']).T, *theirs, *consts]):
            interp.set_tensor(d['index'], np.asarray(v, np.float32).reshape(d['shape']))
        interp.invoke()
        got = [interp.get_tensor(d['index']) for d in outs]
        theirs = got[1:]
        worst = max(worst, float(np.abs(got[0].reshape(want.shape) - want).max()))
    print('tflite inputs', [(d['name'], list(d['shape'])) for d in ins])
    print('tflite outputs', [(d['name'], list(d['shape'])) for d in outs])
    print(f'tflite vs numpy max abs diff {worst:.2e}; {path} {path.stat().st_size} bytes')
    return worst


def initial(model):
    s = model.init_state(1)
    return (*s['conv'], s['h'])


def export_onnx(seed, out):
    """The step as ONNX from PyTorch, plus the calibration, head selection and licence of that seed."""
    import torch
    from jit_mpe import load
    from jit_mpe.weights import WEIGHTS

    class Step(torch.nn.Module):
        def __init__(self, model):
            super().__init__()
            self.model = model

        def forward(self, x, *state):
            z, conv = self.model.encoder(x, list(state[:-1]))
            z, h = self.model.gru(z, state[-1])
            presence = self.model.presence(z[:, 0]) + self.model.presence_bias
            return (presence, *conv, h)

    system = load('S', seed)
    step_, state = Step(system.model).eval(), initial(system.model)
    names = [f's{i}' for i in range(len(state))]
    path = Path(tempfile.mkdtemp()) / 'jit_mpe_s.onnx'
    torch.onnx.export(step_, (torch.zeros(1, 1, 2, 300), *state), path, dynamo=False,
                      input_names=['x', *names], output_names=['presence', *(n + '_next' for n in names)],
                      opset_version=17)
    shutil.copy(WEIGHTS / f'S-s{seed}.calibration.json', out / 'calibration.json')
    heads = json.loads((WEIGHTS / f'head-selection-s{seed}.json').read_text())['systems']['S']
    (out / 'head_selection.json').write_text(json.dumps(heads, indent=1) + '\n')
    shutil.copy(WEIGHTS.parent / 'LICENSE', out / 'LICENSE')
    return path


def chord(seconds=1.6):
    """A struck chord then two single notes, decaying inharmonic partials over a little noise."""
    from jit_mpe.frontend import RATE
    rng = np.random.default_rng(7)
    t = np.arange(int(seconds * RATE)) / RATE
    x = 1e-4 * rng.standard_normal(len(t))
    for start, midi in ((0.2, 48), (0.2, 55), (0.2, 64), (0.8, 72), (1.2, 43)):
        f0, on = 440 * 2 ** ((midi - 69) / 12), t >= start
        for n in range(1, 13):
            f = n * f0 * np.sqrt(1 + 4e-4 * n * n)
            x += on * 0.12 / n * np.exp(-(t - start) * (2 + 0.6 * n)) * np.sin(2 * np.pi * f * (t - start))
    return np.clip(x, -1, 1)


def fixture(seed, out):
    import soundfile
    import torch
    from jit_mpe import Frontend, load
    from jit_mpe.frontend import HOP, RATE, WINDOWS
    out.mkdir(parents=True, exist_ok=True)
    soundfile.write(out / 'chord.wav', chord(), RATE, subtype='PCM_16')
    audio = soundfile.read(out / 'chord.wav', dtype='float32')[0]
    system = load('S', seed)
    with torch.no_grad():
        x = Frontend([WINDOWS[c] for c in system.model.channels]).clip(audio)
        full = x.new_zeros(len(x), 4, 300)
        full[:, list(system.model.channels)] = x
        presence = system.model(full[None], 1)[0][0]
    x[::EVERY].numpy().astype('<f4').tofile(out / 'features.f32')
    presence[::EVERY].numpy().astype('<f4').tofile(out / 'presence.f32')
    assert len(audio) // HOP == len(x)


def check(seed, onnx_path):
    """Largest difference between the ONNX step and PyTorch over a random sequence."""
    import onnxruntime
    import torch
    from jit_mpe import load
    system = load('S', seed)
    session = onnxruntime.InferenceSession(onnx_path)
    x = torch.rand(40, 2, 300) * 6
    full = x.new_zeros(40, 4, 300)
    full[:, list(system.model.channels)] = x
    with torch.no_grad():
        want = system.model(full[None], 1)[0][0].numpy()
    state, worst = [s.numpy() for s in initial(system.model)], 0.0
    for t in range(len(x)):
        feeds = {'x': x[t][None, None].numpy(), **{f's{i}': s for i, s in enumerate(state)}}
        got, *state = session.run(None, feeds)
        worst = max(worst, float(np.abs(got - want[t]).max()))
    print(f'onnx vs torch max abs diff {worst:.2e}')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    parser.add_argument('--seed', type=int, default=1)
    parser.add_argument('--out', type=Path)
    parser.add_argument('--from', dest='source', type=Path, help='an ONNX step or flat weights; no torch needed')
    parser.add_argument('--coreml', action='store_true', help='with --from: also the Core ML form')
    parser.add_argument('--tflite', action='store_true', help='with --from: also the TFLite form')
    parser.add_argument('--fixture', type=Path)
    args = parser.parse_args()
    if args.out:
        args.out.mkdir(parents=True, exist_ok=True)
        every = args.source is None
        source = args.source or export_onnx(args.seed, args.out)
        if every:
            check(args.seed, source)
        if source.suffix == '.onnx':
            weights = weights_from_onnx(source)
            assert check_weights(source, weights) < 1e-4
        else:
            weights = read_weights(source)
        if source.resolve() != (args.out / 'jit_mpe_s.weights').resolve():
            write_weights(weights, args.out / 'jit_mpe_s.weights')
        if args.coreml or every:
            coreml(weights, args.out)
        if args.tflite or every:
            assert tflite(weights, args.out) < 1e-4
    if args.fixture:
        fixture(args.seed, args.fixture)
