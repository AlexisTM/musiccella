import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

/// A preset listed in a SoundFont's phdr chunk.
class Sf2Preset {
  const Sf2Preset(this.name, this.bank, this.program);
  final String name;
  final int bank;
  final int program;

  Map<String, Object?> toJson() => {'name': name, 'bank': bank, 'program': program};
  factory Sf2Preset.fromJson(Map<String, Object?> j) =>
      Sf2Preset(j['name']! as String, j['bank']! as int, j['program']! as int);

  @override
  String toString() => 'Sf2Preset($bank:$program $name)';
}

/// What a RIFF sfbk file holds, read without decoding samples.
class Sf2Info {
  const Sf2Info({
    required this.name,
    required this.versionMajor,
    required this.versionMinor,
    required this.presets,
    required this.sampleCount,
    required this.compressed,
  });

  final String name;
  final int versionMajor;
  final int versionMinor;
  final List<Sf2Preset> presets;
  final int sampleCount;

  /// Samples are Ogg Vorbis streams (SF3).
  final bool compressed;
}

class Sf2FormatException implements Exception {
  Sf2FormatException(this.message);
  final String message;
  @override
  String toString() => 'Sf2FormatException: $message';
}

String _fourcc(ByteData d, int at) => String.fromCharCodes([for (var i = 0; i < 4; i++) d.getUint8(at + i)]);

String _zstr(Uint8List b, int at, int len) {
  var end = at;
  while (end < at + len && end < b.length && b[end] != 0) {
    end++;
  }
  return latin1.decode(b.sublist(at, end)).trim();
}

/// Reads and checks the structure of an SF2 or SF3 file.
abstract final class Sf2Reader {
  static bool isSoundFont(Uint8List b) =>
      b.length >= 12 && _fourcc(ByteData.sublistView(b), 0) == 'RIFF' && _fourcc(ByteData.sublistView(b), 8) == 'sfbk';

  static Sf2Info read(Uint8List bytes) {
    if (!isSoundFont(bytes)) throw Sf2FormatException('not a RIFF sfbk file');
    final d = ByteData.sublistView(bytes);
    final riffEnd = math.min(bytes.length, 8 + d.getUint32(4, Endian.little));
    var name = '';
    var major = 0, minor = 0;
    Uint8List? phdr, shdr;
    var smplSize = -1;
    var pos = 12;
    while (pos + 8 <= riffEnd) {
      final id = _fourcc(d, pos);
      final size = d.getUint32(pos + 4, Endian.little);
      final body = pos + 8;
      if (body + size > bytes.length) throw Sf2FormatException('chunk $id runs past the end of the file');
      if (id == 'LIST') {
        if (size < 4) throw Sf2FormatException('LIST chunk too short');
        final kind = _fourcc(d, body);
        var p = body + 4;
        while (p + 8 <= body + size) {
          final cid = _fourcc(d, p);
          final csize = d.getUint32(p + 4, Endian.little);
          final cbody = p + 8;
          if (cbody + csize > body + size) throw Sf2FormatException('sub-chunk $cid overruns $kind');
          if (kind == 'INFO' && cid == 'ifil' && csize >= 4) {
            major = d.getUint16(cbody, Endian.little);
            minor = d.getUint16(cbody + 2, Endian.little);
          } else if (kind == 'INFO' && cid == 'INAM') {
            name = _zstr(bytes, cbody, csize);
          } else if (kind == 'sdta' && (cid == 'smpl' || cid == 'smpo')) {
            smplSize = csize;
          } else if (kind == 'pdta' && cid == 'phdr') {
            phdr = Uint8List.sublistView(bytes, cbody, cbody + csize);
          } else if (kind == 'pdta' && cid == 'shdr') {
            shdr = Uint8List.sublistView(bytes, cbody, cbody + csize);
          }
          p = cbody + csize + (csize & 1);
        }
      }
      pos = body + size + (size & 1);
    }
    if (phdr == null || phdr.length < 76 || phdr.length % 38 != 0) {
      throw Sf2FormatException('missing or malformed preset headers');
    }
    if (shdr == null || shdr.length < 92 || shdr.length % 46 != 0) {
      throw Sf2FormatException('missing or malformed sample headers');
    }
    if (smplSize <= 0) throw Sf2FormatException('no sample data');
    final pd = ByteData.sublistView(phdr);
    final presets = <Sf2Preset>[
      for (var i = 0; i < phdr.length ~/ 38 - 1; i++)
        Sf2Preset(
          _zstr(phdr, i * 38, 20),
          pd.getUint16(i * 38 + 22, Endian.little),
          pd.getUint16(i * 38 + 20, Endian.little),
        ),
    ];
    final sd = ByteData.sublistView(shdr);
    var compressed = false;
    final samples = shdr.length ~/ 46 - 1;
    for (var i = 0; i < samples; i++) {
      if (sd.getUint16(i * 46 + 44, Endian.little) & 0x30 != 0) compressed = true;
    }
    return Sf2Info(
      name: name,
      versionMajor: major,
      versionMinor: minor,
      presets: presets,
      sampleCount: samples,
      compressed: compressed || major >= 3,
    );
  }
}

