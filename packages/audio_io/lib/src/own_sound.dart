/// One note the app itself plays, on the master frame timeline.
class OwnNote {
  const OwnNote(this.frame, this.pitch, this.velocity, {this.channel = 0});
  final int frame;
  final int pitch;
  final int velocity;
  final int channel;
}

/// What the app is playing and when, so the mic detector can predict its own
/// sound at the microphone (7.3). Fed by [NativeSynth] for every scheduled event.
class OwnSoundModel {
  final List<OwnNote> _ons = [];
  final List<int> _clicks = [];

  /// Calibrated comb rise at the mic per pitch band (`pitch ~/ 12`) for a note
  /// played at velocity 100. Empty until a loopback run.
  Map<int, double> levelByBand = const {};

  void noteOn(int frame, int pitch, int velocity, {int channel = 0}) {
    if (velocity <= 0) return;
    _ons.add(OwnNote(frame, pitch, velocity, channel: channel));
  }

  void click(int frame) => _clicks.add(frame);

  /// Drops everything scheduled after [frame] (all notes off).
  void cancelAfter(int frame) {
    _ons.removeWhere((n) => n.frame > frame);
    _clicks.removeWhere((c) => c > frame);
  }

  /// Forgets events older than [frame].
  void prune(int frame) {
    _ons.removeWhere((n) => n.frame < frame);
    _clicks.removeWhere((c) => c < frame);
  }

  List<OwnNote> onsetsNear(int frame, int window) => [
    for (final n in _ons)
      if ((n.frame - frame).abs() <= window) n,
  ];

  bool clickNear(int frame, int window) => _clicks.any((c) => (c - frame).abs() <= window);

  bool get isEmpty => _ons.isEmpty && _clicks.isEmpty;

  /// Calibrated level for [pitch], interpolated between measured bands; null
  /// without calibration.
  double? levelFor(int pitch) {
    if (levelByBand.isEmpty) return null;
    final band = pitch ~/ 12;
    final exact = levelByBand[band];
    if (exact != null) return exact;
    final bands = levelByBand.keys.toList()..sort();
    if (band <= bands.first) return levelByBand[bands.first];
    if (band >= bands.last) return levelByBand[bands.last];
    for (var i = 1; i < bands.length; i++) {
      if (band < bands[i]) {
        final a = bands[i - 1], b = bands[i];
        final t = (band - a) / (b - a);
        return levelByBand[a]! + t * (levelByBand[b]! - levelByBand[a]!);
      }
    }
    return levelByBand[bands.last];
  }
}
