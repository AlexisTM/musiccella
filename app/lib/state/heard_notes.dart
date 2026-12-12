import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:score_model/score_model.dart';

/// What the microphone heard last, as chords: notes struck together form one,
/// and it stays shown a moment since most detectors report no release.
class HeardNotes extends ValueNotifier<Set<int>> {
  HeardNotes({this.together = const Duration(milliseconds: 90), this.hold = const Duration(milliseconds: 1500)})
    : super(const {});

  final Duration together;
  final Duration hold;

  /// The latest chords, newest first.
  final recent = ValueNotifier<List<Set<int>>>(const []);
  static const keep = 8;

  Timestamp? _groupAt;
  Timer? _expire;

  void add(NoteInput n) {
    final p = n.pitch;
    if (p == null) return;
    if (!n.on) {
      if (value.contains(p)) value = {...value}..remove(p);
      return;
    }
    final at = _groupAt;
    final joins = at != null && value.isNotEmpty && (n.at.micros - at.micros).abs() <= together.inMicroseconds;
    if (joins) {
      value = {...value, p};
      recent.value = [value, ...recent.value.skip(1)];
    } else {
      _groupAt = n.at;
      value = {p};
      recent.value = [value, ...recent.value.take(keep - 1)];
    }
    _expire?.cancel();
    _expire = Timer(hold, () => value = const {});
  }

  void clear() {
    _expire?.cancel();
    _groupAt = null;
    value = const {};
    recent.value = const [];
  }

  @override
  void dispose() {
    _expire?.cancel();
    recent.dispose();
    super.dispose();
  }
}
