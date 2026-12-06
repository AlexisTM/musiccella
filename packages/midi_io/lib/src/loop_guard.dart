import 'dart:collection';

import 'package:score_model/score_model.dart';

import 'bytes.dart';

/// Drops the copies an echoing device sends back (7.2). Every sent message
/// is queued; an incoming message is dropped only when it equals the head of
/// the queue exactly, so one sent message cancels one returned message.
class LoopGuard {
  LoopGuard({this.maxAge = const Duration(seconds: 2)});

  /// Sent messages that never came back are forgotten after this long.
  final Duration maxAge;

  /// Off until the echo probe flags the device.
  bool enabled = false;

  final _queue = Queue<({List<int> bytes, Timestamp at})>();

  int get pending => _queue.length;

  void sent(List<int> bytes, Timestamp at) {
    if (!enabled) return;
    for (final m in MidiBytes.split(bytes)) {
      _queue.add((bytes: m, at: at));
    }
  }

  /// True when [message] is the returned copy of the oldest pending send.
  bool drop(List<int> message, Timestamp now) {
    if (!enabled) return false;
    while (_queue.isNotEmpty && now.difference(_queue.first.at) > maxAge) {
      _queue.removeFirst();
    }
    if (_queue.isEmpty || !MidiBytes.equal(_queue.first.bytes, message)) return false;
    _queue.removeFirst();
    return true;
  }

  void clear() => _queue.clear();
}
