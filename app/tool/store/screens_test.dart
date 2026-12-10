// Renders app screens for the store listing: flutter test tool/store/screens_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:musiccella/app.dart';
import 'package:musiccella/curriculum/course.dart';
import 'package:musiccella/data/db.dart';
import 'package:musiccella/platform/device_info.dart';
import 'package:musiccella/screens/course_map_screen.dart';
import 'package:musiccella/screens/courses_screen.dart';
import 'package:musiccella/screens/freeplay_screen.dart';
import 'package:musiccella/screens/library_screen.dart';
import 'package:musiccella/screens/player_screen.dart';
import 'package:musiccella/session/play_request.dart';
import 'package:musiccella/state/providers.dart';
import 'package:musiccella/state/services.dart';
import 'package:musiccella/theme.dart';
import 'package:musiccella/views/keyboard.dart';
import 'package:practice_engine/practice_engine.dart';
import 'package:score_model/score_model.dart';

const outDir = 'tool/store/build/screens';

/// Physical size and pixel ratio of each form factor's renders.
const forms = {'phone': (Size(2340, 1080), 2.625), 'tablet': (Size(2560, 1600), 2.0), 'tv': (Size(1920, 1080), 2.0)};

class _FakeAudio extends AudioService {
  _FakeAudio(super.ref, this.clock);
  final ManualClock clock;
  @override
  Future<(MasterClock, SoundSink)> speaker() async => (clock, const NullSink());
}

Future<void> loadFont(String family, List<String> files) async {
  final loader = FontLoader(family);
  for (final f in files) {
    loader.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await loader.load();
}

/// A learner a few weeks in: the first notes and the right hand started.
Map<String, int> demoStars() {
  int steps(String id) =>
      CurriculumLoader.parseLesson(File('assets/curriculum/lessons/$id.yaml').readAsStringSync()).steps.length;
  return {
    for (final (id, stars) in [('geo-middle-c', 3), ('geo-d', 3), ('geo-e', 2), ('rh-f', 3), ('rh-g', 2)])
      for (var i = 0; i < steps(id); i++) '$id#$i': stars,
    'geo-all-the-cs#0': 3,
  };
}

final _shot = GlobalKey();

ThemeData withFallback(ThemeData t) =>
    t.copyWith(textTheme: t.textTheme.apply(fontFamilyFallback: const ['DejaVu Sans']));

Future<void> shoot(WidgetTester t, String name) async {
  await t.pump(const Duration(milliseconds: 100));
  final boundary = _shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await t.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: t.view.devicePixelRatio);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$outDir/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
  });
}

/// Lets real async work (database, assets) finish between frames.
Future<void> settle(WidgetTester t, [int frames = 20]) async {
  for (var i = 0; i < frames; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 16));
  }
}

