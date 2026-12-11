import 'dart:collection';

import 'package:score_model/score_model.dart';

import 'bytes.dart';

/// Drops the copies an echoing device sends back (7.2). Every sent message
/// is queued; a returned message cancels the oldest equal send among the
/// first [window] and, since echoes keep wire order, the unechoed sends
/// queued before it.
class LoopGuard {
  LoopGuard({this.maxAge = const Duration(seconds: 2)});

  /// Sent messages that never came back are forgotten after this long.
  final Duration maxAge;

  /// Off until the device is flagged as echoing. Sends are queued either way
  /// so echoes that beat the flag can still be matched.
  bool enabled = false;

  /// Echoes come back in order, so a match deeper than this is a key press.
  static const window = 32;

  final _queue = Queue<({List<int> bytes, Timestamp at})>();

  int get pending => _queue.length;

  void sent(List<int> bytes, Timestamp at) {
    _expire(at);
    for (final m in MidiBytes.split(bytes)) {
      _queue.add((bytes: _key(m), at: at));
    }
  }

  /// True when [message] is the returned copy of a pending send.
  bool drop(List<int> message, Timestamp now) => enabled && take(message, now);

  /// Removes the oldest of the first [window] pending sends equal to
  /// [message] and those before it, whether or not the guard is enabled.
  bool take(List<int> message, Timestamp now) {
    _expire(now);
    final key = _key(message);
    var n = 0;
    for (final e in _queue) {
      if (n++ == window) break;
      if (MidiBytes.equal(e.bytes, key)) {
        while (n-- > 0) {
          _queue.removeFirst();
        }
        return true;
      }
    }
    return false;
  }

  void _expire(Timestamp now) {
    while (_queue.isNotEmpty && now.difference(_queue.first.at) > maxAge) {
      _queue.removeFirst();
    }
  }

  /// Devices re-encode note-offs, so both forms compare equal at any velocity.
  static List<int> _key(List<int> m) => isNoteOff(m) ? [0x80 | (m[0] & 0x0F), m[1], 0] : m;

  static bool isNoteOff(List<int> m) =>
      m.length == 3 && ((m[0] & 0xF0) == 0x80 || ((m[0] & 0xF0) == 0x90 && m[2] == 0));

  void clear() => _queue.clear();
}
