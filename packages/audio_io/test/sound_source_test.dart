import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audio_io/audio_io.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fonts.dart';

Uint8List fixture(String name) => File('test/fixtures/$name').readAsBytesSync();

int crc32(Uint8List data) {
  var c = 0xFFFFFFFF;
  for (final b in data) {
    c ^= b;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
    }
  }
  return c ^ 0xFFFFFFFF;
}

/// A minimal library written the way the format is documented: order-0
/// blocks of 16-bit residuals, one stroke at root 60 covering keys 48..72.
Uint8List encodeNpno(List<Int16List> channels, {int generation = 1}) {
  final ch = channels.length;
  final frames = channels.first.length;
  const overlap = 64;
  final blockBytes = 1022 * ch;
  final perBlock = (blockBytes - 2) ~/ (2 * ch);
  final owned = perBlock - overlap;
  final blocks = (frames / owned).ceil();
  const dirEnd = 0x732 + 118;
  final audioAt = ((dirEnd + 192) / blockBytes).ceil() * blockBytes - 192;
  final body = Uint8List(audioAt + blocks * blockBytes);
  final d = ByteData.sublistView(body);
  body.setAll(0, ascii.encode('CNSP'));
  d.setUint16(4, 0x464);
  body.setAll(0x1c, ascii.encode('Test#Grand'));
  for (var k = 0; k < 128; k++) {
    body[0x8c + k] = k >= 48 && k <= 72 ? 60 : 0xff;
  }
  d.setUint16(0x61c, 0x464);
  d.setUint16(0x61e, ch);
  d.setUint16(0x620, 1);
  d.setUint16(0x622 + 60 * 2, 1);
  const r = 0x732;
  d.setUint32(r, audioAt);
  d.setUint32(r + 0x06, frames);
  d.setUint16(r + 0x0a, blocks);
  body[r + 0x72] = 33;
  for (var b = 0; b < blocks; b++) {
    final at = audioAt + b * blockBytes;
    d.setUint16(at, 16);
    var w = at + 2;
    for (var f = 0; f < perBlock; f++) {
      final src = b * owned + f;
      for (var c = 0; c < ch; c++) {
        d.setUint16(w, (src < frames ? channels[c][src] : 0) & 0xffff);
        w += 2;
      }
    }
  }
  final head = BytesBuilder();
  final h = ByteData(generation == 1 ? 0x2c : 0x18);
  h.buffer.asUint8List().setAll(0, ascii.encode('CBIN'));
  h.setUint32(4, generation, Endian.little);
  h.buffer.asUint8List().setAll(8, ascii.encode('npno'));
  if (generation == 1) h.setUint32(0x18, crc32(body), Endian.little);
  head.add(h.buffer.asUint8List());
  head.add(body);
  if (generation == 0) head.add(Uint8List(2));
  return head.takeBytes();
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('audio_io_sources'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('SF2 is detected, validated and stored with its presets', () async {
    final bytes = File('test/fixtures/upright_small.sf2').readAsBytesSync();
    expect(SoundSourceImporter.detect(bytes), SoundSourceKind.sf2);
    final s = await SoundSourceImporter.import(bytes, 'piano.sf2', dir);
    expect(s.kind, SoundSourceKind.sf2);
    expect(s.presets, isNotEmpty);
    expect(File(s.path).lengthSync(), bytes.length);
    expect(SoundSource.fromJson(s.toJson()).path, s.path);
  });

  test('SF3 is detected as compressed and kept as is', () async {
    final sf3 = Sf2Writer.write(
      name: 'sine',
      samples: [Sf2Sample.vorbis(name: 'sine', ogg: fixture('sine440.ogg'), sampleRate: 44100, rootKey: 69)],
      zones: [const Sf2Zone(sample: 0)],
    );
    final s = await SoundSourceImporter.import(sf3, 'sine.sf3', dir);
    expect(s.kind, SoundSourceKind.sf3);
    expect(s.path, endsWith('.sf3'));
  });

  test('a truncated SoundFont and an unknown file are typed errors', () async {
    final bytes = squareFont();
    final cut = Uint8List.fromList(bytes.sublist(0, bytes.length ~/ 2));
    await expectLater(SoundSourceImporter.import(cut, 'cut.sf2', dir), throwsA(isA<InvalidSoundFontException>()));
    await expectLater(
      SoundSourceImporter.import(Uint8List.fromList(utf8.encode('hello world, not a sound')), 'x.bin', dir),
      throwsA(isA<UnknownSoundFormatException>()),
    );
  });

  test('npno fixtures from drawbar decode to the waves they were built from', () {
    final lib = NpnoLibrary.parse(fixture('npno/tone.npno'));
    expect(lib.formatNumber, 5);
    expect(lib.channels, 1);
    expect(lib.strokes, hasLength(1));
    final pcm = lib.decode(lib.strokes.single).single;
    expect(pcm.length, lib.strokes.single.frames);
    final peak = pcm.fold<int>(0, (m, v) => math.max(m, v.abs()));
    expect(peak, inInclusiveRange(7900, 8100));
    var corners = 0;
    for (var i = 2; i < pcm.length; i++) {
      if ((pcm[i] - 2 * pcm[i - 1] + pcm[i - 2]).abs() > 2) corners++;
    }
    expect(corners / pcm.length, lessThan(0.05), reason: 'a triangle is straight between corners');
    expect(NpnoLibrary.parse(fixture('npno/tone-v6.npno')).formatNumber, 6);
    final tine = NpnoLibrary.parse(fixture('npno/drawbar-tine.npno'));
    expect({for (final s in tine.strokes) s.root}, hasLength(3));
    for (final s in tine.strokes) {
      expect(tine.decode(s).single.length, s.frames);
    }
  });

  test('a stereo library round-trips through the documented block coding', () {
    final left = Int16List.fromList([for (var i = 0; i < 3000; i++) (8000 * math.sin(i / 20)).round()]);
    final right = Int16List.fromList([for (var i = 0; i < 3000; i++) (-5000 * math.cos(i / 33)).round()]);
    for (final generation in [0, 1]) {
      final lib = NpnoLibrary.parse(encodeNpno([left, right], generation: generation));
      expect(lib.name, 'Test Grand');
      final pcm = lib.decode(lib.strokes.single);
      expect(pcm[0], left);
      expect(pcm[1], right);
    }
  });

  test('a damaged npno is a typed error', () async {
    final bytes = encodeNpno([Int16List.fromList(List.filled(1000, 100))]);
    bytes[bytes.length - 10] ^= 0xff;
    await expectLater(SoundSourceImporter.import(bytes, 'bad.npno', dir), throwsA(isA<InvalidNpnoException>()));
  });

  test('an npno stroke claiming more frames than its blocks hold is rejected', () {
    final bytes = encodeNpno([Int16List.fromList(List.filled(1000, 100))], generation: 0);
    ByteData.sublistView(bytes).setUint32(0x18 + 0x732 + 0x06, 1 << 30);
    expect(
      () => NpnoLibrary.parse(bytes),
      throwsA(isA<NpnoFormatException>().having((e) => e.message, 'message', contains('more frames'))),
    );
  });

  test('npno imports as a playable SoundFont', () async {
    final s = await SoundSourceImporter.import(fixture('npno/drawbar-tine.npno'), 'tine.npno', dir);
    expect(s.kind, SoundSourceKind.npno);
    expect(s.path, endsWith('.sf2'));
    final e = AudioEngine.offline();
    addTearDown(e.dispose);
    await e.synth.loadInstrument(s);
    final lib = NpnoLibrary.parse(fixture('npno/drawbar-tine.npno'));
    final key = lib.keyMap.indexWhere((r) => r != 0xff);
    e.synth.frames.scheduleNoteOn(key, 110, 0);
    final out = e.render(9600);
    var energy = 0.0;
    for (final v in out) {
      energy += v * v;
    }
    expect(energy, greaterThan(1.0));
  });
}