/// One sample for [Sf2Writer]: 16-bit PCM, or an Ogg Vorbis stream for SF3.
class Sf2Sample {
  Sf2Sample.pcm({
    required this.name,
    required Int16List this.pcm,
    required this.sampleRate,
    required this.rootKey,
    this.pitchCorrection = 0,
    this.loopStart = 0,
    this.loopEnd = 0,
  }) : ogg = null;

  Sf2Sample.vorbis({
    required this.name,
    required Uint8List this.ogg,
    required this.sampleRate,
    required this.rootKey,
    this.pitchCorrection = 0,
    this.loopStart = 0,
    this.loopEnd = 0,
  }) : pcm = null;

  final String name;
  final Int16List? pcm;
  final Uint8List? ogg;
  final int sampleRate;
  final int rootKey;
  final int pitchCorrection;

  /// Loop points in frames from the sample start; equal means no loop.
  final int loopStart, loopEnd;
}

/// One instrument zone for [Sf2Writer].
class Sf2Zone {
  const Sf2Zone({
    required this.sample,
    this.keyLow = 0,
    this.keyHigh = 127,
    this.velLow = 0,
    this.velHigh = 127,
    this.rootKey,
    this.fineTuneCents = 0,
    this.attenuationCb = 0,
    this.pan = 0,
    this.loop = false,
    this.holdSeconds,
    this.decaySeconds,
    this.sustainCb,
    this.releaseSeconds,
  });

  final int sample;
  final int keyLow, keyHigh, velLow, velHigh;
  final int? rootKey;
  final int fineTuneCents;
  final int attenuationCb;

  /// -500 (left) .. 500 (right).
  final int pan;
  final bool loop;
  final double? holdSeconds, decaySeconds, releaseSeconds;
  final int? sustainCb;
}

/// Writes a one-preset SoundFont: SF2 for PCM samples, SF3 for Vorbis ones.
abstract final class Sf2Writer {
  static int _timecents(double seconds) =>
      (1200 * math.log(math.max(seconds, 0.001)) / math.ln2).round().clamp(-12000, 8000);

