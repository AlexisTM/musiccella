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
import 'package:piano/app.dart';
import 'package:piano/data/db.dart';
import 'package:piano/platform/device_info.dart';
import 'package:piano/state/providers.dart';
import 'package:piano/views/keyboard.dart';
import 'package:piano/views/player_views.dart';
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
Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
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
  await tester.sendKeyEvent(key);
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
    await _waitFor(tester, find.text('Continue'));
    await _settle(tester);
    await _screenshot(tester, 'home');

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
      return;
    }

    await tester.tap(find.text('Continue'));
    await _waitFor(tester, find.text('Play middle C'));
    await _settle(tester);
    await _screenshot(tester, 'lesson');

    await tester.tap(find.text('Play middle C'));
    await _waitFor(tester, find.byType(KeyboardView));
    await _settle(tester, const Duration(seconds: 2));
    await _screenshot(tester, 'player');

    // Same window the player picks for a C4-only step: two octaves around it.
    final keys = KeyboardLayout(const PitchRange(48, 72));
    final rect = tester.getRect(find.byType(KeyboardView));
    final c4 = Offset(rect.left + keys.key(60).centre * rect.width, rect.bottom - 20);
    for (var i = 0; i < 4; i++) {
      await tester.tapAt(c4);
      await _settle(tester, const Duration(milliseconds: 350));
    }
    await _settle(tester);
    final judged = tester.widget<PlayerViewStack>(find.byType(PlayerViewStack)).noteColours.value;
    expect(judged.length, greaterThanOrEqualTo(4), reason: 'four taps on C4 are four judged notes');
    await _screenshot(tester, 'played');
  });
}
