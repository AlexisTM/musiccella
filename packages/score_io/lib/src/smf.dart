import 'dart:typed_data';

import 'importer.dart';

class SmfEvent {
  SmfEvent(this.tick, this.status, this.data1, this.data2, {this.metaType, this.data});
  final int tick;

  /// Full status byte (0x80..0xEF for channel messages, 0xFF meta, 0xF0/0xF7 sysex).
  final int status;
  final int data1;
  final int data2;
  final int? metaType;
  final Uint8List? data;

  int get kind => status & 0xF0;
  int get channel => status & 0x0F;
  bool get isMeta => status == 0xFF;
}

class SmfFile {
  SmfFile(this.format, this.division, this.tracks);
  final int format;
  final int division;
  final List<List<SmfEvent>> tracks;
}

class _Reader {
  _Reader(this.b, this.pos, this.end);
  final Uint8List b;
  int pos;
  final int end;
  bool get done => pos >= end;
  int byte() => pos < end ? b[pos++] : 0;
  int vlq() {
    var v = 0;
    for (var i = 0; i < 4; i++) {
      final c = byte();
      v = (v << 7) | (c & 0x7F);
      if (c & 0x80 == 0) break;
    }
    return v;
  }

  Uint8List take(int n) {
    final e = (pos + n).clamp(pos, end);
    final out = Uint8List.fromList(b.sublist(pos, e));
    pos = e;
    return out;
  }
}

int _u32(Uint8List b, int p) => (b[p] << 24) | (b[p + 1] << 16) | (b[p + 2] << 8) | b[p + 3];
int _u16(Uint8List b, int p) => (b[p] << 8) | b[p + 1];

int _find(Uint8List b, String tag, int from) {
  final c = tag.codeUnits;
  for (var i = from; i + 4 <= b.length; i++) {
    if (b[i] == c[0] && b[i + 1] == c[1] && b[i + 2] == c[2] && b[i + 3] == c[3]) return i;
  }
  return -1;
}

bool looksLikeSmf(Uint8List b) {
  if (b.length < 14) return false;
  final at = _find(b, 'MThd', 0);
  return at == 0 || (at > 0 && at < 64 && _find(b, 'RIFF', 0) == 0);
}

SmfFile readSmf(Uint8List b) {
  final h = _find(b, 'MThd', 0);
  if (h < 0 || h > 64 || h + 14 > b.length) throw ImportException('Not a standard MIDI file');
  final hlen = _u32(b, h + 4);
  final format = _u16(b, h + 8);
  final ntrks = _u16(b, h + 10);
  final division = _u16(b, h + 12);
  var p = h + 8 + hlen;
  final tracks = <List<SmfEvent>>[];
  while (p + 8 <= b.length && tracks.length < ntrks) {
    final id = String.fromCharCodes(b.sublist(p, p + 4));
    final len = _u32(b, p + 4);
    final start = p + 8;
    final end = (start + len).clamp(start, b.length);
    if (id == 'MTrk') tracks.add(_readTrack(_Reader(b, start, end)));
    p = end;
  }
  return SmfFile(format, division, tracks);
}

List<SmfEvent> _readTrack(_Reader r) {
  final out = <SmfEvent>[];
  var tick = 0;
  var running = 0;
  while (!r.done) {
    tick += r.vlq();
    if (r.done) break;
    var status = r.b[r.pos];
    if (status & 0x80 != 0) {
      r.pos++;
    } else {
      status = running;
      if (status == 0) {
        r.pos++;
        continue;
      }
    }
    if (status == 0xFF) {
      final type = r.byte();
      final data = r.take(r.vlq());
      if (type == 0x2F) break;
      out.add(SmfEvent(tick, 0xFF, 0, 0, metaType: type, data: data));
    } else if (status == 0xF0 || status == 0xF7) {
      out.add(SmfEvent(tick, status, 0, 0, data: r.take(r.vlq())));
    } else if (status >= 0xF1) {
      final n = status == 0xF2
          ? 2
          : (status == 0xF1 || status == 0xF3)
          ? 1
          : 0;
      r.take(n);
    } else {
      running = status;
      final k = status & 0xF0;
      final d1 = r.byte() & 0x7F;
      final d2 = (k == 0xC0 || k == 0xD0) ? 0 : r.byte() & 0x7F;
      out.add(SmfEvent(tick, status, d1, d2));
    }
  }
  return out;
}

List<int> vlqBytes(int v) {
  final out = <int>[v & 0x7F];
  v >>= 7;
  while (v > 0) {
    out.insert(0, (v & 0x7F) | 0x80);
    v >>= 7;
  }
  return out;
}

/// Writes tracks of (tick, raw message bytes); meta and sysex bytes include
/// their status and length.
Uint8List writeSmf(int format, int division, List<List<(int, List<int>)>> tracks) {
  final out = BytesBuilder();
  void u32(int v) => out.add([(v >> 24) & 0xFF, (v >> 16) & 0xFF, (v >> 8) & 0xFF, v & 0xFF]);
  void u16(int v) => out.add([(v >> 8) & 0xFF, v & 0xFF]);
  out.add('MThd'.codeUnits);
  u32(6);
  u16(format);
  u16(tracks.length);
  u16(division);
  for (final t in tracks) {
    final body = BytesBuilder();
    var last = 0;
    for (final (tick, bytes) in t) {
      body.add(vlqBytes(tick - last));
      body.add(bytes);
      last = tick;
    }
    body.add([0, 0xFF, 0x2F, 0]);
    final bytes = body.toBytes();
    out.add('MTrk'.codeUnits);
    u32(bytes.length);
    out.add(bytes);
  }
  return out.toBytes();
}

List<int> metaBytes(int type, List<int> data) => [0xFF, type, ...vlqBytes(data.length), ...data];
