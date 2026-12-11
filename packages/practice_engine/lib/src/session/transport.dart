import 'package:score_model/score_model.dart';

/// Session timeline over a score: ticks through the [TempoMap], the session
/// tempo scale on top, count-in lead, A-B loop and the wait-mode hold.
///
/// Internally time on the score is `u`: score seconds at 100% tempo counted
/// without loop wraps, so `u` never goes back while playing.
class Transport {
  Transport(this.tempoMap, {double scale = 1}) : _scale = clampScale(scale);

  static const minScale = 0.25;
  static const maxScale = 1.5;

  static double clampScale(double s) => s.clamp(minScale, maxScale).toDouble();

  final TempoMap tempoMap;
  double _scale;
  double _u0 = 0;
  Timestamp _t0 = Timestamp.zero;
  bool _moving = false;
  double? _holdU;
  Tick? _leadTick;
  TickRange? _loop;
  double _loopSa = 0;
  double _loopSb = 0;

  double get scale => _scale;
  bool get moving => _moving;
  TickRange? get loop => _loop;
  double? get holdU => _holdU;

  double _secPerTick(num tick) => tempoMap.tempoAt(tick).microsPerQuarter / 1e6 / tempoMap.ticksPerQuarter;

  /// Score seconds of [tick]. Ticks before the lead point (count-in) run at
  /// the tempo found there.
  double secondsOf(num tick) {
    final lead = _leadTick;
    if (lead == null || tick >= lead) return tempoMap.secondsAt(tick);
    return tempoMap.secondsAt(lead) - (lead - tick) * _secPerTick(lead);
  }

  double tickOfSeconds(double s) {
    final lead = _leadTick;
    if (lead == null) return tempoMap.tickAtSeconds(s);
    final leadS = tempoMap.secondsAt(lead);
    if (s >= leadS) return tempoMap.tickAtSeconds(s);
    return lead - (leadS - s) / _secPerTick(lead);
  }

  double _rawU(Timestamp t) => _moving ? _u0 + t.difference(_t0).inMicroseconds / 1e6 * _scale : _u0;

  double uAt(Timestamp t) {
    final u = _rawU(t);
    final h = _holdU;
    return h != null && u > h ? h : u;
  }

  /// Starts moving from [lead] ticks before [from].
  void start(Tick from, Timestamp now, {Tick lead = 0}) {
    _leadTick = lead > 0 ? from : null;
    _u0 = secondsOf(from - lead);
    _t0 = now;
    _moving = true;
    _holdU = null;
  }

  /// Moves to [tick] at [now] without changing the moving state.
  void jump(Tick tick, Timestamp now) {
    _leadTick = null;
    _u0 = secondsOf(tick);
    _t0 = now;
    _holdU = null;
  }

  void stop() {
    _moving = false;
    _holdU = null;
  }

  void pause(Timestamp now) {
    if (!_moving) return;
    _u0 = uAt(now);
    _t0 = now;
    _moving = false;
  }

  void resume(Timestamp now) {
    if (_moving) return;
    _t0 = now;
    _moving = true;
  }

  void setScale(double s, Timestamp now) {
    _u0 = uAt(now);
    _t0 = now;
    _scale = clampScale(s);
  }

  /// The transport will not pass [u] until [releaseHold].
  void hold(double? u) => _holdU = u;

  /// Ends the hold at [at]. If the transport was already waiting, it moves on
  /// from the hold point at [at].
  void releaseHold(Timestamp at) {
    final h = _holdU;
    _holdU = null;
    if (h == null || !_moving) return;
    if (_rawU(at) > h) {
      _u0 = h;
      _t0 = at;
    }
  }

  /// Jumps ahead to the hold point at [at] if the transport has not reached it.
  void jumpToHold(Timestamp at) {
    final h = _holdU;
    if (h == null || !_moving || _rawU(at) >= h) return;
    _u0 = h;
    _t0 = at;
  }

  /// Call [jump] or [start] afterwards: the loop changes how `u` maps to ticks.
  void setLoop(TickRange? loop) {
    if (loop == null || loop.length <= 0) {
      _loop = null;
      return;
    }
    _loop = loop;
    _loopSa = tempoMap.secondsAt(loop.start);
    _loopSb = tempoMap.secondsAt(loop.end);
  }

  double get _loopLen => _loopSb - _loopSa;

  /// The `u` span covered by [pass]: pass 0 is open below, and unbounded
  /// above without a loop.
  ({double start, double end}) passSpan(int pass) {
    if (_loop == null) return (start: double.negativeInfinity, end: double.infinity);
    return (start: pass == 0 ? double.negativeInfinity : _loopSa + pass * _loopLen, end: _loopSb + pass * _loopLen);
  }

  /// Loop pass and tick at [u]. Pass 0 is the run up to the first loop end.
  ({int pass, double tick}) locate(double u) {
    if (_loop == null || u < _loopSb) return (pass: 0, tick: tickOfSeconds(u));
    final k = ((u - _loopSa) / _loopLen).floor();
    return (pass: k, tick: tempoMap.tickAtSeconds(u - k * _loopLen));
  }

  /// Only pass 0 runs the count-in, so later passes use the tempo map as is.
  double uOf(num tick, int pass) => pass == 0 ? secondsOf(tick) : tempoMap.secondsAt(tick) + pass * _loopLen;

  /// When [u] is reached on the master clock, assuming no hold and no pause.
  Timestamp timeOfU(double u) => _t0 + Duration(microseconds: ((u - _u0) / _scale * 1e6).round());

  Timestamp timeOfTick(num tick, {int pass = 0}) => timeOfU(uOf(tick, pass));

  double positionAt(Timestamp t) => locate(uAt(t)).tick;

  int passAt(Timestamp t) => locate(uAt(t)).pass;

  /// Real duration of one quarter at [tick], tempo scale included.
  Duration quarterAt(num tick) => Duration(microseconds: (tempoMap.tempoAt(tick).microsPerQuarter / _scale).round());
}
