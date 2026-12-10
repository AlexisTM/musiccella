import 'dart:convert';
import 'dart:typed_data';

import 'package:score_io/score_io.dart';
import 'package:score_model/score_model.dart';
import 'package:test/test.dart';

Score abc(String body) =>
    AbcImporter().read(Uint8List.fromList(utf8.encode('X:1\nT:t\nM:4/4\nL:1/4\nQ:1/4=120\nK:C\n$body')));

List<String> sung(Score s) => [for (final e in lyricEvents(s, s.parts.first.id)) e.text];

void main() {
  test('w: puts one syllable on each note of the line above, rests and tie ends skipped', () {
    final s = abc('C D z E- | E F G2 |]\nw: Twin-kle twin-kle lit-tle\n');
    expect(sung(s), ['Twin', 'kle', 'twin', 'kle', 'lit']);
    final chords = [
      for (final m in s.parts.first.staves.first.measures)
        for (final e in m.voices.first.elements)
          if (e is Chord) e,
    ];
    expect(chords.first.lyrics.single.syllabic, Syllabic.begin);
    expect(chords[1].lyrics.single.syllabic, Syllabic.end);
    expect(chords[3].lyrics, isEmpty, reason: 'the tied E carries the syllable of the first E only');
  });

  test('a chord whose melody moves while an inner note is held still takes a syllable', () {
    final s = abc('[EG] [E-A] [Ec] [Ec] |]\nw: one two three four\n');
    expect(sung(s), ['one', 'two', 'three', 'four']);
  });

  test('w: holds with _, skips with *, joins words with ~ and jumps a bar with |', () {
    final s = abc('C D E F | G A B c |]\nw: Oh_ * so~we | sing\n');
    expect(sung(s), ['Oh', 'so we', 'sing']);
    final first = s.parts.first.staves.first.measures.first.voices.first.elements.first as Chord;
    expect(first.lyrics.single.extend, isTrue);
  });

  test('a repeated passage sings verse 1, then verse 2, each at its own time', () {
    final s = abc('|: C D E F :|\nw: one two three four\nw: five six sev-en\n');
    final events = lyricEvents(s, s.parts.first.id);
    expect([for (final e in events) e.text], ['one', 'two', 'three', 'four', 'five', 'six', 'sev', 'en']);
    expect(events[4].start, s.ticksPerQuarter * 4, reason: 'verse 2 starts on the second pass');
  });

  test('MusicXML lyrics are read with their syllabic and extend', () {
    const xml = '''<?xml version="1.0"?><score-partwise><part-list><score-part id="P1"><part-name>V</part-name></score-part></part-list>
<part id="P1"><measure number="1"><attributes><divisions>1</divisions><time><beats>2</beats><beat-type>4</beat-type></time></attributes>
<note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><lyric number="1"><syllabic>begin</syllabic><text>Hel</text></lyric></note>
<note><pitch><step>D</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><lyric number="1"><syllabic>end</syllabic><text>lo</text><extend/></lyric></note>
</measure></part></score-partwise>''';
    final s = MusicXmlImporter().read(Uint8List.fromList(utf8.encode(xml)));
    final events = lyricEvents(s, s.parts.first.id);
    expect([for (final e in events) '${e.text}:${e.syllabic.name}'], ['Hel:begin', 'lo:end']);
  });
}
