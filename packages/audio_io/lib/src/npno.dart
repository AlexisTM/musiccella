import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'sf2.dart';

/// Why a Nord Piano Library file could not be read.
class NpnoFormatException implements Exception {
  NpnoFormatException(this.message);
  final String message;
  @override
  String toString() => 'NpnoFormatException: $message';
}

/// One recorded note of a Nord Piano Library.
class NpnoStroke {
  NpnoStroke({
    required this.root,
    required this.bank,
    required this.layer,
    required this.threshold,
    required this.frames,
    required this.blocks,
    required this.audioOffset,
    required this.seeds,
    required this.loopStart,
    required this.loopLength,
    required this.loopDecay,
    required this.trim,
    required this.noteOffFade,
  });

  /// MIDI note the recording was made at.
  final int root;

  /// 0 attack (played at note-on), 1 resonance (pedal down), 2 release.
  final int bank;

  /// Softness within the root and bank; 0 is the loudest.
  final int layer;
  final int threshold;
  final int frames;
  final int blocks;

  /// Body offset of the stroke's first block.
  final int audioOffset;

  /// Predictor history per channel, oldest first.
  final List<Int32List> seeds;
  final int loopStart, loopLength;

  /// Fade under the sustain loop: [NpnoLibrary.ladderUnity] holds the level.
  final int loopDecay;
  final int trim;
  final int noteOffFade;
}

/// A parsed `.npno` (Nord Piano Library, CNSP stream in a CBIN container).
///
/// Layout from the community reverse engineering in jmoo/drawbar
/// (drawbar-format, BSD-3-Clause): CBIN header, a big-endian CNSP body with a
/// 128-key root map, a stroke directory of 118-byte records, then blocks of
/// fixed-predictor residuals packed low-bit-first at 35 002 Hz.
class NpnoLibrary {
  NpnoLibrary._(this._body, this.name, this.version, this.channels, this.keyMap, this.fineTune, this.strokes);

  static const sampleRate = 35002;
  static const ladderUnity = 0x00800000;
  static const _blockWords = 511;
  static const _overlap = 64;
  static const _recordSize = 118;
  static const _records = 0x732;

  final Uint8List _body;
  final String name;

  /// 0x450 (library format 5) or 0x464 (format 6).
  final int version;
  final int channels;

  /// Root note that plays each key; 0xFF when the key is not covered.
  final Uint8List keyMap;

  /// Per-key tuning, about 0.7 cent per unit.
  final Int8List fineTune;
  final List<NpnoStroke> strokes;

  int get formatNumber => version == 0x464 ? 6 : 5;

  static bool canRead(Uint8List b) =>
      b.length >= 12 &&
      ascii.decode(b.sublist(0, 4), allowInvalid: true) == 'CBIN' &&
      ascii.decode(b.sublist(8, 12), allowInvalid: true) == 'npno';

