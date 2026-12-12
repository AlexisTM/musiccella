import 'dart:io';
import 'dart:typed_data';

import 'package:audio_io/audio_io.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonivella/data/db.dart';
import 'package:sonivella/platform/device_info.dart';
import 'package:sonivella/screens/instrument_setup_screen.dart';
import 'package:sonivella/state/mic_detection.dart';
import 'package:sonivella/state/mic_response.dart';
import 'package:sonivella/state/providers.dart';
import 'package:sonivella/state/services.dart';

ProviderContainer _container(AppDatabase db, {bool available = true}) {
  final c = ProviderContainer(
    overrides: [databaseProvider.overrideWithValue(db), mpeAvailableProvider.overrideWithValue(available)],
  );
  addTearDown(c.dispose);
  return c;
}

AppDatabase _db() {
  final db = AppDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  return db;
}

Future<void> _pumpTile(
  WidgetTester tester,
  AppDatabase db, {
  required bool available,
  Future<Map<String, Uint8List>> Function()? files,
  bool snapdragon = false,
  bool npuBuilt = true,
  Future<void> Function()? npu,
}) => tester.pumpWidget(
  ProviderScope(
    overrides: [
      databaseProvider.overrideWithValue(db),
      mpeAvailableProvider.overrideWithValue(available),
      if (files != null) mpeFilesProvider.overrideWithValue(files),
      if (snapdragon)
        deviceInfoProvider.overrideWithValue(
          const DeviceInfo(
            tv: false,
            touch: true,
            microphone: true,
            logicalPixelsPerInch: 160,
            headphones: false,
            bluetoothAudio: false,
            qualcommNpu: true,
          ),
        ),
      if (npu != null) mpeNpuLoaderProvider.overrideWithValue(npu),
      mpeNpuBuiltProvider.overrideWithValue(npuBuilt),
    ],
    child: const MaterialApp(home: Scaffold(body: MicResponseTile())),
  ),
);