void main() {
  final flutterRoot = File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.parent.path;
  final fonts = '$flutterRoot/bin/cache/artifacts/material_fonts';

  setUpAll(() async {
    await loadFont('Roboto', [
      for (final w in ['Regular', 'Medium', 'Bold', 'Italic']) '$fonts/Roboto-$w.ttf',
    ]);
    await loadFont('MaterialIcons', ['$fonts/MaterialIcons-Regular.otf']);
    // Tests have no system fallback; phones find ♩ in their own fonts.
    await loadFont('DejaVu Sans', ['/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf']);
    await loadFont('packages/notation_render/Bravura', ['../packages/notation_render/fonts/Bravura.otf']);
  });
  // Cached asset futures belong to the previous test's fake zone and never complete in the next one.
  setUp(rootBundle.clear);

  for (final MapEntry(key: form, value: (size, ratio)) in forms.entries) {
    testWidgets('store screens $form', (t) async {
      debugDisableShadows = false;
      t.view.physicalSize = size;
      t.view.devicePixelRatio = ratio;
      addTearDown(t.view.reset);
      final device = form == 'tv' ? DeviceInfo.simulated('tv') : DeviceInfo.simulated('tablet');
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final storage = Directory.systemTemp.createTempSync('musiccella_store');
      addTearDown(() => storage.deleteSync(recursive: true));
      final clock = ManualClock(const Timestamp(1000000));
      final stars = demoStars();
      final container = ProviderContainer(
        overrides: [
          deviceInfoProvider.overrideWithValue(device),
          databaseProvider.overrideWithValue(db),
          storageDirProvider.overrideWithValue(storage),
          monotonicClockProvider.overrideWithValue(clock),
          audioServiceProvider.overrideWith((ref) => _FakeAudio(ref, clock)),
          lessonStarsProvider.overrideWith((ref) => Stream.value(stars)),
        ],
      );
      addTearDown(container.dispose);
      await t.runAsync(() async {
        await container.read(libraryRepoProvider).seedBuiltIns();
        await container
            .read(presetRepoProvider)
            .saveLastUsed(
              'lib:twinkle-twinkle',
              SessionConfig.defaults.copyWith(
                autoplay: AutoplayMode.playedRoles,
                sound: SoundOutput.none,
                midiIn: false,
                touch: TouchMode.off,
                sounding: const {},
              ),
            );
        await container
            .read(presetRepoProvider)
            .saveLastUsed(
              'lib:ode-to-joy',
              SessionConfig.defaults.copyWith(
                autoplay: AutoplayMode.playedRoles,
                sound: SoundOutput.none,
                midiIn: false,
                touch: TouchMode.off,
                noteNames: NoteNames.letters,
                sounding: const {},
              ),
            );
      });

      Future<void> show(Widget home) async {
        await t.pumpWidget(
          RepaintBoundary(
            key: _shot,
            child: UncontrolledProviderScope(
              container: container,
              child: home is PianoApp
                  ? home
                  : MaterialApp(
                      debugShowCheckedModeBanner: false,
                      theme: withFallback(buildTheme(Brightness.light, tv: device.tv)),
                      darkTheme: withFallback(buildTheme(Brightness.dark, tv: device.tv)),
                      themeMode: device.tv ? ThemeMode.dark : ThemeMode.light,
                      home: home,
                    ),
            ),
          ),
        );
        await settle(t);
      }

      await show(const PianoApp());
      await shoot(t, '$form-home');

      await show(const CoursesScreen());
      await shoot(t, '$form-courses');

      await show(const CourseMapScreen());
      await shoot(t, '$form-course');

      await show(
        const PlayerScreen(
          request: PieceRequest(pieceId: 'lib:ode-to-joy', title: 'Ode to Joy'),
        ),
      );
      for (var i = 0; i < 300; i++) {
        clock.advance(const Duration(milliseconds: 20));
        await t.pump(const Duration(milliseconds: 20));
      }
      await shoot(t, '$form-player');

      await show(PlayerScreen(key: UniqueKey(), request: const PieceRequest(pieceId: 'lib:twinkle-twinkle', title: 'Twinkle, Twinkle')));
      for (var i = 0; i < 230; i++) {
        clock.advance(const Duration(milliseconds: 20));
        await t.pump(const Duration(milliseconds: 20));
      }
      await shoot(t, '$form-lyrics');

      if (form != 'tv') {
        await show(const FreeplayScreen());
        final keys = t.widget<KeyboardView>(find.byType(KeyboardView)).layout;
        final rect = t.getRect(find.byType(KeyboardView));
        for (final p in [60, 64, 67]) {
          await t.startGesture(Offset(rect.left + keys.key(p).centre * rect.width, rect.bottom - 24));
        }
        await t.pump();
        await shoot(t, '$form-freeplay');

        await show(const LibraryScreen());
        await shoot(t, '$form-library');

        await show(const PieceListScreen(category: LibraryCategory.romantic));
        await shoot(t, '$form-library-list');
        await t.enterText(find.byKey(const Key('librarySearch')), 'chopin prelude');
        await settle(t);
        await shoot(t, '$form-library-search');
        await t.tap(find.byTooltip('About this score').first);
        await settle(t);
        await shoot(t, '$form-score-info');
      }
      // Leave the player and its timers behind before the next form factor.
      await t.pumpWidget(const SizedBox());
      debugDisableShadows = true;
    });
  }
}
