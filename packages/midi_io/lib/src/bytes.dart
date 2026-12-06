/// Builders and helpers for raw MIDI bytes. Channels are 0-based (0..15).
abstract final class MidiBytes {
  static const percussionChannel = 9;
  static const sustain = 64;
  static const sostenuto = 66;
  static const soft = 67;
  static const localControl = 122;
  static const allNotesOffController = 123;

  static List<int> noteOn(int channel, int pitch, int velocity) => [
    0x90 | channel & 0x0F,
    pitch & 0x7F,
    velocity & 0x7F,
  ];

  static List<int> noteOff(int channel, int pitch, [int velocity = 0]) => [
    0x80 | channel & 0x0F,
    pitch & 0x7F,
    velocity & 0x7F,
  ];

  static List<int> controlChange(int channel, int controller, int value) => [
    0xB0 | channel & 0x0F,
    controller & 0x7F,
    value & 0x7F,
  ];

  static List<int> polyPressure(int channel, int pitch, int value) => [
    0xA0 | channel & 0x0F,
    pitch & 0x7F,
    value & 0x7F,
  ];

  /// Data bytes following [status], or 0 for unknown and variable lengths.
  static int dataLength(int status) {
    if (status < 0x80) return 0;
    if (status < 0xC0) return 2;
    if (status < 0xE0) return 1;
    if (status < 0xF0) return 2;
    return switch (status) {
      0xF1 || 0xF3 => 1,
      0xF2 => 2,
      _ => 0,
    };
  }

  /// Splits a byte run into complete messages: running status resolved, a
  /// SysEx kept whole, real-time bytes on their own. Incomplete tails are
  /// dropped.
  static List<List<int>> split(List<int> bytes) {
    final out = <List<int>>[];
    int? running;
    List<int>? current;
    var need = 0;
    List<int>? sysex;
    for (final b in bytes) {
      if (b >= 0xF8) {
        out.add([b]);
        continue;
      }
      final open = sysex;
      if (open != null) {
        if (b < 0x80) {
          open.add(b);
          continue;
        }
        sysex = null;
        if (b == 0xF7) {
          out.add(open..add(b));
          continue;
        }
      }
      if (b >= 0x80) {
        current = null;
        if (b == 0xF0) {
          sysex = [b];
          running = null;
          continue;
        }
        running = b < 0xF0 ? b : null;
        final n = dataLength(b);
        if (n == 0) {
          if (b >= 0xF0) out.add([b]);
          continue;
        }
        current = [b];
        need = n;
        continue;
      }
      var msg = current;
      if (msg == null) {
        final status = running;
        if (status == null) continue;
        msg = current = [status];
        need = dataLength(status);
      }
      msg.add(b);
      if (msg.length == need + 1) {
        out.add(msg);
        current = null;
      }
    }
    return out;
  }

  static bool equal(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