void main() {
  test('the mic answers fast until the player picks otherwise, and the choice is kept', () async {
    final db = _db();
    final c = _container(db);
    expect(await c.read(micResponseProvider.future), MicResponse.fast);
    await c.read(micResponseProvider.notifier).set(MicResponse.slow);
    expect(await c.read(micResponseProvider.future), MicResponse.slow);
    expect(await _container(db).read(micResponseProvider.future), MicResponse.slow);
  });

  test('AI is kept across restarts and always answers at 100 ms, whatever an older version stored', () async {
    final db = _db();
    final c = _container(db);
    expect(
      await c.read(micDetectionProvider.future),
      const MicDetectionSettings(MicDetection.standard, MicDetection.defaultAiDeadlineMs),
    );
    await c.read(micDetectionProvider.notifier).setDetection(MicDetection.ai);
    await db.putSetting('micAiDeadlineMs', '40');
    final kept = await _container(db).read(micDetectionProvider.future);
    expect(kept.detection, MicDetection.ai);
    expect(kept.aiDeadlineMs, 100);
  });

  test('the input gain is automatic until set, and a set gain is kept', () async {
    final db = _db();
    expect(await _container(db).read(micInputGainProvider.future), isNull);
    await _container(db).read(micInputGainProvider.notifier).set(12);
    expect(await _container(db).read(micInputGainProvider.future), 12);
    await _container(db).read(micInputGainProvider.notifier).set(null);
    expect(await _container(db).read(micInputGainProvider.future), isNull);
  });

  test('a stored AI reads as Standard where the network cannot run', () async {
    final db = _db();
    await _container(db).read(micDetectionProvider.notifier).setDetection(MicDetection.ai);
    expect((await _container(db, available: false).read(micDetectionProvider.future)).detection, MicDetection.standard);
  });

  testWidgets('AI is hidden where the network cannot run, and the response choice shows', (tester) async {
    final db = _db();
    await _container(db).read(micDetectionProvider.notifier).setDetection(MicDetection.ai);
    await _pumpTile(tester, db, available: false);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('micMode')), findsOneWidget);
    expect(find.text('AI'), findsNothing);
    expect(find.byKey(const Key('micAiDeadline')), findsNothing);
  });

  testWidgets('one picker sets the response or the AI, and the choice is saved', (tester) async {
    final db = _db();
    await _pumpTile(tester, db, available: true, files: () async => throw StateError('offline'));
    await tester.pumpAndSettle();
    expect(find.text('Medium'), findsNothing);
    await tester.tap(find.text('Chords'));
    await tester.pumpAndSettle();
    expect(await tester.runAsync(() => db.setting('micResponse')), 'slow');
    expect(find.textContaining('about 135 ms, up to 200 ms'), findsOneWidget);
    await tester.tap(find.text('AI'));
    await tester.pumpAndSettle();
    expect(await tester.runAsync(() => db.setting('micDetection')), 'ai');
    expect(await tester.runAsync(() => db.setting('micResponse')), 'fast', reason: 'the AI runs over the fast comb');
    await tester.tap(find.text('Fast'));
    await tester.pumpAndSettle();
    expect(await tester.runAsync(() => db.setting('micDetection')), 'standard');
    expect(await tester.runAsync(() => db.setting('micResponse')), 'fast');
    expect(find.byKey(const Key('micAiDeadline')), findsNothing);
  });

  testWidgets('a stored medium response shows as Chords', (tester) async {
    final db = _db();
    await db.putSetting('micResponse', 'medium');
    await _pumpTile(tester, db, available: false);
    await tester.pumpAndSettle();
    final picker = tester.widget<SegmentedButton<String>>(find.byKey(const Key('micMode')));
    expect(picker.selected, {'chords'});
  });

  testWidgets('picking AI downloads the model and offers a retry on failure, with no time to tune', (tester) async {
    final db = _db();
    var fail = true;
    final model = {
      for (final f in Directory('../packages/audio_io/assets/mpe').listSync().whereType<File>())
        f.uri.pathSegments.last: f.readAsBytesSync(),
    };
    await _pumpTile(
      tester,
      db,
      available: true,
      files: () async {
        if (fail) throw StateError('offline');
        return model;
      },
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('micMode')), findsOneWidget);
    await tester.tap(find.text('AI'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('micAiRetry')), findsOneWidget);

    expect(find.byKey(const Key('micAiDeadline')), findsNothing);

    fail = false;
    await tester.tap(find.byKey(const Key('micAiRetry')));
    await tester.pumpAndSettle();
    expect(find.textContaining('judges each chord after hearing 100 ms of it'), findsOneWidget);
  });

  Map<String, Uint8List> modelFiles() => {
    for (final f in Directory('../packages/audio_io/assets/mpe').listSync().whereType<File>())
      f.uri.pathSegments.last: f.readAsBytesSync(),
  };

  Future<void> pickAi(WidgetTester tester) async {
    await tester.pumpAndSettle();
    await tester.tap(find.text('AI'));
    await tester.pumpAndSettle();
  }

  testWidgets('the neural processor is offered on a Snapdragon only, once the AI model is in', (tester) async {
    final files = modelFiles();
    await _pumpTile(tester, _db(), available: true, files: () async => files);
    await pickAi(tester);
    expect(find.byKey(const Key('micNpu')), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await _pumpTile(tester, _db(), available: true, files: () async => files, snapdragon: true);
    await pickAi(tester);
    expect(find.byKey(const Key('micNpu')), findsOneWidget);
    expect(tester.widget<SwitchListTile>(find.byKey(const Key('micNpu'))).value, isFalse);
  });

  testWidgets('a build without the NPU never offers it, even on a Snapdragon', (tester) async {
    final files = modelFiles();
    await _pumpTile(tester, _db(), available: true, files: () async => files, snapdragon: true, npuBuilt: false);
    await pickAi(tester);
    expect(find.text('AI'), findsOneWidget);
    expect(find.byKey(const Key('micNpu')), findsNothing);
  });

  testWidgets('switching the neural processor on proposes the install; cancel or a failure leaves it off and unsaved', (
    tester,
  ) async {
    final db = _db();
    final files = modelFiles();
    var calls = 0;
    var fail = true;
    await _pumpTile(
      tester,
      db,
      available: true,
      files: () async => files,
      snapdragon: true,
      npu: () async {
        calls++;
        if (fail) throw StateError('offline');
      },
    );
    await pickAi(tester);
    expect(calls, 0);

    await tester.tap(find.byKey(const Key('micNpu')));
    await tester.pumpAndSettle();
    expect(find.text('Install neural processor support?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(calls, 0);

    await tester.tap(find.byKey(const Key('micNpu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('micNpuInstall')));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(find.text('Download failed'), findsOneWidget);
    expect(tester.widget<SwitchListTile>(find.byKey(const Key('micNpu'))).value, isFalse);
    expect(await tester.runAsync(() => db.setting(mpeNpuSetting)), isNot('on'));

    fail = false;
    await tester.tap(find.byKey(const Key('micNpu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('micNpuInstall')));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(await tester.runAsync(() => db.setting(mpeNpuSetting)), 'on');
    // No QNN libraries on the test host: the network stays on the processor.
    expect(find.text('This phone cannot run it; the processor answers'), findsOneWidget);
  });

  group('processor', () {
    const cpu = MultiPitchBackend.cpu, gles = MultiPitchBackend.gles;

    test('unset runs on the GPU where it passes, else Automatic; an explicit choice wins', () {
      expect(micProcessorPreference(null), const MultiPitchPreference.fixed(gles));
      expect(micProcessorShown(null, [cpu, gles]), 'gles');
      expect(micProcessorShown(null, [cpu]), 'auto');
      expect(micProcessorPreference('auto'), MultiPitchPreference.fastest);
      expect(micProcessorPreference('battery'), MultiPitchPreference.leastCpu);
      expect(micProcessorShown('battery', [cpu, gles]), 'battery');
      expect(micProcessorShown('cpu', [cpu, gles]), 'cpu');
    });

    test('a stored fixed backend that is not offered here reads as Automatic', () {
      expect(micProcessorShown('liteRtGpu', [cpu, gles]), 'auto');
      expect(micProcessorShown('cpuFp16', [cpu, gles]), 'auto');
      expect(micProcessorShown('cpuFp16', [cpu, MultiPitchBackend.cpuFp16]), 'cpuFp16');
      expect(micProcessorPreference('cpuFp16'), const MultiPitchPreference.fixed(MultiPitchBackend.cpuFp16));
      expect(micProcessorShown('nonsense', [cpu]), 'auto');
      // Calibration does the same with the fixed preference it is given.
      const results = {
        cpu: MultiPitchTiming(parity: 0, medianUs: 3000, p95Us: 3500, cpuUs: 3000),
        gles: MultiPitchTiming(parity: 1e-5, medianUs: 2000, p95Us: 2500, cpuUs: 800),
      };
      expect(MultiPitchModel.choose(results, [cpu, gles], micProcessorPreference('liteRtGpu')), gles);
      expect(MultiPitchModel.choose(results, [cpu], micProcessorPreference(null)), cpu);
    });

    testWidgets(
      'offers backends that run here and pass the sanity gate, approximate ones labelled, and keeps the choice',
      (tester) async {
        final db = _db();
        await _container(db).read(micDetectionProvider.notifier).setDetection(MicDetection.ai);
        final model = MultiPitchModel.fromFiles(modelFiles());
        final elsewhere = MultiPitchBackend.values.firstWhere((b) => !model.backends.contains(b));
        const fp16 = MultiPitchBackend.cpuFp16;
        final calibration = MultiPitchCalibration('k', cpu, {
          for (final b in model.backends) b: const MultiPitchTiming(parity: 0, medianUs: 1, p95Us: 1, cpuUs: 1),
          fp16: const MultiPitchTiming(parity: 1.4e-2, medianUs: 1, p95Us: 1, cpuUs: 1),
          if (model.backends.contains(gles)) gles: const MultiPitchTiming(parity: 48, medianUs: 1, p95Us: 1, cpuUs: 1),
          elsewhere: const MultiPitchTiming(parity: 0, medianUs: 1, p95Us: 1, cpuUs: 1),
        });
        final fake = _ReadyMpe(MpeModelState(MpeModelStatus.ready, model, calibration));
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(db),
              mpeAvailableProvider.overrideWithValue(true),
              mpeModelProvider.overrideWith(() => fake),
            ],
            child: const MaterialApp(home: Scaffold(body: MicResponseTile())),
          ),
        );
        await tester.pumpAndSettle();
        final dropdown = tester.widget<DropdownButton<String>>(find.byKey(const Key('micProcessor')));
        final want = [
          for (final b in model.backends)
            if (b != MultiPitchBackend.liteRtQnn && b != gles) b.name,
        ];
        expect(dropdown.items!.map((i) => i.value), ['auto', 'battery', ...want]);
        // Unset means the GPU, which is broken here, so it reads as Automatic.
        expect(dropdown.value, 'auto');
        if (model.backends.contains(fp16)) expect(find.text('Processor (fp16, approximate)'), findsWidgets);

        await tester.tap(find.byKey(const Key('micProcessor')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Battery saver').last);
        await tester.pumpAndSettle();
        expect(tester.widget<DropdownButton<String>>(find.byKey(const Key('micProcessor'))).value, 'battery');
        expect(fake.repicks, 1);
        expect(await tester.runAsync(() => db.setting(micProcessorSetting)), 'battery');
        expect(await tester.runAsync(() => _container(db).read(micProcessorProvider.future)), 'battery');
      },
    );
  });
}

class _ReadyMpe extends MpeModelController {
  _ReadyMpe(this.ready);
  final MpeModelState ready;
  int repicks = 0;

  @override
  MpeModelState build() => ready;

  @override
  Future<void> recalibrate() async => repicks++;
}
