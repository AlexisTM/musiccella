import 'dart:async';

import 'package:audio_io/audio_io.dart' show TunerReading;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:instrument_kit/instrument_kit.dart';
import 'package:musiccella/data/db.dart';
import 'package:musiccella/platform/keep_awake.dart';
import 'package:musiccella/screens/tuner_screen.dart';
import 'package:musiccella/state/providers.dart';
import 'package:musiccella/state/services.dart';
import 'package:musiccella/state/tuning.dart';
import 'package:musiccella/theme.dart';
import 'package:musiccella/views/tuner_meter.dart';

TunerReading _reading(int pitch, double cents) =>
    TunerReading(hz: 440.0 * (1 + cents / 1731), confidence: 0.95, pitch: pitch, cents: cents);

Future<void> _pumpMeter(WidgetTester tester, double? cents) async {
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(useMaterial3: true),
      home: Scaffold(
        body: Center(
          child: SizedBox(width: 600, height: 120, child: TunerMeter(cents: cents)),
        ),
      ),
    ),
  );
  await tester.pump(TunerMeter.glide);
}

AppDatabase _memoryDb() {
  final db = AppDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  return db;
}

List<Color?> _barColours(WidgetTester tester) => [
  for (var i = 0; i < TunerMeter.defaultBars; i++)
    (tester.widget<DecoratedBox>(find.byKey(TunerMeter.barKey(i))).decoration as BoxDecoration).color,
];

