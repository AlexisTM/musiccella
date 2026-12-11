import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notation_render/notation_render.dart';
import 'package:notation_render/src/engraving.dart';
import 'package:score_model/score_model.dart';

import 'support/score_kit.dart';

const _bar = 1920;

Score _changing({KeySignature? key, TimeSignature? time}) => kitScore([
  const KitMeasure([
    ['C5/2 D5/4 E5/8 F5/16 G5/16'],
  ]),
  KitMeasure(
    [
      [time == null ? 'A5/4 G5/4 F5/4 E5/4' : 'A5/4 G5/4 F5/4'],
    ],
    key: key,
    time: time,
  ),
  KitMeasure([
    [time == null ? 'D5/1' : 'D5/2.'],
  ]),
]);

/// Left and right edge of the change glyphs at [tick], those after the
/// barline or the clefs before it.
(double, double) _changeSpan(StaffLayout l, int tick, {bool before = false}) {
  final sp = l.staffSpace;
  final bar = _barlineX(l, tick);
  var left = double.infinity, right = double.negativeInfinity;
  for (final it in l.engraving.items) {
    if (it.kind != ItemKind.glyph || it.ink != ItemInk.plain || it.t0 != tick || it.dx0 >= 0) continue;
    final g = it.glyph!;
    final x = l.xOfTick(it.t0) + it.dx0 * sp;
    if ((x < bar) != before) continue;
    if (x + g.left * it.scale * sp < left) left = x + g.left * it.scale * sp;
    if (x + g.right * it.scale * sp > right) right = x + g.right * it.scale * sp;
  }
  return (left, right);
}

double _barlineX(StaffLayout l, int tick) {
  final it = l.engraving.items.singleWhere(
    (it) => it.kind == ItemKind.line && it.t0 == tick && it.t1 == tick && it.dx0 == it.dx1 && it.y0 != it.y1,
  );
  return l.xOfTick(tick) + it.dx0 * l.staffSpace;
}

void _expectChangeInGap(StaffLayout l) {
  final sp = l.staffSpace;
  final last = l.heads.lastWhere((h) => h.tick < _bar);
  final first = l.heads.firstWhere((h) => h.tick == _bar);
  final (left, right) = _changeSpan(l, _bar);
  final bar = _barlineX(l, _bar);
  expect(left.isFinite && right > left, isTrue);
  expect(bar, greaterThan(l.headX(last) + 0.7 * sp), reason: 'barline clears the last head');
  expect(left, greaterThan(bar + 0.3 * sp), reason: 'change starts after the barline');
  expect(right, lessThan(l.headX(first) - 0.7 * sp), reason: 'change ends before the first head');
}

Score _clefChanging({KeySignature? key}) => kitScore(
  [
    const KitMeasure([
      ['C5/2 D5/4 E5/8 F5/16 G5/16'],
      ['C3/2 D3/4 E3/8 F3/16 G3/16'],
    ]),
    KitMeasure(
      [
        ['A5/1'],
        ['C5/1'],
      ],
      key: key,
      clefChanges: const {
        1: [ClefChange(0, Clef.treble)],
      },
    ),
  ],
  clefs: [Clef.treble, Clef.bass],
);

