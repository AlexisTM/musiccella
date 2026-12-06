part of 'session.dart';

/// Feeds the expected notes of the played roles into a session as perfectly
/// timed inputs, through the same path as every other source (7.4).
///
/// A session with `AutoplayMode.playedRoles` or `all` runs its own instance
/// from `tick()`. Another instance can drive any session the same way.
class AutoplaySource {
  AutoplaySource(this.session);

  static const SourceId sourceId = 'autoplay';

  final PracticeSession session;
  int _generation = -1;
  int? _next;
  final _held = <({int pitch, double endU})>[];

  /// Feeds every input due by now.
  void tick() {
    if (session._phase == _Phase.active) _feed();
  }

  void _sync() {
    if (_generation == session._generation) return;
    _releaseAll(session.clock.now());
    _generation = session._generation;
    _next = session._firstOcc();
  }

  void _releaseAll(Timestamp at) {
    final held = [..._held];
    _held.clear();
    for (final h in held) {
      session.input(NoteInput(pitch: h.pitch, at: at, on: false, source: sourceId));
    }
  }

  void _feed() {
    _sync();
    final s = session;
    final tr = s._transport;
    while (s._phase == _Phase.active) {
      final uNow = tr.uAt(s.clock.now());
      final occ = _next;
      final onU = occ == null ? double.infinity : s._occU(occ);
      _held.sort((a, b) => a.endU.compareTo(b.endU));
      while (_held.isNotEmpty && _held.first.endU <= uNow && _held.first.endU <= onU) {
        final h = _held.removeAt(0);
        s.input(NoteInput(pitch: h.pitch, at: tr.timeOfU(h.endU), on: false, source: sourceId));
      }
      if (occ == null || onU > uNow + 1e-9) break;
      final pass = s._passOf(occ);
      _next = s._nextOcc(occ);
      for (final n in s._groupOf(occ).notes) {
        // Wait mode presses the whole chord at once; tempo mode is exact per note.
        final at = tr.timeOfU(s.mode == Mode.tempo ? tr.uOf(n.start, pass) : onU);
        final i = _held.indexWhere((h) => h.pitch == n.pitch);
        if (i >= 0) {
          _held.removeAt(i);
          s.input(NoteInput(pitch: n.pitch, at: at, on: false, source: sourceId));
        }
        _held.add((pitch: n.pitch, endU: tr.uOf(n.end, pass)));
        s.input(NoteInput(pitch: n.pitch, at: at, on: true, velocity: n.velocity, source: sourceId));
      }
    }
  }
}
