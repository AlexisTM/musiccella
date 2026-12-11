import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:score_model/score_model.dart';

import 'importer.dart';
import 'quantizer.dart';
import 'role_splitter.dart';
import 'smf.dart';

class _Note {
  _Note(this.track, this.channel, this.pitch, this.start, this.end, this.velocity);
  final int track;
  final int channel;
  final int pitch;
  final int start;
  final int end;
  final int velocity;
}

/// Standard MIDI files, types 0 and 1. The performance is kept exactly as
/// recorded; the notation is built by the [Quantizer].
class MidiImporter implements ScoreImporter {
  MidiImporter({this.quantizer = const QuantizerOptions(), this.splitWideParts = true});

  final QuantizerOptions quantizer;

  /// Give a part two staves when its notes sit well on both sides of middle C.
  final bool splitWideParts;

  @override
  bool canRead(Uint8List bytes, String name) {
    if (looksLikeSmf(bytes)) return true;
    final ext = extensionOf(name);
    return ext == 'mid' || ext == 'midi' || ext == 'smf' || ext == 'kar';
  }

  @override
  Score read(Uint8List bytes, {String? name}) {
    final smf = readSmf(bytes);
    if (smf.tracks.isEmpty) throw ImportException('MIDI file has no tracks');
    final smpte = smf.division & 0x8000 != 0;
    int ppq;
    int? fixedMpq;
    if (smpte) {
      final fps = 256 - (smf.division >> 8);
      final tpf = smf.division & 0xFF;
      ppq = (fps == 29 ? 30 : fps) * tpf;
      final ticksPerSecond = (fps == 29 ? 29.97 : fps.toDouble()) * tpf;
      fixedMpq = (1e6 * ppq / ticksPerSecond).round();
    } else {
      ppq = smf.division;
    }
    if (ppq <= 0) throw ImportException('MIDI file has no time division');

    final tempos = <TempoChange>[];
    final timeSigs = <(int, TimeSignature)>[];
    final keySigs = <(int, KeySignature)>[];
    final trackNames = <int, String>{};
    final instrumentNames = <int, String>{};
    var copyright = '';
    final notes = <_Note>[];
    final programs = <(int, int, int, int)>[];
    final ccs = <(int, int, int, int, int)>[];

    for (var ti = 0; ti < smf.tracks.length; ti++) {
      final open = <(int, int), List<(int, int)>>{};
      var lastTick = 0;
      void close(int ch, int pitch, int tick) {
        final q = open[(ch, pitch)];
        if (q == null || q.isEmpty) return;
        final (start, vel) = q.removeAt(0);
        notes.add(_Note(ti, ch, pitch, start, tick, vel));
      }

      for (final e in smf.tracks[ti]) {
        lastTick = e.tick;
        if (e.isMeta) {
          final d = e.data!;
          switch (e.metaType) {
            case 0x51 when d.length >= 3:
              if (fixedMpq == null) {
                tempos.add(TempoChange(e.tick, (d[0] << 16) | (d[1] << 8) | d[2]));
              }
            case 0x58 when d.length >= 2:
              if (d[0] > 0 && d[1] < 8) timeSigs.add((e.tick, TimeSignature(d[0], 1 << d[1])));
            case 0x59 when d.length >= 2:
              final sf = d[0] >= 128 ? d[0] - 256 : d[0];
              keySigs.add((e.tick, KeySignature(sf.clamp(-7, 7), d[1] == 1 ? KeyMode.minor : KeyMode.major)));
            case 0x03:
              trackNames.putIfAbsent(ti, () => _text(d));
            case 0x04:
              instrumentNames.putIfAbsent(ti, () => _text(d));
            case 0x02:
              if (copyright.isEmpty) copyright = _text(d);
          }
          continue;
        }
        if (e.status >= 0xF0) continue;
        final ch = e.channel;
        switch (e.kind) {
          case 0x90 when e.data2 > 0:
            open.putIfAbsent((ch, e.data1), () => []).add((e.tick, e.data2));
          case 0x90 || 0x80:
            close(ch, e.data1, e.tick);
          case 0xC0:
            programs.add((ti, ch, e.tick, e.data1));
          case 0xB0:
            if (e.data1 == 64 || e.data1 == 66 || e.data1 == 67) {
              ccs.add((ti, ch, e.tick, e.data1, e.data2));
            } else if (e.data1 == 120 || e.data1 == 123) {
              for (final k in open.keys.where((k) => k.$1 == ch).toList()) {
                while (open[k]!.isNotEmpty) {
                  close(ch, k.$2, e.tick);
                }
              }
            }
        }
      }
      for (final k in open.keys.toList()) {
        while (open[k]!.isNotEmpty) {
          close(k.$1, k.$2, lastTick);
        }
      }
    }

    final single = smf.format == 0 || smf.tracks.length == 1;
    final groups = <(int, int)>[];
    if (single) {
      final chs = notes.map((n) => n.channel).toSet().toList()..sort();
      for (final c in chs) {
        groups.add((-1, c));
      }
    } else {
      for (var ti = 0; ti < smf.tracks.length; ti++) {
        final chs = notes.where((n) => n.track == ti).map((n) => n.channel).toSet().toList()..sort();
        for (final c in chs) {
          groups.add((ti, c));
        }
      }
    }
    final noteTracks = notes.map((n) => n.track).toSet();

    var nextId = 1;
    final parts = <Part>[];
    for (var gi = 0; gi < groups.length; gi++) {
      final (track, ch) = groups[gi];
      final mine = notes.where((n) => n.channel == ch && (track < 0 || n.track == track)).toList()
        ..sort((a, b) => a.start != b.start ? a.start - b.start : a.pitch - b.pitch);
      final multi = groups.where((g) => g.$1 == track).length > 1;
      String? base = track >= 0 ? trackNames[track] ?? instrumentNames[track] : null;
      if (track < 0) base = multi ? instrumentNames[0] : trackNames[0] ?? instrumentNames[0];
      final label = (base == null || base.trim().isEmpty)
          ? (track >= 0 && !multi ? 'Track ${track + 1}' : 'Channel ${ch + 1}')
          : multi
          ? '${base.trim()} ${ch + 1}'
          : base.trim();

      int? program;
      final firstStart = mine.isEmpty ? 0 : mine.first.start;
      final own = programs.where((p) => p.$2 == ch && (track < 0 || p.$1 == track)).toList();
      final any = programs.where((p) => p.$2 == ch).toList();
      for (final p in own) {
        if (p.$3 <= firstStart) program = p.$4;
      }
      program ??= own.isNotEmpty ? own.first.$4 : (any.isNotEmpty ? any.first.$4 : null);

      final controls = <ControlEvent>[
        for (final c in ccs)
          if (c.$2 == ch && (track < 0 || c.$1 == track || !noteTracks.contains(c.$1)))
            ControlEvent(
              c.$3,
              c.$4 == 64
                  ? ControlKind.sustain
                  : c.$4 == 66
                  ? ControlKind.sostenuto
                  : ControlKind.soft,
              c.$5,
            ),
      ];
      final ordered = List.generate(controls.length, (i) => i)
        ..sort((a, b) {
          final c = controls[a].at - controls[b].at;
          return c != 0 ? c : a - b;
        });

      var events = [
        for (final n in mine)
          NoteEvent(id: 0, pitch: n.pitch, start: n.start, duration: n.end - n.start, velocity: n.velocity),
      ];
      if (splitWideParts && ch != 9 && _wide(events)) {
        events = [
          for (final e in const RoleSplitter().split(
            events,
            upper: 'upper',
            lower: 'lower',
            maxSpan: 16,
            chordWindow: ppq ~/ 16,
          ))
            e.copyWith(role: unassignedRole, staff: e.role == 'lower' ? 1 : 0),
        ];
      }
      events = [for (final e in events) e.copyWith(id: nextId++)];

      parts.add(
        Part(
          id: 'P${gi + 1}',
          name: label,
          staves: const [],
          notes: events,
          controls: [for (final i in ordered) controls[i]],
          midiProgram: program,
          midiChannel: ch,
        ),
      );
    }

    var end = 1;
    for (final n in notes) {
      if (n.end > end) end = n.end;
    }
    var reach = end;
    for (final c in ccs) {
      if (c.$3 > reach) reach = c.$3;
    }
    for (final t in tempos) {
      if (t.at > reach) reach = t.at;
    }
    final measures = _measures(ppq, timeSigs, keySigs, end, reach);
    final title = (single || !noteTracks.contains(0)) ? trackNames[0] ?? '' : '';
    final perf = Score(
      meta: ScoreMeta(
        title: title.trim().isEmpty && name != null ? baseName(name) : title.trim(),
        copyright: copyright,
        source: SourceFormat.midi,
        sourceName: name,
      ),
      ticksPerQuarter: ppq,
      measures: measures,
      parts: parts,
      tempoMap: fixedMpq != null ? TempoMap(ppq, [TempoChange(0, fixedMpq)]) : TempoMap(ppq, tempos),
    );
    return Quantizer(quantizer).buildNotation(perf);
  }