  static NpnoLibrary parse(Uint8List file) {
    if (!canRead(file)) throw NpnoFormatException('not a CBIN npno container');
    final head = ByteData.sublistView(file);
    final generation = head.getUint32(4, Endian.little);
    Uint8List body;
    if (generation == 1) {
      if (file.length < 0x2c + _records) throw NpnoFormatException('file too short');
      body = Uint8List.sublistView(file, 0x2c);
      final stated = head.getUint32(0x18, Endian.little);
      if (_crc32(body) != stated) throw NpnoFormatException('checksum mismatch: the file is damaged');
    } else if (generation == 0) {
      if (file.length < 0x18 + 2 + _records) throw NpnoFormatException('file too short');
      body = Uint8List.sublistView(file, 0x18, file.length - 2);
    } else {
      throw NpnoFormatException('unknown CBIN generation $generation');
    }
    final d = ByteData.sublistView(body);
    if (ascii.decode(body.sublist(0, 4), allowInvalid: true) != 'CNSP') {
      throw NpnoFormatException('body is not a CNSP stream');
    }
    final version = d.getUint16(4);
    if (version != 0x450 && version != 0x464) {
      throw NpnoFormatException('unsupported library version 0x${version.toRadixString(16)}');
    }
    final channels = d.getUint16(0x61e);
    if (channels != 1 && channels != 2) throw NpnoFormatException('unsupported channel count $channels');
    final count = d.getUint16(0x620);
    if (_records + count * _recordSize > body.length) throw NpnoFormatException('stroke directory truncated');
    final keyMap = Uint8List.fromList(body.sublist(0x8c, 0x8c + 128));
    final fineTune = Int8List.fromList(body.sublist(0x18c, 0x18c + 128));

    final roots = <int>[];
    var total = 0;
    for (var note = 0; note < 128; note++) {
      final n = d.getUint16(0x622 + note * 2);
      total += n;
      for (var i = 0; i < n; i++) {
        roots.add(note);
      }
    }
    if (total != count) throw NpnoFormatException('stroke counts per root ($total) differ from the directory ($count)');

    final blockBytes = _blockWords * 2 * channels;
    final strokes = <NpnoStroke>[];
    for (var i = 0; i < count; i++) {
      final r = _records + i * _recordSize;
      final blocks = d.getUint16(r + 0x0a);
      final offset = d.getUint32(r);
      if (offset + blocks * blockBytes > body.length) throw NpnoFormatException('stroke $i audio out of bounds');
      final frames = d.getUint32(r + 0x06);
      if (frames > blocks * (8 * (blockBytes - 2) ~/ channels - _overlap)) {
        throw NpnoFormatException('stroke $i claims more frames than its blocks hold');
      }
      strokes.add(
        NpnoStroke(
          root: roots[i],
          bank: d.getUint8(r + 0x04),
          layer: d.getUint8(r + 0x05),
          threshold: d.getUint8(r + 0x74),
          frames: frames,
          blocks: blocks,
          audioOffset: offset,
          seeds: [
            for (var ch = 0; ch < channels; ch++)
              Int32List.fromList([for (var k = 0; k < 4; k++) d.getInt16(r + 0x0c + (ch * 4 + k) * 2)]),
          ],
          loopStart: d.getUint32(r + 0x1c),
          loopLength: d.getUint32(r + 0x20),
          loopDecay: d.getUint32(r + 0x2e),
          trim: d.getInt16(r + 0x34),
          noteOffFade: d.getUint8(r + 0x72),
        ),
      );
    }
    var nameEnd = 0x1c;
    while (nameEnd < 0x3c && body[nameEnd] != 0) {
      nameEnd++;
    }
    final name = latin1.decode(body.sublist(0x1c, nameEnd)).replaceAll('#', ' ').trim();
    return NpnoLibrary._(body, name.isEmpty ? 'Nord piano' : name, version, channels, keyMap, fineTune, strokes);
  }

  static const _difference = [
    [1],
    [1, -1],
    [1, -2, 1],
    [1, -3, 3, -1],
    [1, -4, 6, -4, 1],
  ];

  /// Decodes one stroke to 16-bit PCM, one list per channel.
  List<Int16List> decode(NpnoStroke s) {
    final blockBytes = _blockWords * 2 * channels;
    final out = [for (var ch = 0; ch < channels; ch++) Int16List(s.frames)];
    final history = [for (var ch = 0; ch < channels; ch++) Int32List.fromList(s.seeds[ch].reversed.toList())];
    final d = ByteData.sublistView(_body);
    var written = 0;
    for (var b = 0; b < s.blocks && written < s.frames; b++) {
      final at = s.audioOffset + b * blockBytes;
      final header = d.getUint16(at);
      final width = header & 31;
      final order = (header >> 5) & 7;
      if (width < 1 || width > 16 || order > 4) {
        throw NpnoFormatException('stroke at root ${s.root}: bad block header 0x${header.toRadixString(16)}');
      }
      final frames = 8 * (blockBytes - 2) ~/ (width * channels);
      if (frames <= _overlap + 4) throw NpnoFormatException('stroke at root ${s.root}: block too small');
      final owned = frames - _overlap;
      final coef = _difference[order];
      var acc = 0, held = 0, word = at + 2;
      final mask = (1 << width) - 1, sign = 1 << (width - 1);
      final block = [for (var ch = 0; ch < channels; ch++) Int32List(frames)];
      for (var f = 0; f < frames; f++) {
        for (var ch = 0; ch < channels; ch++) {
          while (held < width) {
            acc |= d.getUint16(word) << held;
            word += 2;
            held += 16;
          }
          final raw = acc & mask;
          acc >>= width;
          held -= width;
          final residual = (raw ^ sign) - sign;
          final h = history[ch];
          var v = residual;
          for (var j = 1; j <= order; j++) {
            v -= coef[j] * h[j - 1];
          }
          h[3] = h[2];
          h[2] = h[1];
          h[1] = h[0];
          h[0] = v;
          block[ch][f] = v;
        }
      }
      for (var ch = 0; ch < channels; ch++) {
        final h = history[ch];
        for (var n = 0; n < 4; n++) {
          h[n] = block[ch][owned - 1 - n];
        }
        final take = math.min(owned, s.frames - written);
        for (var i = 0; i < take; i++) {
          out[ch][written + i] = block[ch][i].clamp(-32768, 32767);
        }
      }
      written += math.min(owned, s.frames - written);
    }
    if (written < s.frames) {
      throw NpnoFormatException('stroke at root ${s.root}: audio shorter than its directory entry');
    }
    return out;
  }

