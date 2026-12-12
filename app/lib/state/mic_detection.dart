import 'package:audio_io/audio_io.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'providers.dart';
import 'services.dart';

/// Who judges chords at the mic, and how soon the network must answer.
class MicDetectionSettings {
  const MicDetectionSettings(this.detection, this.aiDeadlineMs);
  final MicDetection detection;

  /// One of [MicDetection.aiDeadlines].
  final int aiDeadlineMs;

  @override
  bool operator ==(Object other) =>
      other is MicDetectionSettings && other.detection == detection && other.aiDeadlineMs == aiDeadlineMs;

  @override
  int get hashCode => Object.hash(detection, aiDeadlineMs);
}

/// Whether this build runs the multi-pitch network at all.
final mpeAvailableProvider = Provider<bool>((ref) => MultiPitchEstimator.available);

/// Standard until the player picks AI; a stored AI reads as Standard where the network cannot run.
class MicDetectionController extends AsyncNotifier<MicDetectionSettings> {
  @override
  Future<MicDetectionSettings> build() async {
    final db = ref.watch(databaseProvider);
    final stored = MicDetection.values.asNameMap()[await db.setting('micDetection')] ?? MicDetection.standard;
    final ms = int.tryParse(await db.setting('micAiDeadlineMs') ?? '') ?? MicDetection.defaultAiDeadlineMs;
    return MicDetectionSettings(
      ref.watch(mpeAvailableProvider) ? stored : MicDetection.standard,
      MicDetection.snapAiDeadline(ms),
    );
  }

  Future<void> setDetection(MicDetection detection) async {
    final current = await future;
    state = AsyncData(MicDetectionSettings(detection, current.aiDeadlineMs));
    await ref.read(databaseProvider).putSetting('micDetection', detection.name);
  }

  Future<void> setAiDeadline(int ms) async {
    final current = await future;
    final snapped = MicDetection.snapAiDeadline(ms);
    if (snapped == current.aiDeadlineMs) return;
    state = AsyncData(MicDetectionSettings(current.detection, snapped));
    await ref.read(databaseProvider).putSetting('micAiDeadlineMs', '$snapped');
  }
}

final micDetectionProvider = AsyncNotifierProvider<MicDetectionController, MicDetectionSettings>(
  MicDetectionController.new,
);

/// Where the AI runs, stored as `auto`, `battery` or a backend name; unset is the GPU for now.
const micProcessorSetting = 'micMpeBackend';

/// Calibration's preference for a stored [micProcessorSetting].
MultiPitchPreference micProcessorPreference(String? stored) {
  final backend = MultiPitchBackend.values.asNameMap()[stored];
  return switch (stored) {
    null => const MultiPitchPreference.fixed(MultiPitchBackend.gles),
    'battery' => MultiPitchPreference.leastCpu,
    _ when backend != null => MultiPitchPreference.fixed(backend),
    _ => MultiPitchPreference.fastest,
  };
}

/// The choice the setting shows: `auto`, `battery` or the name of one of
/// [offered]; a backend that is not among them reads as `auto`.
String micProcessorShown(String? stored, Iterable<MultiPitchBackend> offered) {
  final backend = micProcessorPreference(stored).backend;
  if (backend != null) return offered.contains(backend) ? backend.name : 'auto';
  return stored == 'battery' ? 'battery' : 'auto';
}

/// The stored [micProcessorSetting]; changing it re-picks the backend from the saved measurements.
class MicProcessorController extends AsyncNotifier<String?> {
  @override
  Future<String?> build() => ref.watch(databaseProvider).setting(micProcessorSetting);

  Future<void> set(String choice) async {
    state = AsyncData(choice);
    await ref.read(databaseProvider).putSetting(micProcessorSetting, choice);
    await ref.read(mpeModelProvider.notifier).recalibrate();
  }
}

final micProcessorProvider = AsyncNotifierProvider<MicProcessorController, String?>(MicProcessorController.new);