  static bool _wide(List<NoteEvent> notes) {
    if (notes.length < 4) return false;
    var below = 0, lo = 127, hi = 0;
    for (final n in notes) {
      if (n.pitch < 60) below++;
      if (n.pitch < lo) lo = n.pitch;
      if (n.pitch > hi) hi = n.pitch;
    }
    final above = notes.length - below;
    return below >= notes.length * 0.15 && above >= notes.length * 0.15 && hi - lo >= 19;
  }

  static const _maxMeasures = 20000;

  static String _text(Uint8List d) => utf8.decode(d, allowMalformed: true).replaceAll('\u0000', '');

  static List<MeasureInfo> _measures(
    int ppq,
    List<(int, TimeSignature)> sigs,
    List<(int, KeySignature)> keys,
    int end,
    int reach,
  ) {
    final byTick = <int, TimeSignature>{};
    for (final (t, s) in sigs) {
      byTick[t] = s;
    }
    final changes = byTick.keys.toList()..sort();
    final keyByTick = <int, KeySignature>{};
    for (final (t, k) in keys) {
      keyByTick[t] = k;
    }
    final keyTicks = keyByTick.keys.toList()..sort();

    final out = <MeasureInfo>[];
    var t = 0;
    var ts = TimeSignature.common;
    TimeSignature? prev;
    var ci = 0;
    var ki = 0;
    while (t < end || out.isEmpty) {
      if (out.length >= _maxMeasures) throw ImportException('MIDI file is too long');
      while (ci < changes.length && changes[ci] <= t) {
        ts = byTick[changes[ci]]!;
        ci++;
      }
      var len = ts.measureTicks(ppq);
      if (len <= 0) len = 1;
      if (ci < changes.length && changes[ci] < t + len) len = changes[ci] - t;
      KeySignature? key;
      while (ki < keyTicks.length && keyTicks[ki] < t + len) {
        key = keyByTick[keyTicks[ki]];
        ki++;
      }
      out.add(
        MeasureInfo(
          index: out.length,
          start: t,
          length: len,
          time: prev != ts ? ts : null,
          key: key,
          implicit: len != ts.measureTicks(ppq),
        ),
      );
      prev = ts;
      t += len;
    }
    // The quantizer extends the last measure's meter out to the last pedal or tempo event.
    final tail = math.max(1, ts.measureTicks(ppq));
    if (reach > t && out.length + (reach - t) ~/ tail >= _maxMeasures) {
      throw ImportException('MIDI file is too long');
    }
    return out;
  }
}
