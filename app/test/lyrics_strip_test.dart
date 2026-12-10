import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:musiccella/views/lyrics_strip.dart';
import 'package:score_io/score_io.dart';

void main() {
  testWidgets('the line being sung lights up syllable by syllable, the next line waits below', (tester) async {
    final s = AbcImporter().read(
      Uint8List.fromList(
        utf8.encode(
          'X:1\nT:t\nM:4/4\nL:1/4\nQ:1/4=120\nK:C\nC C G G | A A G2 | F F E E | D D C2 |]\n'
          'w: Twin-kle twin-kle lit-tle star, how I won-der what you are.\n',
        ),
      ),
    );
    final position = ValueNotifier<double>(s.ticksPerQuarter * 1.5);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LyricsStrip(score: s, part: s.parts.first.id, position: position),
        ),
      ),
    );
    final texts = tester.widgetList<RichText>(find.byType(RichText)).map((t) => t.text.toPlainText()).toList();
    expect(texts, ['Twin-kle twin-kle lit-tle star,', 'how I won-der what you are.']);
    final current = tester.widgetList<RichText>(find.byType(RichText)).first.text as TextSpan;
    final bold = [
      for (final c in (current.children!.first as TextSpan).children!.cast<TextSpan>())
        if (c.style?.fontWeight == FontWeight.w700) c.text,
    ];
    expect(bold, ['Twin-', 'kle'], reason: 'two quarters in, two syllables are sung');
    position.value = s.ticksPerQuarter * 9.0;
    await tester.pump();
    final now = tester.widgetList<RichText>(find.byType(RichText)).map((t) => t.text.toPlainText()).toList();
    expect(now.first, 'how I won-der what you are.');
  });
}
