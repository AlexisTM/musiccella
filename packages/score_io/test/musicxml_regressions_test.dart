import 'dart:convert';
import 'dart:typed_data';

import 'package:score_io/score_io.dart';
import 'package:score_model/score_model.dart';
import 'package:test/test.dart';

const _part = '<score-part id="P"><part-name>x</part-name></score-part>';

Score mx(String body, {String partList = _part, String head = ''}) =>
    MusicXmlImporter().read(Uint8List.fromList(utf8.encode(_doc(body, partList: partList, head: head))));

String _doc(String body, {String partList = _part, String head = ''}) =>
    '<score-partwise>$head<part-list>$partList</part-list><part id="P">$body</part></score-partwise>';

String note(
  String step,
  int octave,
  int duration,
  String type, {
  String extra = '',
  String voice = '1',
  int staff = 1,
}) =>
    '<note><pitch><step>$step</step><octave>$octave</octave></pitch><duration>$duration</duration>'
    '<voice>$voice</voice><type>$type</type><staff>$staff</staff>$extra</note>';

String rest(int duration, String type, {String voice = '1', int staff = 1}) =>
    '<note><rest/><duration>$duration</duration><voice>$voice</voice><type>$type</type><staff>$staff</staff></note>';

String attrs(int divisions, {int beats = 4, int type = 4, String extra = ''}) =>
    '<attributes><divisions>$divisions</divisions><time><beats>$beats</beats><beat-type>$type</beat-type></time>$extra</attributes>';

const _triplet = '<time-modification><actual-notes>3</actual-notes><normal-notes>2</normal-notes></time-modification>';

List<int> starts(Score s, [int part = 0]) => [for (final n in s.parts[part].notes) n.start];

List<int> order(Score s) => [
  for (final g in s.playbackOrder.segments)
    for (var m = g.firstMeasure; m <= g.lastMeasure; m++) m,
];

