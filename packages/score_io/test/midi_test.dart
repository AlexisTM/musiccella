import 'dart:convert';
import 'dart:typed_data';

import 'package:score_io/score_io.dart';
import 'package:score_model/score_model.dart';
import 'package:test/test.dart';

List<int> vlq(int v) {
  final out = <int>[v & 0x7F];
  v >>= 7;
  while (v > 0) {
    out.insert(0, (v & 0x7F) | 0x80);
    v >>= 7;
  }
  return out;
}

List<int> u32(int v) => [(v >> 24) & 0xFF, (v >> 16) & 0xFF, (v >> 8) & 0xFF, v & 0xFF];

/// Events are (delta, raw bytes); raw bytes may omit the status for running status.
List<int> track(List<(int, List<int>)> events) {
  final body = <int>[
    for (final (d, b) in events) ...[...vlq(d), ...b],
    0,
    0xFF,
    0x2F,
    0,
  ];
  return [...'MTrk'.codeUnits, ...u32(body.length), ...body];
}

Uint8List smf(int format, int division, List<List<int>> tracks) => Uint8List.fromList([
  ...'MThd'.codeUnits,
  ...u32(6),
  0,
  format,
  0,
  tracks.length,
  (division >> 8) & 0xFF,
  division & 0xFF,
  for (final t in tracks) ...t,
]);

List<int> meta(int type, List<int> data) => [0xFF, type, ...vlq(data.length), ...data];
List<int> name(String s) => meta(0x03, utf8.encode(s));
List<int> tempo(int mpq) => meta(0x51, [(mpq >> 16) & 0xFF, (mpq >> 8) & 0xFF, mpq & 0xFF]);