  /// Converts the attack strokes to a SoundFont TinySoundFont can play.
  /// Release and pedal-resonance strokes have no SoundFont equivalent and are
  /// left out; [maxVelocityLayers] keeps memory in check on phones.
  Uint8List toSf2({int maxVelocityLayers = 4}) {
    final byRoot = <int, List<NpnoStroke>>{};
    for (final s in strokes) {
      if (s.bank == 0) byRoot.putIfAbsent(s.root, () => []).add(s);
    }
    if (byRoot.isEmpty) throw NpnoFormatException('no attack strokes');
    final samples = <Sf2Sample>[];
    final zonesByRoot = <int, List<({int sample, int velLow, int velHigh, NpnoStroke stroke, int pan})>>{};
    for (final entry in byRoot.entries) {
      final layers = entry.value..sort((a, b) => a.layer.compareTo(b.layer));
      final kept = _spread(layers, maxVelocityLayers);
      final largest = kept.last.layer;
      final lows = <int>[];
      for (var i = 0; i < kept.length; i++) {
        if (i == kept.length - 1 || largest == 0) {
          lows.add(0);
        } else {
          lows.add((127 - kept[i + 1].layer * 126 / largest).floor() + 1);
        }
      }
      for (var i = 0; i < kept.length; i++) {
        final high = i == 0 ? 127 : lows[i - 1] - 1;
        if (high < lows[i]) continue;
        final s = kept[i];
        final pcm = decode(s);
        final loop = s.loopLength > 0 && s.loopStart + s.loopLength <= s.frames;
        for (var ch = 0; ch < channels; ch++) {
          samples.add(
            Sf2Sample.pcm(
              name: 'n${s.root}l${s.layer}c$ch',
              pcm: pcm[ch],
              sampleRate: sampleRate,
              rootKey: s.root,
              loopStart: loop ? s.loopStart : 0,
              loopEnd: loop ? s.loopStart + s.loopLength : 0,
            ),
          );
          zonesByRoot.putIfAbsent(entry.key, () => []).add((
            sample: samples.length - 1,
            velLow: lows[i],
            velHigh: high,
            stroke: s,
            pan: channels == 2 ? (ch == 0 ? -500 : 500) : 0,
          ));
        }
      }
    }

    final zones = <Sf2Zone>[];
    var key = 0;
    while (key < 128) {
      final root = keyMap[key];
      final tune = fineTune[key];
      var end = key;
      while (end + 1 < 128 && keyMap[end + 1] == root && fineTune[end + 1] == tune) {
        end++;
      }
      final list = zonesByRoot[root];
      if (root != 0xff && list != null) {
        for (final z in list) {
          final s = z.stroke;
          final loop = s.loopLength > 0 && s.loopStart + s.loopLength <= s.frames;
          final fadeUnits = loop && s.loopDecay > 0 && s.loopDecay < ladderUnity ? ladderUnity - s.loopDecay : 0;
          final fadeDbPerSecond = fadeUnits * 0.024;
          zones.add(
            Sf2Zone(
              sample: z.sample,
              keyLow: key,
              keyHigh: end,
              velLow: z.velLow,
              velHigh: z.velHigh,
              rootKey: root,
              fineTuneCents: (tune * 0.7).round(),
              attenuationCb: math.max(0, formatNumber == 6 ? s.trim : s.trim * 10),
              pan: z.pan,
              loop: loop,
              holdSeconds: fadeDbPerSecond > 0 ? s.loopStart / sampleRate : null,
              decaySeconds: fadeDbPerSecond > 0 ? math.min(100.0, 80 / fadeDbPerSecond) : null,
              sustainCb: fadeDbPerSecond > 0 ? 1440 : null,
              releaseSeconds: 0.03 * math.pow(50, s.noteOffFade.clamp(0, 66) / 66),
            ),
          );
        }
      }
      key = end + 1;
    }
    if (zones.isEmpty) throw NpnoFormatException('the key map covers no recorded root');
    return Sf2Writer.write(name: name, samples: samples, zones: zones);
  }

  static List<NpnoStroke> _spread(List<NpnoStroke> layers, int max) {
    if (layers.length <= max || max <= 0) return layers;
    if (max == 1) return [layers.first];
    return [for (var i = 0; i < max; i++) layers[(i * (layers.length - 1) / (max - 1)).round()]];
  }

  static final Uint32List _table = () {
    final t = Uint32List(256);
    for (var i = 0; i < 256; i++) {
      var c = i;
      for (var k = 0; k < 8; k++) {
        c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
      }
      t[i] = c;
    }
    return t;
  }();

  static int _crc32(Uint8List data) {
    var c = 0xFFFFFFFF;
    for (final b in data) {
      c = _table[(c ^ b) & 0xff] ^ (c >> 8);
    }
    return c ^ 0xFFFFFFFF;
  }
}
