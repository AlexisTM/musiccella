import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:musiccella/curriculum/course.dart';
import 'package:musiccella/screens/course_map_screen.dart';
import 'package:musiccella/screens/lesson_screen.dart';
import 'package:musiccella/state/guitar.dart';
import 'package:musiccella/state/providers.dart';
import 'package:musiccella/theme.dart';

Map<String, int> _stars() {
  int steps(String id) =>
      CurriculumLoader.parseLesson(File('assets/curriculum/lessons/$id.yaml').readAsStringSync()).steps.length;
  return {
    for (final (id, stars) in [('geo-middle-c', 3), ('geo-d', 2), ('rh-f', 1)])
      for (var i = 0; i < steps(id); i++) '$id#$i': stars,
    'rh-g#0': 3,
    'rh-g#1': 2,
  };
}

Future<void> _pump(WidgetTester tester, Size size, {bool tv = false, List<Override> overrides = const []}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final stars = _stars();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        lessonStarsProvider.overrideWith((ref) => Stream.value(stars)),
        instrumentIdProvider.overrideWith(_Piano.new),
        ...overrides,
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Brightness.light, tv: tv),
        darkTheme: buildTheme(Brightness.dark, tv: tv),
        themeMode: tv ? ThemeMode.dark : ThemeMode.light,
        home: const CourseMapScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

String? _lessonOnTop(WidgetTester tester) =>
    tester.widgetList<LessonScreen>(find.byType(LessonScreen)).lastOrNull?.lessonId;

void main() {
  // Cached asset futures belong to the previous test's fake zone and never complete in the next one.
  setUp(rootBundle.clear);

  testWidgets('renders every lane and the check-ups, and a tap opens the lesson', (tester) async {
    await _pump(tester, const Size(915, 412));
    for (final lane in ['notes', 'rh', 'lh', 'both', 'rhythm', 'chords']) {
      expect(find.byKey(ValueKey('course-lane-$lane')), findsOneWidget, reason: lane);
    }
    expect(find.byKey(const ValueKey('course-node-checkup-c-position')), findsOneWidget);
    expect(find.text('START'), findsOneWidget, reason: 'the next lesson has a start bubble');

    await tester.tap(find.byKey(const ValueKey('course-node-geo-middle-c')));
    await tester.pumpAndSettle();
    expect(_lessonOnTop(tester), 'geo-middle-c');
  });

  testWidgets('a locked lesson explains itself and offers the check-up', (tester) async {
    await _pump(tester, const Size(915, 412));
    await tester.tap(find.byKey(const ValueKey('course-node-alt-taking-turns')));
    await tester.pumpAndSettle();
    expect(find.textContaining('starts after "C position check-up"'), findsOneWidget);
    await tester.tap(find.text('Take the check-up'));
    await tester.pumpAndSettle();
    expect(_lessonOnTop(tester), 'checkup-c-position');
  });

  testWidgets('a late lane start is labelled with the check-up that gates it', (tester) async {
    await _pump(tester, const Size(1280, 800));
    expect(find.text('Opens after C position check-up'), findsWidgets);
  });

  testWidgets('a course without lessons says so', (tester) async {
    await _pump(
      tester,
      const Size(915, 412),
      overrides: [courseByIdProvider.overrideWith((ref, id) async => Course('empty', 'Empty', const [], const []))],
    );
    expect(find.text('This course has no lessons yet.'), findsOneWidget);
  });

  testWidgets('a short viewport scrolls the lanes instead of overlapping them', (tester) async {
    await _pump(tester, const Size(915, 260));
    final a = tester.getRect(find.byKey(const ValueKey('course-lane-notes')));
    final b = tester.getRect(find.byKey(const ValueKey('course-lane-rh')));
    expect(b.top, greaterThanOrEqualTo(a.bottom));
    expect(a.height, greaterThanOrEqualTo(48));
  });

  testWidgets('the remote moves along a lane, across lanes and opens the focused lesson', (tester) async {
    await _pump(tester, const Size(960, 540), tv: true);
    String? focused() => FocusManager.instance.primaryFocus?.debugLabel;
    expect(focused(), 'lh-c-d', reason: 'focus starts on the next lesson');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    expect(focused(), 'lh-e-f');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    expect(focused(), 'rh-g');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(_lessonOnTop(tester), 'rh-g');
  });

  for (final (name, size, tv) in [
    ('phone', const Size(915, 412), false),
    ('tablet', const Size(1280, 800), false),
    ('tv', const Size(960, 540), true),
  ]) {
    testWidgets('course map golden $name', (tester) async {
      await _pump(tester, size, tv: tv);
      await expectLater(find.byType(CourseMapScreen), matchesGoldenFile('goldens/course_map_$name.png'));
    });
  }
}

class _Piano extends InstrumentIdController {
  @override
  Future<String?> build() async => 'piano';
}
