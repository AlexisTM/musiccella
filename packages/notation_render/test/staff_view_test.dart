import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notation_render/notation_render.dart';
import 'package:score_model/score_model.dart';

import 'support/score_kit.dart';

void main() {
  testWidgets('pinch zooms pixels per quarter, position repaints without rebuild', (tester) async {
    final s = kitScore([
      const KitMeasure([
        ['C4/4 D4/4 E4/4 F4/4'],
      ]),
      const KitMeasure([
        ['G4/1'],
      ]),
    ]);
    final position = ValueNotifier(0.0);
    final zooms = <double>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 800,
            height: 160,
            child: StaffView(score: s, part: 'P1', position: position, onZoomChanged: zooms.add),
          ),
        ),
      ),
    );
    StaffPainter painter() =>
        tester.widgetList<CustomPaint>(find.byType(CustomPaint)).map((c) => c.painter).whereType<StaffPainter>().single;
    final before = painter();
    final auto = before.layout.autoSpacesPerQuarter * before.layout.staffSpace;
    expect(before.layout.pixelsPerQuarter, closeTo(auto, 1e-9));

    position.value = 960;
    await tester.pump();
    expect(identical(painter(), before), isTrue);

    final centre = tester.getCenter(find.byType(StaffView));
    final a = await tester.startGesture(centre - const Offset(40, 0), pointer: 1);
    final b = await tester.startGesture(centre + const Offset(40, 0), pointer: 2);
    await tester.pump();
    await a.moveBy(const Offset(-40, 0));
    await b.moveBy(const Offset(40, 0));
    await tester.pump();
    await a.up();
    await b.up();
    await tester.pump();

    expect(zooms.last, closeTo(2, 0.05));
    expect(painter().layout.pixelsPerQuarter, closeTo(2 * auto, 0.05 * auto));
    expect(identical(painter().layout.engraving, before.layout.engraving), isTrue);
  });

  testWidgets('scroll eases through the room before a change instead of jumping', (tester) async {
    final s = kitScore([
      const KitMeasure([
        ['C5/2 D5/4 E5/8 F5/16 G5/32 A5/32'],
      ]),
      const KitMeasure(
        [
          ['B4/1'],
        ],
        key: KeySignature(-6),
        time: TimeSignature(3, 4),
      ),
    ]);
    final position = ValueNotifier(0.0);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 800,
            height: 160,
            child: StaffView(score: s, part: 'P1', position: position),
          ),
        ),
      ),
    );
    final painter = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((c) => c.painter)
        .whereType<StaffPainter>()
        .single;
    final l = painter.layout;
    const bar = 1920;
    expect(l.engraving.breakpoints, isNotEmpty);

    double peak(double Function(double t) x) {
      var top = 0.0;
      for (var t = 0.0; t < bar + 480; t += 5) {
        top = math.max(top, (x(t + 5) - x(t)) / 5);
      }
      return top / l.pixelsPerTick;
    }

    double scrolled(double t) {
      position.value = t;
      return l.xOfTick(painter.position.value);
    }

    expect(peak(l.xOfTick), greaterThan(3.5));
    expect(peak(scrolled), lessThan(2));
    expect(scrolled(bar.toDouble()), closeTo(l.xOfTick(bar), 1e-6));
    expect(scrolled(bar + 240.0), closeTo(l.xOfTick(bar + 240), 1e-6));
  });
}
