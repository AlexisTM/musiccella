import 'package:score_io/score_io.dart';
import 'package:score_model/score_model.dart';
import 'package:test/test.dart';

Score perf(List<(int, int, int)> notes, {List<MeasureInfo> measures = const [], int staff = 0}) {
  var id = 1;
  return Score(
    meta: const ScoreMeta(),
    ticksPerQuarter: 480,
    measures: measures,
    parts: [
      Part(
        id: 'P1',
        name: 'Line',
        staves: const [],
        notes: [for (final (p, s, d) in notes) NoteEvent(id: id++, pitch: p, start: s, duration: d, staff: staff)],
      ),
    ],
    tempoMap: TempoMap.constant(480, 100),
  );
}

List<Element> voiceOf(Score s, int measure, [int voice = 1, int staff = 0]) =>
    s.parts.first.staves[staff].measures[measure].voices.firstWhere((v) => v.number == voice).elements;

String show(List<Element> els) => els
    .map((e) {
      final d = e.duration;
      final what = e is Chord ? e.heads.map((h) => h.spelling.name).join('+') : 'rest';
      final tie = e is Chord && e.heads.first.tie != TieRole.none ? ' ${e.heads.first.tie.name}' : '';
      return '${e.offset}:$what:${d.value.name}${'.' * d.dots}${d.tuplet == null ? '' : '/3'}$tie';
    })
    .join(' ');

