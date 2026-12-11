import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:instrument_kit/instrument_kit.dart';

import 'providers.dart';
import 'services.dart';

/// Where each note of the active instrument should sound, learned from the
/// notes the tuner has heard on it.
class InstrumentTuning {
  InstrumentTuning(this.profile, this.model)
    : curve = profile.stiffStrings ? TuningCurve.solve(model.b, range: profile.range) : null;

  final InstrumentProfile profile;
  final InharmonicityModel model;

  /// Stretched targets; null for instruments in plain equal temperament.
  final TuningCurve? curve;

  double targetHz(int pitch) => curve?.fundamentalHz(pitch) ?? 440 * math.pow(2, (pitch - 69) / 12).toDouble();

  double expectedB(int pitch) => profile.stiffStrings ? model.b(pitch) : 0;

  int get notesLearned => model.measured.length;
}

class InstrumentTuningNotifier extends AsyncNotifier<InstrumentTuning> {
  static String _key(String profileId) => 'inharmonicity:$profileId';

  @override
  Future<InstrumentTuning> build() async {
    final profile = await ref.watch(activeInstrumentProvider.future);
    final saved = await ref.read(databaseProvider).setting(_key(profile.id));
    var model = const InharmonicityModel();
    if (saved != null) {
      try {
        model = model.withMeasuredJson((jsonDecode(saved) as Map).cast<String, Object?>());
      } catch (_) {
        // A corrupt or old-format value would otherwise wedge the tuner; start fresh.
      }
    }
    return InstrumentTuning(profile, model);
  }

  /// One strike's stiffness, measured by the tuner.
  Future<void> record(int pitch, double b, double sigmaB) async {
    await future;
    // Read state after the await so overlapping calls build on each other.
    final t = state.requireValue;
    if (!t.profile.stiffStrings) return;
    final model = t.model.withMeasurement(pitch, BMeasurement.fromFit(b, sigmaB, DateTime.now()));
    state = AsyncData(InstrumentTuning(t.profile, model));
    await ref.read(databaseProvider).putSetting(_key(t.profile.id), jsonEncode(model.measuredToJson()));
  }

  /// For a different instrument of the same kind.
  Future<void> forget() async {
    final t = await future;
    state = AsyncData(InstrumentTuning(t.profile, t.model.withoutMeasurements()));
    await ref.read(databaseProvider).putSetting(_key(t.profile.id), '{}');
  }
}

final instrumentTuningProvider = AsyncNotifierProvider<InstrumentTuningNotifier, InstrumentTuning>(
  InstrumentTuningNotifier.new,
);
