import 'package:score_model/score_model.dart';

class PracticeSelection {
  const PracticeSelection({required this.partId, required this.played, this.accompanied = const {}, this.loop});

  final PartId partId;

  /// Roles of [partId] the user plays and is judged on.
  final Set<RoleId> played;

  /// Roles, in any part, the app sounds as accompaniment.
  final Set<RoleId> accompanied;
  final TickRange? loop;

  PracticeSelection copyWith({
    PartId? partId,
    Set<RoleId>? played,
    Set<RoleId>? accompanied,
    TickRange? loop,
    bool clearLoop = false,
  }) => PracticeSelection(
    partId: partId ?? this.partId,
    played: played ?? this.played,
    accompanied: accompanied ?? this.accompanied,
    loop: clearLoop ? null : (loop ?? this.loop),
  );
}

/// Accuracy (0..1) needed for each star.
class StarThresholds {
  const StarThresholds({this.one = 0.5, this.two = 0.75, this.three = 0.9});

  final double one;
  final double two;
  final double three;

  int starsFor(double score) => score >= three
      ? 3
      : score >= two
      ? 2
      : score >= one
      ? 1
      : 0;
}

/// Per-step overrides. A lesson step is a mode plus these (9.3).
class StepOptions {
  const StepOptions({
    this.anyPitch = false,
    this.hideNotes = false,
    this.forceJudgeOrnaments = false,
    this.revealAfterFailures = 3,
    this.stars = const StarThresholds(),
    this.countInBars = 1,
  });

  /// Rhythm steps: any onset from any source counts, only onset is judged.
  final bool anyPitch;

  /// Ear steps: expected notes stay hidden until revealed.
  final bool hideNotes;
  final bool forceJudgeOrnaments;
  final int revealAfterFailures;
  final StarThresholds stars;

  /// Bars of count-in before a tempo run.
  final int countInBars;

  static const rhythm = StepOptions(anyPitch: true);
  static const ear = StepOptions(hideNotes: true);
}