void main() {
  test('jittered melody snaps to the sixteenth grid', () {
    final s = Quantizer().buildNotation(
      perf([(60, 5, 470), (62, 478, 230), (64, 725, 240), (65, 955, 980), (67, 1925, 1900)]),
    );
    expect(s.measures.length, 2);
    expect(show(voiceOf(s, 0)), '0:C4:quarter 480:D4:eighth 720:E4:eighth 960:F4:half');
    expect(show(voiceOf(s, 1)), '0:G4:whole');
    final beams = voiceOf(s, 0).whereType<Chord>().map((c) => c.beam).toList();
    expect(beams, [BeamRole.none, BeamRole.begin, BeamRole.end, BeamRole.none]);
  });

  test('performance timing is untouched and heads are linked', () {
    final input = perf([(60, 5, 470), (62, 478, 230), (64, 725, 240)]);
    final s = Quantizer().buildNotation(input);
    final before = input.parts.first.notes;
    final after = s.parts.first.notes;
    for (var i = 0; i < before.length; i++) {
      expect(
        (after[i].id, after[i].pitch, after[i].start, after[i].duration, after[i].velocity),
        (before[i].id, before[i].pitch, before[i].start, before[i].duration, before[i].velocity),
      );
      expect(s.index.head(after[i].head!)!.spelling.pitch, after[i].pitch);
    }
    expect(s.tempoMap, input.tempoMap);
  });

  test('three even notes in a beat become a triplet', () {
    final s = Quantizer().buildNotation(
      perf([(60, 0, 150), (62, 162, 150), (64, 318, 150), (65, 480, 470), (67, 960, 950)]),
    );
    final els = voiceOf(s, 0);
    expect(show(els), '0:C4:eighth/3 160:D4:eighth/3 320:E4:eighth/3 480:F4:quarter 960:G4:half');
    final tuplets = els.take(3).map((e) => (e as Chord).tuplet!).toList();
    expect(tuplets.map((t) => t.position), [TupletPosition.start, TupletPosition.middle, TupletPosition.stop]);
    expect(tuplets.map((t) => t.group).toSet().length, 1);
    expect(tuplets.first.ratio, TupletRatio.triplet);
  });

  test('straight eighths stay straight', () {
    final s = Quantizer().buildNotation(perf([(60, 10, 220), (62, 230, 240), (64, 480, 1440)]));
    expect(show(voiceOf(s, 0)), '0:C4:eighth 240:D4:eighth 480:E4:half.');
  });

  test('a note over the barline is tied and keeps one event', () {
    final s = Quantizer().buildNotation(perf([(60, 0, 960), (62, 960, 480), (64, 1440, 960), (65, 2400, 1440)]));
    expect(show(voiceOf(s, 0)), '0:C4:half 960:D4:quarter 1440:E4:quarter start');
    expect(show(voiceOf(s, 1)), '0:E4:quarter stop 480:F4:half.');
    final e = s.parts.first.notes.firstWhere((n) => n.pitch == 64);
    expect(e.duration, 960);
    expect(s.index.locate(e.head!)!.measure, 0);
  });

  test('a rest before triplets in a lower voice is a triplet value, so the bar adds up', () {
    final s = Quantizer().buildNotation(
      Score(
        meta: const ScoreMeta(),
        ticksPerQuarter: 384,
        measures: const [],
        parts: [
          Part(
            id: 'P1',
            name: 'Line',
            staves: const [],
            notes: [
              for (var i = 0; i < 7; i++) NoteEvent(id: i + 1, pitch: 66 + i, start: 256 + 128 * i, duration: 128, staff: 0),
              const NoteEvent(id: 20, pitch: 88, start: 0, duration: 1536, staff: 0),
            ],
          ),
        ],
        tempoMap: TempoMap.constant(384, 100),
      ),
    );
    final bar = voiceOf(s, 0, 2);
    expect(bar.fold<int>(0, (t, e) => t + e.ticks(384)), 1536);
    expect(show(bar).split(' ').first, '0:rest:quarter/3');
  });

  test('gaps become rests and empty bars get a whole-measure rest', () {
    final s = Quantizer().buildNotation(perf([(60, 480, 480), (62, 3840, 480)]));
    expect(show(voiceOf(s, 0)), '0:rest:quarter 480:C4:quarter 960:rest:half');
    final empty = voiceOf(s, 1).single as Rest;
    expect(empty.wholeMeasure, isTrue);
    expect(show(voiceOf(s, 2)), '0:D4:quarter 480:rest:quarter 960:rest:half');
  });

  test('a held low note under a moving line splits into two voices', () {
    final s = Quantizer().buildNotation(
      perf([(60, 0, 1920), (76, 0, 480), (74, 480, 480), (72, 960, 480), (71, 1440, 480)]),
    );
    expect(show(voiceOf(s, 0, 1)), '0:E5:quarter 480:D5:quarter 960:C5:quarter 1440:B4:quarter');
    expect(show(voiceOf(s, 0, 2)), '0:C4:whole');
    final notes = s.parts.first.notes;
    expect(notes.firstWhere((n) => n.pitch == 60).voice, 2);
    expect(notes.firstWhere((n) => n.pitch == 74).voice, 1);
  });

  test('chords stay together in one voice', () {
    final s = Quantizer().buildNotation(perf([(60, 0, 960), (64, 4, 950), (67, 8, 958), (72, 960, 960)]));
    expect(show(voiceOf(s, 0)), '0:C4+E4+G4:half 960:C5:half');
  });

  test('key is estimated and notes are spelled in it', () {
    final dMajor = [62, 64, 66, 67, 69, 71, 73, 74, 69, 66, 62, 69, 62, 66, 69, 74];
    final s = Quantizer().buildNotation(perf([for (var i = 0; i < dMajor.length; i++) (dMajor[i], i * 480, 470)]));
    expect(s.measures.first.key, const KeySignature(2));
    final fSharp = s.index.head(s.parts.first.notes[2].head!)!;
    expect(fSharp.spelling, const Spelling(Step.f, 4, 1));

    final fMajor = [65, 67, 69, 70, 72, 74, 76, 77, 72, 69, 65, 72, 65, 69, 72, 70];
    final f = Quantizer().buildNotation(perf([for (var i = 0; i < fMajor.length; i++) (fMajor[i], i * 480, 470)]));
    expect(f.measures.first.key, const KeySignature(-1));
    expect(f.index.head(f.parts.first.notes[3].head!)!.spelling, const Spelling(Step.b, 4, -1));
  });

  test('a stated key wins over estimation and minor raises the leading tone', () {
    final s = Quantizer().buildNotation(
      perf(
        [(57, 0, 480), (68, 480, 480), (69, 960, 960)],
        measures: const [
          MeasureInfo(
            index: 0,
            start: 0,
            length: 1920,
            time: TimeSignature.common,
            key: KeySignature(0, KeyMode.minor),
          ),
        ],
      ),
    );
    expect(s.measures.first.key, const KeySignature(0, KeyMode.minor));
    expect(s.index.head(s.parts.first.notes[1].head!)!.spelling, const Spelling(Step.g, 4, 1));
  });

  test('time signature changes and pickups come from the measures', () {
    final s = Quantizer().buildNotation(
      perf(
        [(67, 0, 480), (72, 480, 1440), (74, 1920, 1440)],
        measures: const [
          MeasureInfo(index: 0, start: 0, length: 480, time: TimeSignature(1, 4), implicit: true),
          MeasureInfo(index: 1, start: 480, length: 1440, time: TimeSignature(3, 4)),
        ],
      ),
    );
    expect(s.measures.map((m) => m.length), [480, 1440, 1440]);
    expect(show(voiceOf(s, 1)), '0:C5:half.');
    expect(s.measures[1].time, const TimeSignature(3, 4));
  });

  test('low lines get a bass clef', () {
    final s = Quantizer().buildNotation(perf([(40, 0, 960), (43, 960, 960)]));
    expect(s.parts.first.staves.first.clef, Clef.bass);
  });
}