void main() {
  test('a clef change sits before the barline, clear of the last note', () {
    for (final key in [null, const KeySignature(-3)]) {
      for (final ppq in [null, 200.0]) {
        final l = StaffLayout.compute(
          _clefChanging(key: key),
          part: 'P1',
          pixelsPerQuarter: ppq,
        );
        final sp = l.staffSpace;
        final last = l.heads.lastWhere((h) => h.tick < _bar);
        final bar = _barlineX(l, _bar);
        final (left, right) = _changeSpan(l, _bar, before: true);
        expect(right - left, greaterThan(sp), reason: 'a clef is drawn');
        expect(left, greaterThan(l.headX(last) + 0.7 * sp), reason: 'clef clears the last head');
        expect(right, lessThan(bar - 0.3 * sp), reason: 'clef ends before the barline');
        final (kl, kr) = _changeSpan(l, _bar);
        if (key == null) {
          expect(kl.isFinite, isFalse, reason: 'nothing after the barline');
        } else {
          expect(kl, greaterThan(bar + 0.3 * sp));
          expect(kr, lessThan(l.headX(l.heads.firstWhere((h) => h.tick == _bar)) - 0.7 * sp));
        }
        expect(
          l.xOfTick(_bar) - _bar * l.pixelsPerTick,
          greaterThanOrEqualTo(right - left + (key == null ? 0 : kr - kl)),
        );
      }
    }
  });

  test('a key change sits between the barline and the first note', () {
    for (final ppq in [null, 200.0]) {
      _expectChangeInGap(
        StaffLayout.compute(
          _changing(key: const KeySignature(6)),
          part: 'P1',
          pixelsPerQuarter: ppq,
        ),
      );
    }
  });

  test('a time change sits between the barline and the first note', () {
    for (final ppq in [null, 200.0]) {
      _expectChangeInGap(
        StaffLayout.compute(
          _changing(time: const TimeSignature(3, 4)),
          part: 'P1',
          pixelsPerQuarter: ppq,
        ),
      );
    }
  });

  test('spacing stays linear away from a change and grows only before it', () {
    final l = StaffLayout.compute(_changing(key: const KeySignature(6)), part: 'P1', pixelsPerQuarter: 60);
    final ppt = l.pixelsPerTick;
    expect(l.xOfTick(1800) - l.xOfTick(0), closeTo(1800 * ppt, 1e-9));
    expect(l.xOfTick(_bar * 2) - l.xOfTick(_bar), closeTo(_bar * ppt, 1e-9));
    final (left, right) = _changeSpan(l, _bar);
    final extra = l.xOfTick(_bar) - _bar * ppt;
    expect(extra, greaterThanOrEqualTo(right - left));
    final zoomed = l.copyWith(pixelsPerQuarter: 120);
    expect(zoomed.xOfTick(_bar) - _bar * zoomed.pixelsPerTick, closeTo(extra, 1e-9));
  });

  test('tickToX and xToTick round trip and never go backwards', () {
    final s = kitScore([
      const KitMeasure([
        ['C5/4 D5/4 E5/4 F5/4'],
      ]),
      const KitMeasure([
        ['R'],
      ], key: KeySignature(-4)),
      const KitMeasure(
        [
          ['G5/4 A5/4 B5/4'],
        ],
        time: TimeSignature(3, 4),
        key: KeySignature(3),
      ),
      const KitMeasure([
        ['C5/2.'],
      ]),
    ]);
    for (final l in [
      StaffLayout.compute(s, part: 'P1'),
      StaffLayout.compute(s, part: 'P1', pixelsPerQuarter: 7, staffSpace: 16),
    ]) {
      final map = l.tickMap;
      expect(map.breakpoints.length, 4);
      var prev = double.negativeInfinity;
      for (var t = -500.0; t < l.endTick + 500; t += 3.7) {
        final x = map.tickToX(t);
        expect(x, greaterThan(prev));
        expect(map.xToTick(x), closeTo(t, 1e-6));
        prev = x;
      }
      for (final (t, _) in map.breakpoints) {
        expect(map.xToTick(map.tickToX(t)), closeTo(t, 1e-6));
      }
      expect(l.tickOfX(l.xOfTick(4000)), closeTo(4000, 1e-6));
    }
  });

  test('a score without changes maps ticks linearly', () {
    final l = StaffLayout.compute(_changing(), part: 'P1', pixelsPerQuarter: 50);
    expect(l.tickMap.breakpoints, isEmpty);
    expect(l.xOfTick(1440), 150);
    expect(l.tickOfX(150), 1440);
  });

  test('every head is under the playhead at its own tick', () {
    final s = _changing(key: const KeySignature(6), time: const TimeSignature(3, 4));
    final l = StaffLayout.compute(s, part: 'P1');
    final position = ValueNotifier<double>(0);
    final painter = StaffPainter(layout: l, position: position, playheadFraction: 0.3);
    const width = 800.0;
    expect(l.heads.where((h) => h.tick >= _bar), isNotEmpty);
    for (final h in l.heads) {
      expect(h.dx, 0);
      expect(l.headX(h), closeTo(l.tickMap.tickToX(h.tick), 1e-9));
      position.value = h.tick.toDouble();
      expect(painter.originX(width) + l.headX(h), closeTo(width * 0.3, 1e-9));
    }
  });

  test('nothing is anchored inside the stretch before a change', () {
    final s = kitScore(
      [
        const KitMeasure([
          ['C5/4 D5/4 E5/4 F5/4'],
          ['R'],
        ]),
        const KitMeasure([
          ['G5/1'],
          ['C3/1'],
        ], key: KeySignature(2)),
      ],
      clefs: [Clef.treble, Clef.bass],
    );
    final l = StaffLayout.compute(s, part: 'P1');
    final bps = l.tickMap.breakpoints;
    expect(bps.map((b) => b.$1), [1440, 1920]);
    expect(bps.first.$2, 0);
    for (final it in l.engraving.items) {
      for (final t in [it.t0, it.t1]) {
        expect(t > 1440 && t < 1920, isFalse);
      }
    }
  });
}
