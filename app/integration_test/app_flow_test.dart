import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:instrument_kit/instrument_kit.dart';
import 'package:integration_test/integration_test.dart';
import 'package:musiccella/app.dart';
import 'package:musiccella/data/db.dart';
import 'package:musiccella/platform/device_info.dart';
import 'package:musiccella/screens/tuner_screen.dart';
import 'package:musiccella/state/providers.dart';
import 'package:musiccella/theme.dart';
import 'package:musiccella/views/keyboard.dart';
import 'package:musiccella/views/player_views.dart';
import 'package:score_model/score_model.dart';

/// Drives the real desktop app (native audio included) the way a phone,
/// tablet or TV user would, and saves a PNG of each screen to build/screens.
/// Run with tool/screens.sh.
const formFactor = String.fromEnvironment('FORM_FACTOR', defaultValue: 'tablet');

final _shot = GlobalKey();

Future<void> _screenshot(WidgetTester tester, String name) async {
  await tester.pump(const Duration(milliseconds: 100));
  final boundary = _shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = await boundary.toImage();
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  final file = File('build/screens/${formFactor}_$name.png')..createSync(recursive: true);
  await file.writeAsBytes(png!.buffer.asUint8List());
}

/// Pumps frames until [finder] matches; spinners never settle, so no pumpAndSettle.
Future<void> _waitFor(WidgetTester tester, Finder finder, {Duration timeout = const Duration(seconds: 20)}) async {
  final end = DateTime.now().add(timeout);
  while (finder.evaluate().isEmpty) {
    if (DateTime.now().isAfter(end)) throw TestFailure('Timed out waiting for $finder');
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _settle(WidgetTester tester, [Duration d = const Duration(milliseconds: 800)]) async {
  final end = DateTime.now().add(d);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// A remote button press. The desktop has no D-pad centre key, so TV runs use
/// Enter, which the app maps to the same action.
Future<void> _press(WidgetTester tester, LogicalKeyboardKey key, {String? platform}) async {
  // Flutter drops focus while its OS window is inactive, as a background test
  // window is; a TV app's window always has focus, so say so first.
  tester.binding.platformDispatcher.onViewFocusChange?.call(
    ui.ViewFocusEvent(
      viewId: tester.view.viewId,
      state: ui.ViewFocusState.focused,
      direction: ui.ViewFocusDirection.forward,
    ),
  );
  await tester.pump();
  await tester.sendKeyEvent(key, platform: platform);
  await _settle(tester, const Duration(milliseconds: 400));
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('$formFactor: home, lesson and player', (tester) async {
    final device = DeviceInfo.simulated(formFactor);
    if (device.tv) FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
    final storage = Directory.systemTemp.createTempSync('piano_it');
    addTearDown(() => storage.deleteSync(recursive: true));
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    await tester.pumpWidget(
      RepaintBoundary(
        key: _shot,
        child: ProviderScope(
          overrides: [
            deviceInfoProvider.overrideWithValue(device),
            databaseProvider.overrideWithValue(db),
            storageDirProvider.overrideWithValue(storage),
          ],
          child: const PianoApp(),
        ),
      ),
    );
    await _waitFor(tester, find.text('What do you play?'));
    await _settle(tester);
    await _screenshot(tester, 'instrument');
    await tester.tap(find.byKey(const ValueKey('choose-piano')));
    await _waitFor(tester, find.text('Start learning'));
    await _settle(tester);
    expect(find.text('Continue'), findsNothing, reason: 'nothing to continue on a fresh install');
    await _screenshot(tester, 'home');

    if (device.tv) {
      // Right from the tall hero lands on the middle tile.
      await _press(tester, LogicalKeyboardKey.arrowRight);
      await _press(tester, LogicalKeyboardKey.arrowUp);
      await _press(tester, LogicalKeyboardKey.enter);
    } else {
      await tester.tap(find.text('Courses'));
    }
    await _waitFor(tester, find.byKey(const ValueKey('course-basics')));
    await _settle(tester);
    await _screenshot(tester, 'courses');
    if (device.tv) {
      await _press(tester, LogicalKeyboardKey.enter);
    } else {
      await tester.tap(find.byKey(const ValueKey('course-basics')));
    }
    await _waitFor(tester, find.byKey(const ValueKey('course-node-geo-middle-c')));
    await _settle(tester);
    await _screenshot(tester, 'course');
    if (device.tv) {
      await _press(tester, LogicalKeyboardKey.arrowDown);
      await _screenshot(tester, 'course_focus');
    }
    await tester.binding.handlePopRoute();
    await _settle(tester);
    await tester.binding.handlePopRoute();
    await _settle(tester);

    if (device.tv) {
      // Where focus lands after the pop varies, so start the remote from the tile itself.
      Focus.of(tester.element(find.text('Tune instrument'))).requestFocus();
      await _press(tester, LogicalKeyboardKey.enter);
    } else {
      await tester.tap(find.text('Tune instrument'));
    }
    await _waitFor(tester, find.byType(TunerScreen));
    await _settle(tester, const Duration(seconds: 2));
    await _screenshot(tester, 'tuner');
    await tester.binding.handlePopRoute();
    await _settle(tester);

    if (!device.tv) {
      await tester.tap(find.text('Free play'));
      await _waitFor(tester, find.byType(KeyboardView));
      await _settle(tester);
      final rect = tester.getRect(find.byType(KeyboardView));
      final g = await tester.startGesture(Offset(rect.left + rect.width / 2, rect.bottom - 20));
      await _settle(tester, const Duration(milliseconds: 300));
      await _screenshot(tester, 'freeplay');
      await g.up();
      await tester.binding.handlePopRoute();
      await _settle(tester);

      await tester.tap(find.byKey(const Key('about')));
      await _waitFor(tester, find.text('Send feedback'));
      await _settle(tester);
      await _screenshot(tester, 'about');
      await tester.binding.handlePopRoute();
      await _settle(tester);
    }
    if (device.tv) Focus.of(tester.element(find.text('Start learning'))).requestFocus();

    if (device.tv) {
      await _press(tester, LogicalKeyboardKey.enter);
      await _waitFor(tester, find.text('Black keys are your map'));
      await _settle(tester);
      await _screenshot(tester, 'lesson');
      await _press(tester, LogicalKeyboardKey.enter);
      await _waitFor(tester, find.text('Listen'));
      await _settle(tester, const Duration(seconds: 2));
      await _screenshot(tester, 'intro');
      await _press(tester, LogicalKeyboardKey.enter);
      await _settle(tester, const Duration(seconds: 2));
      expect(find.text('Listen'), findsNothing, reason: 'select on the card starts the intro');
      await _screenshot(tester, 'player');

      // Linux has no media key codes; a TV is Android, so send them as Android does.
      await _press(tester, LogicalKeyboardKey.mediaRewind, platform: 'android');
      await _press(tester, LogicalKeyboardKey.mediaRewind, platform: 'android');
      expect(find.textContaining('(90%)'), findsOneWidget, reason: 'rewind on the remote slows down 5% a press');
      await _screenshot(tester, 'tempo');
      return;
    }

    await tester.tap(find.text('Start learning'));
    await _waitFor(tester, find.text('Play middle C'));
    await _settle(tester);
    await _screenshot(tester, 'lesson');

    await tester.tap(find.text('Play middle C'));
    await _waitFor(tester, find.text('Start'));
    await _settle(tester);
    expect(find.textContaining('right thumb on middle C'), findsOneWidget, reason: 'the instruction comes first');
    await _screenshot(tester, 'brief');
    await tester.tap(find.text('Start'));
    await _waitFor(tester, find.byType(KeyboardView));
    await _settle(tester, const Duration(seconds: 2));
    await _screenshot(tester, 'player');

    // Same window the player picks for a C4-only step: two octaves around it.
    final keys = KeyboardLayout(const PitchRange(48, 72));
    final rect = tester.getRect(find.byType(KeyboardView));
    final c4 = Offset(rect.left + keys.key(60).centre * rect.width, rect.bottom - 20);
    for (var i = 0; i < 4; i++) {
      await tester.tapAt(c4);
      // Wait mode counts a tap far ahead of the music as a miss, so keep to the beat.
      await _settle(tester, const Duration(milliseconds: 850));
    }
    await _settle(tester);
    final judged = tester.widget<PlayerViewStack>(find.byType(PlayerViewStack)).noteColours.value;
    final hits = judged.values.where((c) => c == FeedbackColours.good || c == FeedbackColours.early);
    expect(hits.length, greaterThanOrEqualTo(4), reason: 'four taps on C4 are four hit notes');
    await _screenshot(tester, 'played');

    if (find.byTooltip('Faster').evaluate().isEmpty) {
      await tester.tap(find.byTooltip('Tempo'));
      await _settle(tester, const Duration(milliseconds: 400));
    }
    await tester.tap(find.byTooltip('Slower'));
    await tester.pump();
    await tester.tap(find.byTooltip('Slower'));
    await _settle(tester);
    expect(find.textContaining('(90%)'), findsWidgets);
    expect(find.byTooltip('Back to 100%'), findsWidgets);
    await _screenshot(tester, 'tempo');
  });
}
