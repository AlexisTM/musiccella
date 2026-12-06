import 'dart:convert';
import 'dart:typed_data';

import 'package:score_io/score_io.dart';
import 'package:score_model/score_model.dart';
import 'package:test/test.dart';

const _onePart = '<Part><Staff id="1"/><trackName>x</trackName></Part>';

Score ms(String staves, {String version = '4.20', String parts = _onePart, String tail = ''}) =>
    MuseScoreImporter().read(
      Uint8List.fromList(
        utf8.encode(
          '<museScore version="$version"><Score><Division>480</Division>$parts$staves$tail</Score></museScore>',
        ),
      ),
    );

String chord(int pitch, String type, {String extra = '', String note = ''}) =>
    '<Chord>$extra<durationType>$type</durationType><Note>$note<pitch>$pitch</pitch></Note></Chord>';

const _common = '<TimeSig><sigN>4</sigN><sigD>4</sigD></TimeSig>';

String quarters(List<int> pitches) => pitches.map((p) => chord(p, 'quarter')).join();

List<int> order(Score s) => [
  for (final g in s.playbackOrder.segments)
    for (var m = g.firstMeasure; m <= g.lastMeasure; m++) m,
];

void main() {
  test('4.4+ ties name their notes and live in the end note', () {
    final s = ms(
      version: '5.00',
      '<Staff id="1"><Measure><eid>A</eid><voice>$_common'
      '${chord(60, 'whole', note: '<eid>N1</eid>')}</voice></Measure>'
      '<Measure><eid>B</eid><voice>${chord(60, 'whole', note: '<eid>N2</eid><Tie><startElement>N1</startElement><endElement>N2</endElement></Tie>')}'
      '</voice></Measure></Staff>',
    );
    final n = s.parts.single.notes.single;
    expect((n.start, n.duration), (0, 3840));
  });

  test('4.4+ spanner map: voltas by measure id, pedal, ottava and trill by tick', () {
    final s = ms(
      version: '5.00',
      '<Staff id="1"><Measure><eid>M0</eid><startRepeat/><voice>$_common${quarters([72, 74, 76, 77])}</voice></Measure>'
      '<Measure><eid>M1</eid><endRepeat>2</endRepeat><voice>${quarters([72, 72, 72, 72])}</voice></Measure>'
      '<Measure><eid>M2</eid><voice>${quarters([74, 74, 74, 74])}</voice></Measure></Staff>',
      tail:
          '<SpannerMap>'
          '<Volta><endHookType>1</endHookType><startElement>M1</startElement><endElement>M1</endElement><endings>1</endings></Volta>'
          '<Volta><startElement>M2</startElement><endElement>M2</endElement><endings>2</endings></Volta>'
          '<Pedal><startTick>1/4</startTick><ticks>1/2</ticks><track>0</track></Pedal>'
          '<Ottava><subtype>8va</subtype><startTick>0/1</startTick><ticks>1/4</ticks><track>0</track></Ottava>'
          '<Trill><subtype>trill</subtype><startTick>1/2</startTick><ticks>1/4</ticks><track>0</track></Trill>'
          '</SpannerMap>',
    );
    expect(order(s), [0, 1, 0, 2]);
    final p = s.parts.single;
    final first = p.notes.first;
    expect((first.pitch, s.index.head(first.head!)!.spelling.name), (84, 'C5'));
    expect(p.controls.map((c) => (c.at, c.value)).take(2), [(480, 127), (1440, 0)]);
    final els = p.staves.single.measures.first.voices.single.elements.cast<Chord>().toList();
    expect(els[2].ornament, Ornament.trill);
  });

  test('markers named only by label, jumps by label, sections and their numbering', () {
    String bar({String extra = '', String voice = ''}) =>
        '<Measure>$extra<voice>$voice${chord(60, 'whole')}</voice></Measure>';
    final s = ms(
      '<Staff id="1">${bar(voice: _common)}${bar(extra: '<LayoutBreak><subtype>section</subtype></LayoutBreak>')}'
      '${bar(extra: '<Marker><label>segno</label></Marker>')}'
      '${bar(extra: '<Marker><text>To Coda</text><label>coda</label></Marker>')}'
      '${bar(extra: '<Jump><jumpTo>segno</jumpTo><playUntil>coda</playUntil><continueAt>codab</continueAt></Jump>')}'
      '${bar(extra: '<Marker><label>codab</label></Marker>')}</Staff>',
    );
    expect(order(s), [0, 1, 2, 3, 4, 2, 3, 5]);
    expect(s.measures.map((m) => m.number), ['1', '2', '1', '2', '3', '4']);
  });

  test('a volta without an end hook lasts until the next end repeat', () {
    String volta(String endings, {bool hook = true}) =>
        '<Spanner type="Volta"><Volta>${hook ? '<endHookType>1</endHookType>' : ''}<endings>$endings</endings></Volta>'
        '<next><location><measures>1</measures></location></next></Spanner>';
    final s = ms(
      '<Staff id="1"><Measure><startRepeat/><voice>$_common${chord(60, 'whole')}</voice></Measure>'
      '<Measure><endRepeat>2</endRepeat><voice>${volta('1')}${chord(62, 'whole')}</voice></Measure>'
      '<Measure><voice>${volta('2', hook: false)}${chord(64, 'whole')}</voice></Measure>'
      '<Measure><endRepeat>2</endRepeat><voice>${chord(65, 'whole')}</voice></Measure>'
      '<Measure><voice>${chord(67, 'whole')}</voice></Measure></Staff>',
    );
    expect(order(s), [0, 1, 0, 2, 3, 0, 4]);
  });

  test('overlapping voltas are split into pieces with the shared endings', () {
    String volta(String endings, int measures) =>
        '<Spanner type="Volta"><Volta><endHookType>1</endHookType><endings>$endings</endings></Volta>'
        '<next><location><measures>$measures</measures></location></next></Spanner>';
    final s = ms(
      '<Staff id="1"><Measure><voice>$_common${chord(60, 'whole')}</voice></Measure>'
      '<Measure><voice>${volta('1, 2', 2)}${volta('1', 1)}${chord(62, 'whole')}</voice></Measure>'
      '<Measure><endRepeat>2</endRepeat><voice>${chord(64, 'whole')}</voice></Measure>'
      '<Measure><voice>${chord(65, 'whole')}</voice></Measure></Staff>',
    );
    expect(order(s), [0, 1, 2, 0, 2, 3]);
  });

  test('drum notes are placed by the kit and notes set not to play are silent', () {
    const parts =
        '<Part><Staff id="1"><StaffType group="percussion"><name>perc5Line</name></StaffType></Staff>'
        '<Instrument><useDrumset>1</useDrumset><Drum pitch="38"><line>3</line></Drum><Drum pitch="36"><line>7</line></Drum></Instrument></Part>';
    final s = ms(
      parts: parts,
      '<Staff id="1"><Measure><voice>$_common${chord(38, 'quarter')}${chord(36, 'quarter', note: '<play>0</play>')}'
      '<Rest><durationType>half</durationType></Rest></voice></Measure></Staff>',
    );
    final notes = s.parts.single.notes;
    expect(notes.single.pitch, 38);
    expect(s.index.head(notes.single.head!)!.spelling.name, 'C5');
    final heads = s.parts.single.staves.single.measures.single.voices.single.elements.whereType<Chord>();
    expect(heads.map((c) => c.heads.single.spelling.name), ['C5', 'F4']);
  });

  test('nested tuplets keep exact timing', () {
    final inner = List.filled(5, chord(76, '16th')).join();
    final s = ms(
      '<Staff id="1"><Measure><voice>$_common'
      '<Tuplet><normalNotes>2</normalNotes><actualNotes>3</actualNotes><baseNote>quarter</baseNote></Tuplet>'
      '${chord(72, 'quarter')}'
      '<Tuplet><normalNotes>4</normalNotes><actualNotes>5</actualNotes><baseNote>16th</baseNote></Tuplet>$inner<endTuplet/>'
      '${chord(74, 'quarter')}<endTuplet/>${chord(77, 'half')}</voice></Measure></Staff>',
    );
    expect(s.parts.single.notes.map((n) => n.start), [0, 320, 384, 448, 512, 576, 640, 960]);
  });

  test('2.x layout with tick and track, and a stretched local time signature', () {
    const parts = '<Part><Staff id="1"/><Staff id="2"/><trackName>x</trackName></Part>';
    final local = List.filled(
      6,
      '<Chord><durationType>eighth</durationType><dots>1</dots><Note><pitch>48</pitch></Note></Chord>',
    ).join();
    final s = ms(
      version: '2.06',
      parts: parts,
      '<Staff id="1"><Measure number="1"><TimeSig><sigN>3</sigN><sigD>4</sigD></TimeSig>'
      '${chord(72, 'half')}${chord(74, 'quarter')}<tick>0</tick>'
      '<Chord><track>1</track><durationType>quarter</durationType><Note><track>1</track><pitch>64</pitch></Note></Chord>'
      '<Rest><track>1</track><durationType>half</durationType></Rest></Measure>'
      '<Measure number="2">${chord(72, 'half', extra: '<dots>1</dots>')}</Measure></Staff>'
      '<Staff id="2"><Measure number="1"><TimeSig><sigN>18</sigN><sigD>16</sigD><stretchN>3</stretchN><stretchD>2</stretchD></TimeSig>'
      '$local</Measure><Measure number="2"><TimeSig><sigN>3</sigN><sigD>4</sigD></TimeSig>'
      '${chord(48, 'half', extra: '<dots>1</dots>')}</Measure></Staff>',
    );
    expect(s.measures.map((m) => m.length), [1440, 1440]);
    final p = s.parts.single;
    expect(p.notes.where((n) => n.staff == 0 && n.voice == 2).single.start, 0);
    expect(p.notes.where((n) => n.staff == 1).map((n) => n.start), [0, 240, 480, 720, 960, 1200, 1440]);
  });

  test('measure repeat signs replay the measure before', () {
    final s = ms(
      '<Staff id="1"><Measure><voice>$_common${quarters([60, 62, 64, 65])}</voice></Measure>'
      '<Measure><measureRepeatCount>1</measureRepeatCount><voice><MeasureRepeat><subtype>1</subtype>'
      '<durationType>measure</durationType><duration>4/4</duration></MeasureRepeat></voice></Measure></Staff>',
    );
    expect(s.parts.single.notes.map((n) => n.pitch), [60, 62, 64, 65, 60, 62, 64, 65]);
  });
}