void main() {
  test('type 0: running status, velocity 0 as off, one part per channel, meta events', () {
    final bytes = smf(0, 96, [
      track([
        (0, name('Little Tune')),
        (0, tempo(600000)),
        (0, meta(0x58, [3, 2, 24, 8])),
        (0, meta(0x59, [2, 0])),
        (0, [0xC0, 40]),
        (0, [0xC1, 33]),
        (0, [0x90, 72, 100]),
        (0, [76, 90]),
        (96, [72, 0]),
        (0, [76, 0]),
        (0, [0x91, 48, 70]),
        (192, [0x81, 48, 0]),
        (0, [0x90, 74, 80]),
        (96, [74, 0]),
      ]),
    ]);
    final s = MidiImporter().read(bytes, name: 'x.mid');
    expect(s.ticksPerQuarter, 96);
    expect(s.meta.title, 'Little Tune');
    expect(s.meta.source, SourceFormat.midi);
    expect(s.tempoMap.changes.single.microsPerQuarter, 600000);
    expect(s.measures.first.time, const TimeSignature(3, 4));
    expect(s.measures.first.key, const KeySignature(2));
    expect(s.measures.first.length, 288);
    expect(s.parts.length, 2);
    final a = s.parts[0], b = s.parts[1];
    expect((a.midiChannel, a.midiProgram, b.midiChannel, b.midiProgram), (0, 40, 1, 33));
    expect(a.notes.map((n) => (n.pitch, n.start, n.duration, n.velocity)), [
      (72, 0, 96, 100),
      (76, 0, 96, 90),
      (74, 288, 96, 80),
    ]);
    expect(b.notes.map((n) => (n.pitch, n.start, n.duration)), [(48, 96, 192)]);
    expect(a.notes.every((n) => n.role == unassignedRole), isTrue);
    final ids = [...a.notes, ...b.notes].map((n) => n.id).toSet();
    expect(ids.length, 4);
  });

  test('type 1: one part per track with notes, mixed channels split, names kept', () {
    final bytes = smf(1, 480, [
      track([(0, name('Song')), (0, tempo(500000)), (1920, tempo(400000))]),
      track([
        (0, name('Lead')),
        (0, [0x90, 67, 80]),
        (0, [0x92, 55, 60]),
        (480, [0x80, 67, 64]),
        (0, [0x82, 55, 64]),
      ]),
      track([
        (0, meta(0x04, utf8.encode('Strings'))),
        (0, [0x93, 60, 50]),
        (960, [0x83, 60, 0]),
      ]),
      track([(0, name('Empty'))]),
    ]);
    final s = MidiImporter().read(bytes);
    expect(s.meta.title, 'Song');
    expect(s.parts.map((p) => (p.name, p.midiChannel)), [('Lead 1', 0), ('Lead 3', 2), ('Strings', 3)]);
    expect(s.tempoMap.changes.map((c) => (c.at, c.microsPerQuarter)), [(0, 500000), (1920, 400000)]);
  });

  test('overlapping notes of one pitch pair first in, first out', () {
    final bytes = smf(0, 96, [
      track([
        (0, [0x90, 60, 80]),
        (48, [60, 81]),
        (48, [0x80, 60, 0]),
        (48, [60, 0]),
      ]),
    ]);
    final notes = MidiImporter().read(bytes).parts.single.notes;
    expect(notes.map((n) => (n.start, n.duration, n.velocity)), [(0, 96, 80), (48, 96, 81)]);
  });

  test('sustain, sostenuto and soft pedals become controls, also from a pedal-only track', () {
    final bytes = smf(1, 96, [
      track([
        (0, [0x90, 60, 80]),
        (0, [0xB0, 64, 127]),
        (0, [0xB0, 67, 100]),
        (96, [0x80, 60, 0]),
        (0, [0xB0, 64, 0]),
      ]),
      track([
        (48, [0xB0, 66, 127]),
        (0, [0xB0, 7, 100]),
      ]),
    ]);
    final p = MidiImporter().read(bytes).parts.single;
    expect(
      p.staves.last.directions.map((d) => (d.at, d.pedal, d.pedalKind)),
      containsAll([
        (0, PedalMark.start, ControlKind.sustain),
        (0, PedalMark.start, ControlKind.soft),
        (48, PedalMark.start, ControlKind.sostenuto),
        (96, PedalMark.stop, ControlKind.sustain),
      ]),
    );
    expect(p.controls.map((c) => (c.at, c.kind, c.value)), [
      (0, ControlKind.sustain, 127),
      (0, ControlKind.soft, 100),
      (48, ControlKind.sostenuto, 127),
      (96, ControlKind.sustain, 0),
    ]);
  });

  test('a note left open is closed at the end of its track', () {
    final bytes = smf(0, 96, [
      track([
        (0, [0x90, 60, 80]),
        (384, [0xB0, 1, 0]),
      ]),
    ]);
    final n = MidiImporter().read(bytes).parts.single.notes.single;
    expect((n.start, n.duration), (0, 384));
  });

  test('notation is quantized while performance stays as recorded, heads link to tie chains', () {
    final bytes = smf(0, 480, [
      track([
        (0, [0x90, 60, 80]),
        (2870, [0x80, 60, 0]),
        (10, [0x90, 62, 80]),
        (950, [0x80, 62, 0]),
      ]),
    ]);
    final s = MidiImporter().read(bytes);
    final notes = s.parts.single.notes;
    expect(notes.map((n) => (n.start, n.duration)), [(0, 2870), (2880, 950)]);
    final head = s.index.locate(notes.first.head!)!;
    expect(head.measure, 0);
    final first = s.index.chordOf(notes.first.head!)!;
    expect(first.heads.single.tie, TieRole.start);
    final next = s.parts.single.staves.single.measures[1].voices.first.elements.first as Chord;
    expect(next.heads.single.tie, TieRole.stop);
    expect(next.offset, 0);
  });

  test('a part spread around middle C gets two staves', () {
    final bytes = smf(0, 96, [
      track([
        for (var i = 0; i < 4; i++) ...[
          (0, [0x90, 72 + i, 80]),
          (0, [0x90, 43 + i, 80]),
          (96, [0x80, 72 + i, 0]),
          (0, [0x80, 43 + i, 0]),
        ],
      ]),
    ]);
    final p = MidiImporter().read(bytes).parts.single;
    expect(p.staves.length, 2);
    expect(p.notes.where((n) => n.pitch >= 72).every((n) => n.staff == 0), isTrue);
    expect(p.notes.where((n) => n.pitch < 50).every((n) => n.staff == 1), isTrue);
    expect(p.staves[1].clef, Clef.bass);
  });

  test('SMPTE time division keeps real time', () {
    final bytes = smf(0, 0xE728, [
      track([
        (0, [0x90, 60, 80]),
        (1000, [0x80, 60, 0]),
      ]),
    ]);
    final s = MidiImporter().read(bytes);
    expect(s.ticksPerQuarter, 1000);
    final n = s.parts.single.notes.single;
    expect(s.tempoMap.secondsAt(n.end), closeTo(1.0, 1e-9));
  });

  test('broken files raise ImportException', () {
    expect(() => MidiImporter().read(Uint8List.fromList([1, 2, 3])), throwsA(isA<ImportException>()));
  });

  test('exporter writes type 1 with a conductor track and one track per part', () {
    final b = ScoreBuilder(time: const TimeSignature(3, 4), bpm: 90, title: 'Out');
    b.addPart('A', program: 5);
    b.addPart('B');
    b.note(60, 1);
    b.note(64, 2);
    b.note(48, 3, part: 1);
    final score = b.build();
    final bytes = const MidiExporter().write(score);
    expect(String.fromCharCodes(bytes.sublist(0, 4)), 'MThd');
    expect(bytes[9], 1);
    expect(bytes[11], 3);
    final back = MidiImporter().read(bytes);
    expect(back.meta.title, 'Out');
    expect(back.parts.map((p) => p.name), ['A', 'B']);
    expect(back.parts.first.midiProgram, 5);
    expect(back.measures.first.time, const TimeSignature(3, 4));
    expect(back.tempoMap.changes.single.bpm, closeTo(90, 0.01));
    expect(back.parts.first.notes.map((n) => (n.pitch, n.start, n.duration)), [(60, 0, 480), (64, 480, 960)]);
  });

  test('a note far past any real length is rejected instead of filling memory', () {
    final bytes = smf(0, 96, [
      track([
        (0, [0x90, 60, 100]),
        (1 << 27, [0x80, 60, 0]),
      ]),
    ]);
    expect(() => MidiImporter().read(bytes), throwsA(isA<ImportException>()));
  });
}
