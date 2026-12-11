import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:musiccella/data/db.dart';
import 'package:musiccella/screens/home_screen.dart';
import 'package:musiccella/state/providers.dart';
import 'package:musiccella/state/services.dart';
import 'package:musiccella/theme.dart';

import 'support/text_fit.dart';

void main() {
  setUp(rootBundle.clear);

  for (final (started, button) in const [(true, 'Continue'), (false, 'Start learning')]) {
    for (final size in const [Size(730, 352), Size(640, 320), Size(892, 412), Size(1280, 800), Size(960, 540)]) {
      testWidgets(
        '${started ? 'started' : 'welcome'} home cuts no text at ${size.width.round()}x${size.height.round()}',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final db = AppDatabase(NativeDatabase.memory());
          addTearDown(db.close);
          final storage = Directory.systemTemp.createTempSync('home_fit');
          addTearDown(() => storage.deleteSync(recursive: true));
          final container = ProviderContainer(
            overrides: [
              databaseProvider.overrideWithValue(db),
              storageDirProvider.overrideWithValue(storage),
              audioWarmupProvider.overrideWith((ref) async {}),
              lessonStarsProvider.overrideWith((ref) => Stream.value(started ? const {'geo-middle-c#0': 3} : const {})),
            ],
          );
          addTearDown(container.dispose);
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(theme: buildTheme(Brightness.dark), home: const HomeScreen()),
            ),
          );
          for (var i = 0; i < 500 && !container.read(homeLessonProvider).hasValue; i++) {
            await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
            await tester.pump(const Duration(milliseconds: 16));
          }
          await tester.pump();
          expect(find.text(button), findsOneWidget);
          expect(cutTexts(tester, find.byType(HomeScreen)), isEmpty);
        },
      );
    }
  }
}
