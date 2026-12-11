import 'dart:convert';
import 'dart:typed_data';

import 'package:score_model/score_model.dart';

import 'smf.dart';

/// Writes the performance layer as SMF type 1: a conductor track with
/// tempo, meter and key, then one track per part.
class MidiExporter {
  const MidiExporter();

  Uint8List write(Score score) {
    final ppq = score.ticksPerQuarter;
    final f = ppq > 0x7FFF ? (ppq / 0x7FFF).ceil() : 1;
    final div = ppq ~/ f;
    int t(int tick) => f == 1 ? tick : (tick * div / ppq).round();

    final conductor = <(int, int, int, List<int>)>[];
    var seq = 0;
    if (score.meta.title.isNotEmpty) {
      conductor.add((0, 0, seq++, metaBytes(0x03, utf8.encode(score.meta.title))));
    }
    if (score.meta.copyright.isNotEmpty) {
      conductor.add((0, 0, seq++, metaBytes(0x02, utf8.encode(score.meta.copyright))));
    }
    for (final c in score.tempoMap.changes) {
      final m = c.microsPerQuarter.clamp(1, 0xFFFFFF);
      conductor.add((t(c.at), 1, seq++, metaBytes(0x51, [(m >> 16) & 0xFF, (m >> 8) & 0xFF, m & 0xFF])));
    }
    TimeSignature? lastTs;
    KeySignature? lastKey;
    for (final u in score.unrolledMeasures) {
      final nominal = score.timeAt(u.measure);
      final ts = u.length == nominal.measureTicks(ppq) ? nominal : _fit(u.length, ppq) ?? nominal;
      if (ts != lastTs) {
        var log = 0;
        while ((1 << log) < ts.beatType) {
          log++;
        }
        conductor.add((t(u.performanceStart), 2, seq++, metaBytes(0x58, [ts.beats, log, 24, 8])));
        lastTs = ts;
      }
      final key = score.keyAt(u.measure);
      if (key != lastKey) {
        conductor.add((
          t(u.performanceStart),
          2,
          seq++,
          metaBytes(0x59, [key.fifths & 0xFF, key.mode == KeyMode.minor ? 1 : 0]),
        ));
        lastKey = key;
      }
    }

    final tracks = <List<(int, int, int, List<int>)>>[conductor];
    final taken = {
      for (final p in score.parts)
        if (p.midiChannel != null) p.midiChannel! & 0x0F,
    };
    final free = [
      for (var c = 0; c < 16; c++)
        if (c != 9 && !taken.contains(c)) c,
    ];
    final melodic = free.isNotEmpty
        ? free
        : [
            for (var c = 0; c < 16; c++)
              if (c != 9) c,
          ];
    var auto = 0;
    for (final part in score.parts) {
      final ch = part.midiChannel != null ? part.midiChannel! & 0x0F : melodic[auto++ % melodic.length];
      final ev = <(int, int, int, List<int>)>[];
      var s = 0;
      if (part.name.isNotEmpty) ev.add((0, 0, s++, metaBytes(0x03, utf8.encode(part.name))));
      if (part.midiProgram != null) ev.add((0, 0, s++, [0xC0 | ch, part.midiProgram! & 0x7F]));
      for (final c in part.controls) {
        final cc = switch (c.kind) {
          ControlKind.sustain => 64,
          ControlKind.sostenuto => 66,
          ControlKind.soft => 67,
        };
        ev.add((t(c.at), 2, s++, [0xB0 | ch, cc, c.value & 0x7F]));
      }
      final notes = [...part.notes]
        ..sort((a, b) {
          if (a.start != b.start) return a.start - b.start;
          if (a.pitch != b.pitch) return a.pitch - b.pitch;
          return a.duration - b.duration;
        });
      for (final n in notes) {
        final on = [0x90 | ch, n.pitch & 0x7F, n.velocity.clamp(1, 127)];
        final off = [0x80 | ch, n.pitch & 0x7F, 64];
        final start = t(n.start);
        final end = t(n.end);
        ev.add((start, 3, s++, on));
        ev.add(end > start ? (end, 1, s++, off) : (start, 3, s++, off));
      }
      tracks.add(ev);
    }

    final sorted = [
      for (final tr in tracks)
        [
          for (final e
              in tr.toList()..sort((a, b) {
                if (a.$1 != b.$1) return a.$1 - b.$1;
                if (a.$2 != b.$2) return a.$2 - b.$2;
                return a.$3 - b.$3;
              }))
            (e.$1, e.$4),
        ],
    ];
    return writeSmf(1, div, sorted);
  }

  static TimeSignature? _fit(int length, int ppq) {
    for (final d in const [4, 8, 16, 32]) {
      final unit = ppq * 4 ~/ d;
      if (unit > 0 && length % unit == 0 && length ~/ unit < 256) {
        return TimeSignature(length ~/ unit, d);
      }
    }
    return null;
  }
}
