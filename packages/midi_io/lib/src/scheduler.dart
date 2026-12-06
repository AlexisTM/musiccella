import 'dart:async';

import 'package:score_model/score_model.dart';

class _Entry {
  _Entry(this.bytes, this.at, this.tag, this.seq);
  final List<int> bytes;
  final Timestamp at;
  final Object? tag;
  final int seq;

  bool before(_Entry o) => at < o.at || (at == o.at && seq < o.seq);
}

/// Holds future sends and releases each one when its due time comes within
/// [horizon]: zero fires at the due time, a positive horizon hands messages
/// to a platform that schedules them itself.
class SendScheduler {
  SendScheduler({required this.clock, required this.release});

  final MasterClock clock;
  final void Function(List<int> bytes, Timestamp at) release;
  final _entries = <_Entry>[];
  Timer? _timer;
  var _seq = 0;
  Duration _horizon = Duration.zero;

  Duration get horizon => _horizon;
  set horizon(Duration h) {
    _horizon = h;
    _arm();
  }

  int get pending => _entries.length;

  void add(List<int> bytes, Timestamp at, Object? tag) {
    final e = _Entry(bytes, at, tag, _seq++);
    var lo = 0;
    var hi = _entries.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (_entries[mid].before(e)) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    _entries.insert(lo, e);
    if (lo == 0) _arm();
  }

  void cancel(Object tag) {
    _entries.removeWhere((e) => identical(e.tag, tag));
    _arm();
  }

  void cancelAfter(Object tag, Timestamp t) {
    _entries.removeWhere((e) => identical(e.tag, tag) && e.at > t);
    _arm();
  }

  void clear() {
    _entries.clear();
    _timer?.cancel();
    _timer = null;
  }

  void _arm() {
    _timer?.cancel();
    _timer = null;
    if (_entries.isEmpty) return;
    final wait = _entries.first.at.difference(clock.now()) - _horizon;
    _timer = Timer(wait.isNegative ? Duration.zero : wait, _fire);
  }

  void _fire() {
    _timer = null;
    final limit = clock.now() + _horizon;
    while (_entries.isNotEmpty && _entries.first.at <= limit) {
      final e = _entries.removeAt(0);
      release(e.bytes, e.at);
    }
    _arm();
  }
}