void main() {
  test('UTF-16 without a byte order mark', () {
    final text = _doc('<measure number="1">${attrs(1)}${note('C', 4, 4, 'whole')}</measure>');
    final units = <int>[];
    for (final c in text.codeUnits) {
      units
        ..add(c & 0xff)
        ..add(c >> 8);
    }
    final s = MusicXmlImporter().read(Uint8List.fromList(units), name: 'utf16.xml');
    expect(s.parts.single.notes.single.pitch, 60);
    expect(MusicXmlImporter().canRead(Uint8List.fromList(units), 'utf16.xml'), isTrue);
  });

  test('rounded triplet durations and backups land on exact positions', () {
    final trip = [
      for (final d in [85, 85, 86, 85, 85, 86]) note('C', 5, d, 'eighth', extra: _triplet),
    ].join();
    final s = mx(
      '<measure number="1">${attrs(256, beats: 2)}$trip<backup><duration>512</duration></backup>'
      '${note('C', 4, 512, 'half', voice: '2')}</measure>',
    );
    final ppq = s.ticksPerQuarter;
    expect(starts(s), [0, 0, ppq ~/ 3, 2 * ppq ~/ 3, ppq, 4 * ppq ~/ 3, 5 * ppq ~/ 3]);
  });

  test('the note type wins over a wrong duration', () {
    final s = mx(
      '<measure number="1">${attrs(100)}${note('G', 4, 180, 'half')}${note('A', 4, 200, 'half')}'
      '</measure><measure number="2">${rest(80, 'quarter')}${rest(140, 'quarter')}${note('B', 4, 200, 'half')}</measure>',
    );
    final ppq = s.ticksPerQuarter;
    expect(starts(s), [0, 2 * ppq, 4 * ppq + 2 * ppq]);
    expect(s.measures.map((m) => m.length), [4 * ppq, 4 * ppq]);
  });

  test('a rest inside a triplet without a time modification becomes a triplet rest', () {
    final s = mx(
      '<measure number="1">${attrs(3, beats: 3)}${rest(1, 'eighth')}'
      '${note('D', 5, 1, 'eighth', extra: _triplet)}${note('E', 5, 1, 'eighth', extra: _triplet)}'
      '${note('F', 5, 6, 'half')}</measure>',
    );
    final ppq = s.ticksPerQuarter;
    final r = s.parts.single.staves.single.measures.single.voices.single.elements.first as Rest;
    expect(r.duration, const NotatedDuration(NoteValue.eighth, tuplet: TupletRatio.triplet));
    expect(starts(s), [ppq ~/ 3, 2 * ppq ~/ 3, ppq]);
  });

  test('files without divisions are timed by note types', () {
    final s = mx(
      '<measure number="1"><attributes><time><beats>4</beats><beat-type>4</beat-type></time></attributes>'
      '${note('C', 4, 2048, 'quarter')}${note('D', 4, 2048, 'quarter')}${note('E', 4, 4096, 'half')}</measure>',
    );
    final ppq = s.ticksPerQuarter;
    expect(starts(s), [0, ppq, 2 * ppq]);
  });

  test('a whole-note rest in a shorter bar is a measure rest', () {
    final s = mx(
      '<measure number="1">${attrs(2, beats: 3)}${rest(6, 'whole')}</measure>'
      '<measure number="2">${note('C', 4, 6, 'half', extra: '<dot/>')}</measure>',
    );
    final r = s.parts.single.staves.single.measures.first.voices.single.elements.single as Rest;
    expect(r.wholeMeasure, isTrue);
    expect(s.measures.first.length, 3 * s.ticksPerQuarter);
  });

  test('256th notes keep their value and their timing', () {
    final s = mx(
      '<measure number="1">${attrs(64, beats: 1)}${note('C', 5, 1, '256th')}'
      '${note('D', 5, 63, 'quarter', extra: '')}</measure>',
    );
    final first = s.parts.single.staves.single.measures.single.voices.single.elements.first as Chord;
    expect(first.duration.value, NoteValue.twoHundredFiftySixth);
    expect(s.parts.single.notes[1].start, s.ticksPerQuarter ~/ 64);
  });

  test('voices named with words', () {
    final s = mx(
      '<measure number="1">${attrs(1)}${note('C', 5, 4, 'whole', voice: 'FirstVoice')}'
      '<backup><duration>4</duration></backup>${note('C', 4, 4, 'whole', voice: 'SecondVoice')}</measure>',
    );
    expect(s.parts.single.staves.single.measures.single.voices.map((v) => v.number), [1, 2]);
  });

  group('octave lines', () {
    String body(String head) =>
        '<measure number="1">${attrs(4, beats: 3)}'
        '<direction><direction-type><octave-shift type="down" size="8" number="1"/></direction-type></direction>'
        '${note('F', 5, 2, 'eighth')}'
        '<direction><direction-type><octave-shift type="stop" size="8" number="1"/></direction-type><offset>1</offset></direction>'
        '${note('F', 5, 4, 'quarter')}${note('F', 5, 6, 'quarter', extra: '<dot/>')}</measure>';

    test('notes are written at sounding pitch and shown an octave lower', () {
      final s = mx(body(''));
      expect(s.parts.single.notes.map((n) => n.pitch), [77, 77, 77]);
      final heads = s.parts.single.notes.map((n) => s.index.head(n.head!)!.spelling.name).toList();
      expect(heads, ['F4', 'F4', 'F5']);
    });

    test('Sibelius direct export writes later notes as shown', () {
      const head =
          '<identification><encoding><software>Sibelius 23</software>'
          '<software>Direct export, not from Dolet</software></encoding></identification>';
      final s = mx(body(head), head: head);
      expect(s.parts.single.notes.map((n) => n.pitch), [77, 89, 77]);
    });
  });

  test('percussion sounds its MIDI instrument, or the default kit by staff line', () {
    const list =
        '<score-part id="P"><part-name>Kit</part-name><score-instrument id="P-I37"><instrument-name>Snare</instrument-name></score-instrument>'
        '<midi-instrument id="P-I37"><midi-channel>10</midi-channel><midi-unpitched>38</midi-unpitched></midi-instrument></score-part>';
    String hit(String step, int octave, {String extra = ''}) =>
        '<note><unpitched><display-step>$step</display-step><display-octave>$octave</display-octave></unpitched>'
        '<duration>1</duration><voice>1</voice><type>quarter</type>$extra</note>';
    final mapped = mx(
      '<measure number="1">${attrs(1)}${hit('E', 4, extra: '<instrument id="P-I37"/>')}${rest(3, 'half', voice: '1')}</measure>',
      partList: list,
    );
    expect(mapped.parts.single.notes.single.pitch, 37);
    final kit = mx(
      '<measure number="1">${attrs(1)}${hit('F', 4)}${hit('C', 5)}${hit('G', 5, extra: '<notehead>x</notehead>')}${hit('A', 4)}</measure>',
    );
    expect(kit.parts.single.notes.map((n) => n.pitch), [36, 38, 42, 43]);
  });

  test('cue notes and slash notation are shown but not played', () {
    final s = mx(
      '<measure number="1">${attrs(1)}'
      '<note><cue/><pitch><step>C</step><octave>5</octave></pitch><duration>2</duration><voice>1</voice><type>half</type></note>'
      '${note('D', 5, 2, 'half')}</measure><measure number="2">'
      '<attributes><measure-style><slash type="start"/></measure-style></attributes>${note('B', 4, 4, 'whole')}</measure>',
    );
    expect(s.parts.single.notes.map((n) => n.pitch), [74]);
    final m0 = s.parts.single.staves.single.measures[0].voices.single.elements;
    expect(m0.whereType<Chord>().length, 2);
  });

  test('measure repeat signs replay the measure they stand for', () {
    final s = mx(
      '<measure number="1">${attrs(1)}${note('C', 4, 2, 'half')}${note('D', 4, 2, 'half')}</measure>'
      '<measure number="2"><attributes><measure-style><measure-repeat type="start">1</measure-repeat></measure-style></attributes>'
      '${rest(4, 'whole')}</measure>'
      '<measure number="3"><attributes><measure-style><measure-repeat type="stop"/></measure-style></attributes>'
      '${note('E', 4, 4, 'whole')}</measure>',
    );
    final ppq = s.ticksPerQuarter;
    expect(s.parts.single.notes.map((n) => (n.pitch, n.start ~/ ppq)), [(60, 0), (62, 2), (60, 4), (62, 6), (64, 8)]);
  });

  test('a tie to a note on the other staff stays one sounding note', () {
    final s = mx(
      '<measure number="1">${attrs(1, extra: '<staves>2</staves>')}'
      '${note('C', 4, 2, 'half', extra: '<tie type="start"/><notations><tied type="start"/></notations>')}${rest(2, 'half')}'
      '<backup><duration>4</duration></backup>${rest(2, 'half', voice: '5', staff: 2)}'
      '${note('C', 4, 2, 'half', voice: '5', staff: 2, extra: '<tie type="stop"/><notations><tied type="stop"/></notations>')}</measure>',
    );
    final n = s.parts.single.notes.single;
    expect((n.pitch, n.start, n.duration), (60, 0, 4 * s.ticksPerQuarter));
  });

  group('roadmap words', () {
    String bar(int i, {String before = '', String after = ''}) =>
        '<measure number="${i + 1}">${i == 0 ? attrs(1, beats: 1) : ''}$before${note('C', 5, 1, 'quarter')}$after</measure>';
    String words(String w) => '<direction><direction-type><words>$w</words></direction-type></direction>';
    const segnoSign = '<direction><direction-type><segno/></direction-type></direction>';
    String other(String w) =>
        '<direction><direction-type><other-direction>$w</other-direction></direction-type></direction>';

    test('misplaced signs, font quirks and other-direction text', () {
      final s = mx(
        [
          bar(0, after: segnoSign),
          bar(1),
          bar(2, after: words('To Coda Ø')),
          bar(3),
          bar(4, before: words(r'D.$. al Coda')),
          bar(5, before: other('CODA')),
        ].join(),
      );
      expect(order(s), [0, 1, 2, 3, 1, 2, 5]);
    });

    test('numbered codas and a double segno', () {
      final s = mx(
        [
          bar(0, before: segnoSign),
          bar(1, after: words('To coda II')),
          bar(2, after: words('To coda I')),
          bar(3, after: words('D.S. al Coda I')),
          bar(4, before: '${words('I')}${other('CODA')}'),
          bar(5, after: words('D.S al Coda II')),
          bar(6, before: words('Coda II')),
          bar(7),
        ].join(),
      );
      expect(order(s), [0, 1, 2, 3, 0, 1, 2, 4, 5, 0, 1, 6, 7]);

      final dss = mx(
        [
          bar(0, before: words('segno I')),
          bar(1, after: words('To coda I')),
          bar(2, before: '$segnoSign$segnoSign'),
          bar(3, after: words('To coda II')),
          bar(4, after: words('D.S. I (no repeats) al Coda I')),
          bar(5, before: '<direction><direction-type><coda/></direction-type></direction>'),
          bar(6, after: words('D.S.S al Coda II')),
          bar(7, before: words('Coda II')),
        ].join(),
      );
      expect(order(dss), [0, 1, 2, 3, 4, 0, 1, 5, 6, 2, 3, 7]);
    });
  });

  test('huge staff numbers are clamped instead of allocating that many staves', () {
    final s = mx(
      '<measure number="1">${attrs(1, extra: '<staves>1000000</staves>')}'
      '${note('C', 4, 4, 'whole', staff: 1000000)}</measure>',
    );
    expect(s.parts.single.staves.length, lessThanOrEqualTo(16));
    expect(s.parts.single.notes.single.pitch, 60);
  });

  test('the first part keeps its metronome mark when a later part repeats it at the same spot', () {
    String metro(String dots) =>
        '<direction><direction-type><metronome><beat-unit>quarter</beat-unit>$dots'
        '<per-minute>132</per-minute></metronome></direction-type></direction>';
    String part(String id, String dots) =>
        '<part id="$id"><measure number="1">${attrs(2, beats: 6, type: 8)}${metro(dots)}'
        '${note('C', 4, 6, 'half', extra: '<dot/>')}</measure></part>';
    const list =
        '<score-part id="A"><part-name>a</part-name></score-part><score-part id="B"><part-name>b</part-name></score-part>';
    final xml =
        '<score-partwise><part-list>$list</part-list>'
        '${part('A', '<beat-unit-dot/>')}${part('B', '<beat-unit-dot/><beat-unit-dot/>')}</score-partwise>';
    final s = MusicXmlImporter().read(Uint8List.fromList(utf8.encode(xml)));
    expect(s.tempoMap.changes.map((c) => c.bpm.round()), [198]);
  });

  test('tablature positions are read and a TAB staff repeating the notes does not double them', () {
    String tech(int string, int fret) =>
        '<notations><technical><string>$string</string><fret>$fret</fret></technical></notations>';
    final s = mx(
      '<measure number="1">${attrs(1, extra: '<staves>2</staves><clef number="1"><sign>G</sign><line>2</line>'
          '<clef-octave-change>-1</clef-octave-change></clef><clef number="2"><sign>TAB</sign><line>5</line></clef>'
          '<staff-details number="2"><staff-lines>6</staff-lines></staff-details>')}'
      '${note('E', 4, 2, 'half')}${note('A', 3, 2, 'half', extra: tech(3, 2))}'
      '<backup><duration>4</duration></backup>'
      '${note('E', 4, 2, 'half', staff: 2, extra: tech(2, 5))}${note('A', 3, 2, 'half', staff: 2, extra: tech(3, 2))}'
      '</measure>',
    );
    final part = s.parts.single;
    expect(part.staves, hasLength(1), reason: 'the TAB staff folds into the notation staff');
    expect([for (final n in part.notes) (n.pitch, n.stringNumber, n.fret)], [(64, 2, 5), (57, 3, 2)]);
  });
}