Future<void> _pumpScreen(
  WidgetTester tester,
  Stream<TunerReading?> readings, {
  InstrumentProfile? profile,
  Size size = const Size(915, 412),
  bool tv = false,
  AppDatabase? db,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        tunerReadingsProvider.overrideWith((ref) => readings),
        activeInstrumentProvider.overrideWith((ref) => profile ?? Profiles.piano()),
        databaseProvider.overrideWithValue(db ?? _memoryDb()),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(tv ? Brightness.dark : Brightness.light, tv: tv),
        home: const TunerScreen(),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

Color? _textColour(WidgetTester tester, String text) => tester.widget<Text>(find.text(text)).style?.color;

void main() {
  testWidgets('meter lights green bars within tolerance and none outside', (tester) async {
    await _pumpMeter(tester, 3);
    var colours = _barColours(tester);
    expect(colours.where((c) => c == FeedbackColours.good), isNotEmpty);
    expect(colours.where((c) => c == FeedbackColours.early || c == FeedbackColours.wrong), isEmpty);

    await _pumpMeter(tester, -inTuneCents);
    expect(_barColours(tester).where((c) => c == FeedbackColours.good), isNotEmpty, reason: 'edge of tolerance');

    await _pumpMeter(tester, 12);
    colours = _barColours(tester);
    expect(colours.where((c) => c == FeedbackColours.good), isEmpty);
    final amber = [
      for (final (i, c) in colours.indexed)
        if (c == FeedbackColours.early) i,
    ];
    expect(amber, isNotEmpty);
    expect(amber.every((i) => i >= TunerMeter.defaultBars ~/ 2), isTrue, reason: 'sharp lights the right half');

    await _pumpMeter(tester, -40);
    colours = _barColours(tester);
    expect(colours.where((c) => c == FeedbackColours.good), isEmpty);
    final red = [
      for (final (i, c) in colours.indexed)
        if (c == FeedbackColours.wrong) i,
    ];
    expect(red, isNotEmpty);
    expect(red.every((i) => i <= TunerMeter.defaultBars ~/ 2), isTrue, reason: 'flat lights the left half');

    await _pumpMeter(tester, null);
    expect(
      _barColours(tester)
          .where((c) => {FeedbackColours.good, FeedbackColours.early, FeedbackColours.wrong}.contains(c)),
      isEmpty,
    );
  });

  for (final (name, size, tv) in [
    ('phone', const Size(915, 412), false),
    ('tablet', const Size(1280, 800), false),
    ('tv', const Size(960, 540), true),
  ]) {
    testWidgets('screen shows the note and in tune on $name, back button focused', (tester) async {
      await _pumpScreen(tester, Stream.value(_reading(69, 1.2)), size: size, tv: tv);
      expect(find.text('A'), findsOneWidget);
      expect(find.text('4'), findsOneWidget);
      expect(find.text('In tune'), findsOneWidget);
      expect(find.textContaining('Hz'), findsOneWidget);
      expect(_textColour(tester, 'A'), FeedbackColours.good);
      expect(find.textContaining('Concert'), findsNothing);
      final focused = FocusManager.instance.primaryFocus?.context;
      expect(focused?.findAncestorWidgetOfExactType<IconButton>()?.tooltip, 'Back');
    });
  }

  testWidgets('screen shows written pitch and the concert pitch for a transposing instrument', (tester) async {
    await _pumpScreen(tester, Stream.value(_reading(84, 14.4)), profile: Profiles.recorder());
    expect(find.text('C'), findsOneWidget);
    expect(find.text('5'), findsOneWidget);
    expect(find.text('Concert C6'), findsOneWidget);
    expect(find.text('+14 cents'), findsOneWidget);
    expect(_textColour(tester, 'C'), isNot(FeedbackColours.good));
  });

  testWidgets('screen waits for a note when nothing is heard', (tester) async {
    await _pumpScreen(tester, Stream.value(null));
    expect(find.text('Play a note'), findsOneWidget);
    expect(find.text('In tune'), findsNothing);
    expect(find.byKey(TunerMeter.needleKey), findsNothing);
  });

  testWidgets('plain words say which way to turn', (tester) async {
    final readings = StreamController<TunerReading?>();
    addTearDown(readings.close);
    await _pumpScreen(tester, readings.stream);
    readings.add(_reading(69, -12));
    await tester.pump();
    expect(find.text('Too low, tune up'), findsOneWidget);
    expect(find.text('-12 cents'), findsOneWidget);
    readings.add(_reading(69, 9));
    await tester.pump();
    expect(find.text('Too high, tune down'), findsOneWidget);
  });

  testWidgets('the needle glides to each new reading instead of jumping', (tester) async {
    await _pumpMeter(tester, -20);
    double x() => tester.getCenter(find.byKey(TunerMeter.needleKey)).dx;
    final start = x();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(child: SizedBox(width: 600, height: 120, child: TunerMeter(cents: 20))),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 30));
    final during = x();
    await tester.pump(TunerMeter.glide);
    final end = x();
    expect(during, greaterThan(start));
    expect(during, lessThan(end));
    expect(end - start, closeTo(600 * 40 / 100 * 20 / 21, 8));
  });

  testWidgets('the tuner keeps the screen on while shown, and lets it sleep after', (tester) async {
    final calls = <bool>[];
    final was = KeepAwake.toggle;
    KeepAwake.toggle = (on) async => calls.add(on);
    addTearDown(() => KeepAwake.toggle = was);
    await _pumpScreen(tester, Stream.value(_reading(69, 0)));
    expect(calls, [true]);
    await tester.pumpWidget(const SizedBox());
    expect(calls, [true, false]);
  });

  testWidgets('a piano says it learns, then how many notes it has learned', (tester) async {
    final db = _memoryDb();
    await _pumpScreen(tester, Stream.value(_reading(69, 0)), db: db);
    expect(find.textContaining('Learns your piano as you play'), findsOneWidget);
    final container = ProviderScope.containerOf(tester.element(find.byType(TunerScreen)));
    await tester.runAsync(() => container.read(instrumentTuningProvider.notifier).record(84, 0.006, 1e-4));
    await tester.pump();
    expect(find.textContaining('Fitted to your piano: 1 notes'), findsOneWidget);
  });

  for (final (problem, text) in [(MicProblem.missing, 'no microphone'), (MicProblem.denied, 'system settings')]) {
    testWidgets('screen explains the microphone problem: ${problem.name}', (tester) async {
      await _pumpScreen(tester, Stream.error(TunerMicException(problem)));
      expect(find.textContaining(text), findsOneWidget);
      expect(find.text('Play a note'), findsNothing);
    });
  }

  for (final (name, cents) in [('in_tune', 2.0), ('sharp', 18.0)]) {
    testWidgets('meter golden $name', (tester) async {
      tester.view.physicalSize = const Size(640, 160);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _pumpMeter(tester, cents);
      await expectLater(find.byType(TunerMeter), matchesGoldenFile('goldens/tuner_meter_$name.png'));
    });
  }
}