  static Uint8List write({
    required String name,
    required List<Sf2Sample> samples,
    required List<Sf2Zone> zones,
    String? presetName,
    int bank = 0,
    int program = 0,
  }) {
    final compressed = samples.any((s) => s.ogg != null);
    final smpl = BytesBuilder(copy: false);
    final shdr = BytesBuilder(copy: false);
    var cursor = 0;
    for (final s in samples) {
      int start, end;
      int loopStart, loopEnd;
      if (s.ogg != null) {
        start = cursor;
        smpl.add(s.ogg!);
        cursor += s.ogg!.length;
        end = cursor;
        loopStart = s.loopStart;
        loopEnd = s.loopEnd;
      } else {
        final pcm = s.pcm!;
        start = cursor;
        final bytes = Uint8List(pcm.length * 2 + 46 * 2);
        final bd = ByteData.sublistView(bytes);
        for (var i = 0; i < pcm.length; i++) {
          bd.setInt16(i * 2, pcm[i], Endian.little);
        }
        smpl.add(bytes);
        end = start + pcm.length;
        cursor = end + 46;
        loopStart = start + s.loopStart;
        loopEnd = start + s.loopEnd;
      }
      final h = ByteData(46);
      _name(h, 0, s.name);
      h.setUint32(20, start, Endian.little);
      h.setUint32(24, end, Endian.little);
      h.setUint32(28, loopStart, Endian.little);
      h.setUint32(32, loopEnd, Endian.little);
      h.setUint32(36, s.sampleRate, Endian.little);
      h.setUint8(40, s.rootKey);
      h.setInt8(41, s.pitchCorrection);
      h.setUint16(42, 0, Endian.little);
      h.setUint16(44, s.ogg != null ? 0x11 : 1, Endian.little);
      shdr.add(h.buffer.asUint8List());
    }
    final eos = ByteData(46);
    _name(eos, 0, 'EOS');
    shdr.add(eos.buffer.asUint8List());

    final igen = BytesBuilder(copy: false);
    final ibag = BytesBuilder(copy: false);
    var genCount = 0;
    void gen(int oper, int amount) {
      final g = ByteData(4);
      g.setUint16(0, oper, Endian.little);
      g.setInt16(2, amount, Endian.little);
      igen.add(g.buffer.asUint8List());
      genCount++;
    }

    void range(int oper, int lo, int hi) {
      final g = ByteData(4);
      g.setUint16(0, oper, Endian.little);
      g.setUint8(2, lo);
      g.setUint8(3, hi);
      igen.add(g.buffer.asUint8List());
      genCount++;
    }

    void bag(BytesBuilder b, int genIndex) {
      final g = ByteData(4);
      g.setUint16(0, genIndex, Endian.little);
      g.setUint16(2, 0, Endian.little);
      b.add(g.buffer.asUint8List());
    }

    for (final z in zones) {
      bag(ibag, genCount);
      range(43, z.keyLow, z.keyHigh);
      range(44, z.velLow, z.velHigh);
      if (z.attenuationCb != 0) gen(48, z.attenuationCb.clamp(0, 1440));
      if (z.pan != 0) gen(17, z.pan.clamp(-500, 500));
      if (z.fineTuneCents != 0) gen(52, z.fineTuneCents.clamp(-99, 99));
      if (z.holdSeconds != null) gen(35, _timecents(z.holdSeconds!));
      if (z.decaySeconds != null) gen(36, _timecents(z.decaySeconds!));
      if (z.sustainCb != null) gen(37, z.sustainCb!.clamp(0, 1440));
      if (z.releaseSeconds != null) gen(38, _timecents(z.releaseSeconds!));
      if (z.loop) gen(54, 1);
      if (z.rootKey != null) gen(58, z.rootKey!);
      gen(53, z.sample);
    }
    bag(ibag, genCount);
    gen(0, 0);

    final inst = BytesBuilder(copy: false);
    final i0 = ByteData(22);
    _name(i0, 0, presetName ?? name);
    i0.setUint16(20, 0, Endian.little);
    inst.add(i0.buffer.asUint8List());
    final i1 = ByteData(22);
    _name(i1, 0, 'EOI');
    i1.setUint16(20, zones.length, Endian.little);
    inst.add(i1.buffer.asUint8List());

    final phdr = BytesBuilder(copy: false);
    final p0 = ByteData(38);
    _name(p0, 0, presetName ?? name);
    p0.setUint16(20, program, Endian.little);
    p0.setUint16(22, bank, Endian.little);
    p0.setUint16(24, 0, Endian.little);
    phdr.add(p0.buffer.asUint8List());
    final p1 = ByteData(38);
    _name(p1, 0, 'EOP');
    p1.setUint16(24, 1, Endian.little);
    phdr.add(p1.buffer.asUint8List());

    final pbag = ByteData(8)
      ..setUint16(0, 0, Endian.little)
      ..setUint16(4, 1, Endian.little);
    final pgen = ByteData(8)
      ..setUint16(0, 41, Endian.little)
      ..setUint16(2, 0, Endian.little);
    final terminalMod = Uint8List(10);

    final info = _list('INFO', [
      _chunk('ifil', Uint8List.fromList([compressed ? 3 : 2, 0, compressed ? 1 : 4, 0])),
      _chunk('isng', _zpad('EMU8000')),
      _chunk('INAM', _zpad(name)),
    ]);
    final sdta = _list('sdta', [_chunk('smpl', smpl.takeBytes())]);
    final pdta = _list('pdta', [
      _chunk('phdr', phdr.takeBytes()),
      _chunk('pbag', pbag.buffer.asUint8List()),
      _chunk('pmod', terminalMod),
      _chunk('pgen', pgen.buffer.asUint8List()),
      _chunk('inst', inst.takeBytes()),
      _chunk('ibag', ibag.takeBytes()),
      _chunk('imod', terminalMod),
      _chunk('igen', igen.takeBytes()),
      _chunk('shdr', shdr.takeBytes()),
    ]);
    final body = BytesBuilder(copy: false)
      ..add(ascii.encode('sfbk'))
      ..add(info)
      ..add(sdta)
      ..add(pdta);
    return _chunk('RIFF', body.takeBytes());
  }

  static void _name(ByteData d, int at, String name) {
    final b = latin1.encode(name.length > 19 ? name.substring(0, 19) : name);
    for (var i = 0; i < b.length; i++) {
      d.setUint8(at + i, b[i]);
    }
  }

  static Uint8List _zpad(String s) {
    final b = latin1.encode(s.replaceAll(RegExp(r'[^\x20-\x7e]'), '?'));
    final len = b.length + 1 + ((b.length + 1) & 1);
    return Uint8List(len)..setAll(0, b);
  }

  static Uint8List _chunk(String id, Uint8List data) {
    final out = Uint8List(8 + data.length + (data.length & 1));
    out.setAll(0, ascii.encode(id));
    ByteData.sublistView(out).setUint32(4, data.length, Endian.little);
    out.setAll(8, data);
    return out;
  }

  static Uint8List _list(String kind, List<Uint8List> chunks) {
    final b = BytesBuilder(copy: false)..add(ascii.encode(kind));
    for (final c in chunks) {
      b.add(c);
    }
    return _chunk('LIST', b.takeBytes());
  }
}
