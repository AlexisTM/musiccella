import 'dart:typed_data';

import 'package:score_model/score_model.dart';

import 'draft.dart';
import 'frac.dart';
import 'importer.dart';
import 'musicxml_importer.dart' show parsePasses;
import 'performance_deriver.dart';

/// ABC 2.1 tunes, including multi-voice tunes, repeats and the decorations
/// used by the built-in lessons.
class AbcImporter implements ScoreImporter {
  AbcImporter({this.tune = 0});

  /// Index of the tune to read in a multi-tune file.
  final int tune;

  @override
  bool canRead(Uint8List bytes, String name) {
    if (extensionOf(name) == 'abc') return true;
    final head = headText(bytes);
    return RegExp(r'^X:', multiLine: true).hasMatch(head) && RegExp(r'^K:', multiLine: true).hasMatch(head);
  }

  static List<String> tuneTitles(String text) => [
    for (final t in _split(text).tunes)
      t
              .map((l) => RegExp(r'^T:\s*(.*)$').firstMatch(l.trim())?.group(1))
              .firstWhere((x) => x != null, orElse: () => null)
              ?.trim() ??
          '',
  ];

  @override
  Score read(Uint8List bytes, {String? name}) {
    final split = _split(decodeText(bytes));
    if (split.tunes.isEmpty) throw ImportException('No ABC tune found');
    if (tune < 0 || tune >= split.tunes.length) {
      throw ImportException('Tune $tune not found, the file has ${split.tunes.length}');
    }
    final d = _AbcParser(split.header, split.tunes[tune], name).parse();
    final built = d.build();
    return const PerformanceDeriver().derive(built, sound: d.headSound);
  }

  static ({List<String> header, List<List<String>> tunes}) _split(String text) {
    final lines = text.split(RegExp(r'\r\n|\r|\n'));
    final header = <String>[];
    final tunes = <List<String>>[];
    List<String>? cur;
    var seenX = false;
    for (final l in lines) {
      if (RegExp(r'^X:').hasMatch(l)) {
        seenX = true;
        cur = [l];
        tunes.add(cur);
        continue;
      }
      if (cur == null) {
        if (!seenX) header.add(l);
        continue;
      }
      if (l.trim().isEmpty) {
        cur = null;
        continue;
      }
      cur.add(l);
    }
    if (tunes.isEmpty && RegExp(r'^K:', multiLine: true).hasMatch(text)) {
      tunes.add(lines);
      header.clear();
    }
    return (header: header, tunes: tunes);
  }
}

class _Key {
  _Key(this.sig, this.acc);
  final KeySignature sig;
  final Map<Step, int> acc;

  static _Key of(KeySignature sig) => _Key(sig, {for (final s in Step.values) s: keyAlter(sig.fifths, s)});
}

class _KeyField {
  _Key? key;
  Clef? clef;
  int? octave;
  int? transpose;
  int? lines;
}

class _Voice {
  _Voice(this.id, this.unit, this.key, this.meter);
  final String id;
  String? name;
  Clef? clef;
  int octave = 0;
  int transpose = 0;
  int? program;
  Frac unit;
  _Key key;
  TimeSignature? meter;

  int bar = 0;
  Frac pos = Frac.zero;
  int overlay = 0;
  bool barHasContent = false;
  final barAcc = <(Step, int), int>{};
  final barLen = <int, Frac>{};
  final items = <(int, DraftElement)>[];
  final directions = <DraftDirection>[];
  final clefs = <DraftClef>[];
  final meterAt = <int, TimeSignature?>{};
  final keyAt = <int, KeySignature>{};
  final repeats = <RepeatMark>[];
  final codaSigns = <int>[];
  final pending = <String>[];
  int tupletLeft = 0;
  TupletRatio? tupletRatio;
  Object? tupletKey;
  Frac? brokenNext;
  List<DraftHead>? lastHeads;
  var beamGroup = <DraftElement>[];
  int? voltaStart;
  Set<int> voltaPasses = {};
  (int, int)? lastVolta;
  int? lines;
}

const _levelsDyn = {
  'pppp', 'ppp', 'pp', 'p', 'mp', 'mf', 'f', 'ff', 'fff', 'ffff', //
  'sfz', 'sf', 'fz', 'rfz', 'sffz', 'fp', 'sfp', 'rf',
};

class _AbcParser {
  _AbcParser(this.fileHeader, this.lines, this.name);
  final List<String> fileHeader;
  final List<String> lines;
  final String? name;

  final d = DraftScore();
  String title = '';
  String composer = '';
  TimeSignature? meter = TimeSignature.common;
  Frac? unit;
  _Key key = _Key.of(KeySignature.cMajor);
  Clef? headerClef;
  int headerOctave = 0;
  int headerTranspose = 0;
  int? headerLines;
  DraftDirection? headerTempo;
  String? scoreSpec;
  final voices = <String, _Voice>{};
  final voiceOrder = <String>[];
  final user = <String, String>{};
  _Voice? cur;
  bool inHeader = true;
  String? partOrder;
  final labels = <(String, int)>[];

  static final _fieldRe = RegExp(r'^([A-Za-z+]):(.*)$');

  DraftScore parse() {
    for (final l in fileHeader) {
      final t = l.trim();
      if (t.startsWith('%%')) {
        _directive(t);
      } else {
        final m = _fieldRe.firstMatch(t);
        if (m != null && 'LMUIK'.contains(m[1]!) && m[1] != 'K') _field(m[1]!, m[2]!.trim());
      }
    }
    for (final raw in lines) {
      final l = raw.trimRight();
      final t = l.trimLeft();
      if (t.isEmpty) continue;
      if (t.startsWith('%%')) {
        _directive(t);
        continue;
      }
      if (t.startsWith('%')) continue;
      final m = _fieldRe.firstMatch(t);
      if (m != null && _isField(m[1]!, m[2]!)) {
        _field(m[1]!, _stripComment(m[2]!).trim());
        if (m[1] == 'K' && inHeader) _endHeader();
        continue;
      }
      if (inHeader) _endHeader();
      _music(t);
    }
    if (inHeader) _endHeader();
    return _finish();
  }

  static bool _isField(String letter, String rest) {
    if (rest.startsWith('|') || rest.startsWith(':')) return false;
    if (RegExp('[a-z]').hasMatch(letter)) return 'mrsw'.contains(letter);
    return true;
  }

  static String _stripComment(String s) {
    var inQuote = false;
    for (var i = 0; i < s.length; i++) {
      if (s[i] == '"') inQuote = !inQuote;
      if (s[i] == '%' && !inQuote && (i == 0 || s[i - 1] != '\\')) return s.substring(0, i);
    }
    return s;
  }

  void _endHeader() {
    inHeader = false;
    if (unit == null) {
      final m = meter;
      unit = m != null && m.beats / m.beatType < 0.75 ? Frac(1, 16) : Frac(1, 8);
    }
    for (final v in voices.values) {
      v.unit = unit!;
    }
  }

  _Voice _voice(String id) {
    return voices.putIfAbsent(id, () {
      voiceOrder.add(id);
      return _Voice(id, unit ?? Frac(1, 8), key, meter)
        ..clef = headerClef
        ..octave = headerOctave
        ..transpose = headerTranspose
        ..lines = headerLines;
    });
  }

  _Voice get _current {
    if (cur != null) return cur!;
    return cur = voiceOrder.isEmpty ? _voice('1') : voices[voiceOrder.first]!;
  }

  void _directive(String t) {
    final m = RegExp(r'^%%\s*(\w+)\s*(.*)$').firstMatch(t);
    if (m == null) return;
    final name = m[1]!.toLowerCase();
    final value = _stripComment(m[2]!).trim();
    if (name == 'score' || name == 'staves') {
      scoreSpec = value;
    } else if (name == 'midi') {
      final p = RegExp(r'^program\s+(?:\d+\s+)?(\d+)', caseSensitive: false).firstMatch(value);
      if (p != null) {
        final prog = int.parse(p[1]!).clamp(0, 127);
        if (inHeader && cur == null) {
          for (final v in voices.values) {
            v.program ??= prog;
          }
          _defaultProgram = prog;
        } else {
          _current.program = prog;
        }
      }
    }
  }

  int? _defaultProgram;

  _Voice? _lyricVoice;
  int _lyricLineStart = 0;
  int _lyricVerse = 0;

  /// `w:` under a music line: one syllable per note of that line, each further `w:` the next verse.
  void _words(String text) {
    final v = _lyricVoice;
    if (v == null) return;
    _lyricVerse++;
    final notes = <DraftElement>[];
    DraftElement? previous;
    for (final (_, e) in v.items) {
      if (e.isRest || e.grace) continue;
      // Only a chord whose every note is held over from the last one takes no syllable.
      final continues =
          previous != null &&
          e.heads.every((h) => previous!.heads.any((p) => p.tieStart && p.spelling.pitch == h.spelling.pitch));
      previous = e;
      if (continues || v.items.indexWhere((it) => identical(it.$2, e)) < _lyricLineStart) continue;
      notes.add(e);
    }
    var n = 0;
    Lyric? last;
    DraftElement? lastNote;
    for (final t in _syllables(text)) {
      switch (t) {
        case _Bar():
          if (n > 0 && n < notes.length) {
            final bar = notes[n - 1].measure;
            while (n < notes.length && notes[n].measure == bar) {
              n++;
            }
          }
        case _Hold():
          if (last != null && lastNote != null) {
            final held = Lyric(last.text, verse: last.verse, syllabic: last.syllabic, extend: true);
            lastNote.lyrics[lastNote.lyrics.indexOf(last)] = held;
            last = held;
          }
          n++;
        case _Skip():
          n++;
        case _Syllable(:final text, :final syllabic):
          if (n >= notes.length) return;
          last = Lyric(text, verse: _lyricVerse, syllabic: syllabic);
          lastNote = notes[n++]..lyrics.add(last);
      }
    }
  }

  void _field(String letter, String value) {
    switch (letter) {
      case 'w':
        if (!inHeader) _words(value);
      case 'T':
        if (inHeader && title.isEmpty) title = value;
      case 'C':
        if (inHeader && composer.isEmpty) composer = value;
      case 'M':
        final m = _parseMeter(value);
        if (inHeader) {
          meter = m;
          for (final v in voices.values) {
            v.meter = m;
          }
        } else {
          final v = _current;
          v.meter = m;
          v.meterAt[v.bar] = m;
        }
      case 'L':
        final f = _parseFrac(value);
        if (f != null && f.isPositive) {
          if (inHeader) {
            unit = f;
            for (final v in voices.values) {
              v.unit = f;
            }
          } else {
            _current.unit = f;
          }
        }
      case 'Q':
        if (inHeader) {
          headerTempo = _tempo(value, 0, Frac.zero, unit ?? Frac(1, 8));
        } else {
          final v = _current;
          final dir = _tempo(value, v.bar, v.pos, v.unit);
          if (dir != null) v.directions.add(dir);
        }
      case 'K':
        final k = _parseKey(value);
        if (inHeader) {
          if (k.key != null) key = k.key!;
          if (k.clef != null) headerClef = k.clef;
          if (k.octave != null) headerOctave = k.octave!;
          if (k.lines != null) headerLines = k.lines;
          if (k.transpose != null) headerTranspose = k.transpose!;
          for (final v in voices.values) {
            if (k.key != null) v.key = key;
            if (k.clef != null && v.clef == null) v.clef = k.clef;
            if (k.octave != null) v.octave = k.octave!;
            if (k.transpose != null) v.transpose = k.transpose!;
          }
        } else {
          final v = _current;
          if (k.key != null) {
            v.key = k.key!;
            v.keyAt[v.bar] = k.key!.sig;
          }
          if (k.clef != null) _setClef(v, k.clef!);
          if (k.octave != null) v.octave = k.octave!;
          if (k.transpose != null) v.transpose = k.transpose!;
          if (k.lines != null) v.lines = k.lines;
        }
      case 'V':
        final parts = _tokens(value);
        if (parts.isEmpty) return;
        final v = _voice(parts.first);
        cur = v;
        _voiceProps(v, parts.skip(1).toList());
      case 'P':
        if (inHeader) {
          partOrder = value;
        } else {
          final label = RegExp('[A-Za-z]').firstMatch(value)?.group(0);
          if (label == null) return;
          final v = _current;
          final bar = v.barHasContent ? v.bar + 1 : v.bar;
          labels.add((label, bar));
          v.directions.add(DraftDirection(bar, Frac.zero, DirectionKind.text, text: label));
        }
      case 'U':
        final m = RegExp(r'^(\S)\s*=\s*(.+)$').firstMatch(value);
        if (m != null) user[m[1]!] = m[2]!.trim().replaceAll(RegExp(r'^[!+]|[!+]$'), '');
    }
  }

  void _setClef(_Voice v, Clef c) {
    if (v.items.isEmpty && v.bar == 0) {
      v.clef = c;
    } else {
      v.clefs.add(DraftClef(v.bar, v.pos, c));
    }
  }

  void _voiceProps(_Voice v, List<String> props) {
    final kf = _KeyField();
    for (final p in props) {
      final eq = p.indexOf('=');
      final k = eq < 0 ? p.toLowerCase() : p.substring(0, eq).toLowerCase();
      final val = eq < 0 ? '' : _unquote(p.substring(eq + 1));
      switch (k) {
        case 'name' || 'nm':
          v.name = val;
        case 'clef':
          kf.clef = _clefName(val);
        case 'octave':
          v.octave = int.tryParse(val) ?? v.octave;
        case 'transpose':
          v.transpose = int.tryParse(val) ?? v.transpose;
        default:
          final c = eq < 0 ? _clefName(k, strict: true) : null;
          if (c != null) kf.clef = c;
      }
    }
    if (kf.clef != null) _setClef(v, kf.clef!);
  }

  static String _unquote(String s) {
    final t = s.trim();
    if (t.length >= 2 && t.startsWith('"') && t.endsWith('"')) return t.substring(1, t.length - 1);
    return t;
  }

  static List<String> _tokens(String s) {
    final out = <String>[];
    final re = RegExp(r'(\S+=)?"[^"]*"|\S+');
    for (final m in re.allMatches(s)) {
      out.add(m[0]!);
    }
    return out;
  }

  static TimeSignature? _parseMeter(String v) {
    final t = v.trim();
    if (t == 'C') return TimeSignature.common;
    if (t == 'C|') return const TimeSignature(2, 2);
    if (t.isEmpty || t.toLowerCase() == 'none') return null;
    final m = RegExp(r'^\(?([\d+\s]+)\)?\s*/\s*(\d+)').firstMatch(t);
    if (m == null) return TimeSignature.common;
    final beats = m[1]!.split('+').map((x) => int.tryParse(x.trim()) ?? 0).fold(0, (a, b) => a + b);
    final type = int.parse(m[2]!);
    return beats > 0 && type > 0 ? TimeSignature(beats, type) : TimeSignature.common;
  }

  static Frac? _parseFrac(String v) {
    final m = RegExp(r'^\s*(\d+)\s*(?:/\s*(\d+))?').firstMatch(v);
    if (m == null) return null;
    final den = int.tryParse(m[2] ?? '1') ?? 1;
    return den == 0 ? null : Frac(int.parse(m[1]!), den);
  }

  DraftDirection? _tempo(String v, int bar, Frac pos, Frac unit) {
    final texts = [for (final m in RegExp(r'"([^"]*)"').allMatches(v)) m[1]!.trim()];
    final rest = v.replaceAll(RegExp(r'"[^"]*"'), ' ').trim();
    double? bpm;
    var beat = Frac(1, 4);
    final m = RegExp(r'((?:\d+\s*/\s*\d+\s*)+)=\s*(\d+(?:\.\d+)?)').firstMatch(rest);
    if (m != null) {
      var sum = Frac.zero;
      for (final f in RegExp(r'(\d+)\s*/\s*(\d+)').allMatches(m[1]!)) {
        sum = sum + Frac(int.parse(f[1]!), int.parse(f[2]!));
      }
      if (sum.isPositive) beat = sum;
      bpm = double.parse(m[2]!);
    } else {
      final n = RegExp(r'^(?:C\s*=\s*)?(\d+(?:\.\d+)?)$').firstMatch(rest);
      if (n != null) {
        bpm = double.parse(n[1]!);
        beat = unit;
      }
    }
    final text = texts.where((t) => t.isNotEmpty).join(' ');
    if (bpm == null && text.isEmpty) return null;
    final quarters = beat.scale(4);
    var unitDur = exactNotated(quarters);
    if (unitDur == null && bpm != null) {
      bpm = bpm * quarters.toDouble();
      unitDur = const NotatedDuration(NoteValue.quarter);
    }
    return DraftDirection(
      bar,
      pos,
      bpm == null ? DirectionKind.text : DirectionKind.tempoMark,
      text: text.isEmpty ? null : text,
      bpm: bpm,
      beatUnit: bpm == null ? null : unitDur,
    );
  }

  static Clef? _clefName(String s, {bool strict = false}) {
    if (strict && !RegExp(r'^[a-z]{3,}[\d\-+]*$', caseSensitive: false).hasMatch(s)) return null;
    switch (s.toLowerCase()) {
      case 'treble' || 'g' || 'g2':
        return Clef.treble;
      case 'bass' || 'f' || 'f4':
        return Clef.bass;
      case 'alto' || 'c' || 'c3' || 'alto3':
        return Clef.alto;
      case 'tenor' || 'c4' || 'alto4':
        return Clef.tenor;
      case 'alto1' || 'c1' || 'soprano':
        return const Clef(ClefSign.c, 1);
      case 'alto2' || 'c2' || 'mezzosoprano':
        return const Clef(ClefSign.c, 2);
      case 'treble-8' || 'treble8vb' || 'g-8':
        return Clef.treble8vb;
      case 'treble+8' || 'g+8':
        return const Clef(ClefSign.g, 2, 1);
      case 'bass-8' || 'f-8':
        return const Clef(ClefSign.f, 4, -1);
      case 'bass+8' || 'f+8':
        return const Clef(ClefSign.f, 4, 1);
      case 'bass3' || 'baritone' || 'f3':
        return const Clef(ClefSign.f, 3);
      case 'perc' || 'percussion' || 'drum':
        return const Clef(ClefSign.percussion, 3);
      case 'none':
        return strict ? null : Clef.treble;
    }
    return null;
  }

  static const _majorFifths = {
    'C': 0, 'G': 1, 'D': 2, 'A': 3, 'E': 4, 'B': 5, 'F#': 6, 'C#': 7, //
    'F': -1, 'Bb': -2, 'Eb': -3, 'Ab': -4, 'Db': -5, 'Gb': -6, 'Cb': -7,
    'G#': 8, 'D#': 9, 'A#': 10, 'E#': 11, 'B#': 12, 'Fb': -8,
  };

  _KeyField _parseKey(String v) {
    final out = _KeyField();
    final toks = _tokens(v);
    var i = 0;
    if (toks.isNotEmpty) {
      final t0 = toks[0];
      final hp = RegExp(r'^H[Pp]$').firstMatch(t0);
      final m = RegExp(r'^([A-Ga-g])([#b]?)(.*)$').firstMatch(t0);
      if (t0.toLowerCase() == 'none') {
        out.key = _Key.of(KeySignature.cMajor);
        i = 1;
      } else if (hp != null) {
        out.key = _Key.of(KeySignature(t0 == 'Hp' ? 2 : 0));
        i = 1;
      } else if (m != null && !t0.contains('=') && _clefName(t0, strict: true) == null) {
        var modeText = m[3]!.toLowerCase();
        i = 1;
        if (modeText.isEmpty &&
            toks.length > 1 &&
            RegExp(r'^[a-zA-Z]{3,}$').hasMatch(toks[1]) &&
            _modeOffset(toks[1].toLowerCase()) != null) {
          modeText = toks[1].toLowerCase();
          i = 2;
        }
        final offset = _modeOffset(modeText) ?? 0;
        final tonic = m[1]!.toUpperCase() + m[2]!;
        final fifths = ((_majorFifths[tonic] ?? 0) + offset).clamp(-7, 7);
        final minor = modeText == 'm' || modeText.startsWith('min') || modeText.startsWith('aeo');
        out.key = _Key.of(KeySignature(fifths, minor ? KeyMode.minor : KeyMode.major));
      }
    }
    var explicitOnly = false;
    final mods = <Step, int>{};
    for (; i < toks.length; i++) {
      final t = toks[i];
      final acc = RegExp(r'^(\^\^|\^|__|_|=)([A-Ga-g])$').firstMatch(t);
      if (t.toLowerCase() == 'exp') {
        explicitOnly = true;
      } else if (acc != null) {
        mods[Step.parse(acc[2]!)] = switch (acc[1]) {
          '^^' => 2,
          '^' => 1,
          '__' => -2,
          '_' => -1,
          _ => 0,
        };
      } else if (t.contains('=')) {
        final eq = t.indexOf('=');
        final k = t.substring(0, eq).toLowerCase();
        final val = _unquote(t.substring(eq + 1));
        if (k == 'clef') out.clef = _clefName(val) ?? out.clef;
        if (k == 'octave') out.octave = int.tryParse(val);
        if (k == 'transpose') out.transpose = int.tryParse(val);
        if (k == 'stafflines') out.lines = int.tryParse(val);
      } else {
        out.clef = _clefName(t, strict: true) ?? out.clef;
      }
    }
    if (mods.isNotEmpty || explicitOnly) {
      final base = out.key ?? key;
      final acc = explicitOnly ? {for (final s in Step.values) s: 0} : {...base.acc};
      acc.addAll(mods);
      out.key = _Key(base.sig, acc);
    }
    return out;
  }

  /// Measure ranges for the header play order, intro (unlabelled music
  /// before the first label) first.
  List<(int, int)> _partRanges() {
    final bars = voices.values.map((v) => v.bar).fold(0, (a, b) => a > b ? a : b);
    final starts = {for (final l in labels) '${l.$1}@${l.$2}': l}.values.toList()..sort((a, b) => a.$2 - b.$2);
    final byLabel = <String, List<(int, int)>>{};
    for (var k = 0; k < starts.length; k++) {
      final end = (k + 1 < starts.length ? starts[k + 1].$2 : bars) - 1;
      if (end >= starts[k].$2) byLabel.putIfAbsent(starts[k].$1, () => []).add((starts[k].$2, end));
    }
    return [
      if (starts.first.$2 > 0) (0, starts.first.$2 - 1),
      for (final label in expandPartOrder(partOrder!)) ...?byLabel[label],
    ];
  }

  static int? _modeOffset(String m) {
    if (m.isEmpty) return 0;
    if (m == 'm') return -3;
    final p = m.length >= 3 ? m.substring(0, 3) : m;
    return switch (p) {
      'maj' || 'ion' => 0,
      'min' || 'aeo' => -3,
      'mix' => -1,
      'dor' => -2,
      'phr' => -4,
      'lyd' => 1,
      'loc' => -5,
      _ => null,
    };
  }

  // Music body.

  void _music(String line) {
    _lyricVoice = _current;
    _lyricLineStart = _current.items.length;
    _lyricVerse = 0;
    var v = _current;
    var i = 0;
    while (i < line.length) {
      v = _current;
      final c = line[i];
      switch (c) {
        case ' ' || '\t':
          _beamBreak(v);
          i++;
        case '`' || '\\' || 'y':
          i++;
        case '%':
          return;
        case '"':
          final end = line.indexOf('"', i + 1);
          final text = end < 0 ? line.substring(i + 1) : line.substring(i + 1, end);
          _annotation(v, text);
          i = end < 0 ? line.length : end + 1;
        case '!':
          final end = line.indexOf('!', i + 1);
          if (end < 0) {
            i++;
          } else {
            v.pending.add(line.substring(i + 1, end));
            i = end + 1;
          }
        case '+':
          final end = line.indexOf('+', i + 1);
          if (end > i + 1 && !line.substring(i + 1, end).contains(' ')) {
            v.pending.add(line.substring(i + 1, end));
            i = end + 1;
          } else {
            i++;
          }
        case '.':
          if (i + 1 < line.length && line[i + 1] == '|') {
            i = _bar(v, line, i + 1);
          } else if (i + 1 < line.length && line[i + 1] == '(') {
            i += 2;
          } else {
            v.pending.add('staccato');
            i++;
          }
        case '{':
          i = _graces(v, line, i + 1);
        case '(':
          if (i + 1 < line.length && RegExp(r'\d').hasMatch(line[i + 1])) {
            i = _tuplet(v, line, i + 1);
          } else {
            i++;
          }
        case ')':
          i++;
        case '[':
          final field = RegExp(r'^\[([A-Za-z]):([^\]]*)\]').firstMatch(line.substring(i));
          if (field != null) {
            _field(field[1]!, field[2]!.trim());
            i += field[0]!.length;
          } else if (i + 1 < line.length && RegExp(r'\d').hasMatch(line[i + 1])) {
            i = _voltaDigits(v, line, i + 1, closeOnly: false);
          } else if (i + 1 < line.length && line[i + 1] == '|') {
            i = _bar(v, line, i);
          } else {
            i = _chord(v, line, i + 1);
          }
        case '|' || ':':
          i = _bar(v, line, i);
        case ']':
          i++;
        case '&':
          _overlay(v);
          i++;
        case '-':
          final hs = v.lastHeads;
          if (hs != null) {
            for (final h in hs) {
              h.tieStart = true;
            }
          }
          i++;
        case 'z' || 'x':
          i = _rest(v, line, i + 1, hidden: c == 'x');
        case 'Z' || 'X':
          i = _measureRest(v, line, i + 1, hidden: c == 'X');
        default:
          if (RegExp(r'[A-Ga-g\^_=]').hasMatch(c)) {
            i = _note(v, line, i);
          } else if (user.containsKey(c)) {
            v.pending.add(user[c]!);
            i++;
          } else if ('~HLMOPSTuv'.contains(c)) {
            final deco = switch (c) {
              '~' => 'roll',
              'H' => 'fermata',
              'L' => 'accent',
              'M' => 'lowermordent',
              'O' => 'coda',
              'P' => 'uppermordent',
              'S' => 'segno',
              'T' => 'trill',
              _ => '',
            };
            if (deco.isNotEmpty) v.pending.add(deco);
            i++;
          } else {
            i++;
          }
      }
    }
  }

  void _annotation(_Voice v, String text) {
    if (text.isEmpty) return;
    final p = text[0];
    if (!'^_<>@'.contains(p)) return;
    final body = text.substring(1).trim();
    if (body.isEmpty) return;
    if (repeatWord(body) != null) {
      v.pending.add(body);
    } else {
      v.directions.add(DraftDirection(v.bar, v.pos, DirectionKind.text, text: body));
    }
  }

  void _beamBreak(_Voice v) {
    final g = v.beamGroup;
    if (g.length >= 2) {
      for (var k = 0; k < g.length; k++) {
        g[k].beam = k == 0
            ? BeamRole.begin
            : k == g.length - 1
            ? BeamRole.end
            : BeamRole.middle;
      }
    }
    v.beamGroup = [];
  }

  ({List<(Spelling, bool, int?)> heads, Frac mult, int end})? _parseNote(
    _Voice v,
    String line,
    int i, {
    bool updateAcc = true,
  }) {
    var alter = 0;
    var explicit = false;
    if (line.startsWith('^^', i)) {
      alter = 2;
      explicit = true;
      i += 2;
    } else if (line.startsWith('__', i)) {
      alter = -2;
      explicit = true;
      i += 2;
    } else if (i < line.length && (line[i] == '^' || line[i] == '_' || line[i] == '=')) {
      alter = line[i] == '^'
          ? 1
          : line[i] == '_'
          ? -1
          : 0;
      explicit = true;
      i++;
      if (i < line.length && line[i] == '/') {
        i++;
        while (i < line.length && RegExp(r'\d').hasMatch(line[i])) {
          i++;
        }
      }
    }
    if (i >= line.length || !RegExp('[A-Ga-g]').hasMatch(line[i])) return null;
    final letter = line[i];
    i++;
    var octave = letter == letter.toUpperCase() ? 4 : 5;
    while (i < line.length && (line[i] == ',' || line[i] == "'")) {
      octave += line[i] == ',' ? -1 : 1;
      i++;
    }
    octave += v.octave;
    final step = Step.parse(letter);
    if (explicit) {
      if (updateAcc) v.barAcc[(step, octave)] = alter;
    } else {
      alter = v.barAcc[(step, octave)] ?? v.key.acc[step] ?? 0;
    }
    final (mult, j) = _length(line, i);
    i = j;
    var tie = false;
    if (i < line.length && line[i] == '-') {
      tie = true;
      i++;
    }
    return (heads: [(Spelling(step, octave, alter), tie, null)], mult: mult, end: i);
  }

  static (Frac, int) _length(String line, int i) {
    var j = i;
    while (j < line.length && RegExp(r'\d').hasMatch(line[j])) {
      j++;
    }
    var num = j > i ? int.parse(line.substring(i, j)) : 1;
    var den = 1;
    while (j < line.length && line[j] == '/') {
      j++;
      final k = j;
      while (j < line.length && RegExp(r'\d').hasMatch(line[j])) {
        j++;
      }
      den *= j > k ? int.parse(line.substring(k, j)) : 2;
    }
    if (num == 0) num = 1;
    return (Frac(num, den), j);
  }

  (Frac, Frac?, int) _broken(String line, int i) {
    var j = i;
    while (j < line.length && line[j] == ' ') {
      j++;
    }
    if (j >= line.length || (line[j] != '>' && line[j] != '<')) return (Frac.one, null, i);
    final c = line[j];
    var n = 0;
    while (j < line.length && line[j] == c) {
      n++;
      j++;
    }
    final small = Frac(1, 1 << n);
    final big = Frac(2) - small;
    return c == '>' ? (big, small, j) : (small, big, j);
  }

  int _note(_Voice v, String line, int i) {
    final p = _parseNote(v, line, i);
    if (p == null) return i + 1;
    final (factor, next, j) = _broken(line, p.end);
    _emit(v, [for (final h in p.heads) DraftHead(h.$1, tieStart: h.$2)], p.mult, factor, next);
    return j;
  }

  int _chord(_Voice v, String line, int i) {
    final heads = <DraftHead>[];
    Frac? first;
    final local = <String>[];
    while (i < line.length && line[i] != ']') {
      final c = line[i];
      if (c == '!') {
        final end = line.indexOf('!', i + 1);
        if (end < 0) {
          i++;
          continue;
        }
        local.add(line.substring(i + 1, end));
        i = end + 1;
        continue;
      }
      if (c == '"') {
        final end = line.indexOf('"', i + 1);
        i = end < 0 ? line.length : end + 1;
        continue;
      }
      if (c == '.') {
        v.pending.add('staccato');
        i++;
        continue;
      }
      if (RegExp(r'[A-Ga-g\^_=]').hasMatch(c)) {
        final p = _parseNote(v, line, i);
        if (p == null) {
          i++;
          continue;
        }
        first ??= p.mult;
        int? finger;
        for (final dname in local) {
          final f = int.tryParse(dname);
          if (f != null && f >= 0 && f <= 5) {
            finger = f;
          } else {
            v.pending.add(dname);
          }
        }
        local.clear();
        heads.add(DraftHead(p.heads.first.$1, tieStart: p.heads.first.$2, finger: finger));
        i = p.end;
        continue;
      }
      i++;
    }
    if (i < line.length) i++;
    final (outer, j) = _length(line, i);
    i = j;
    if (i < line.length && line[i] == '-') {
      for (final h in heads) {
        h.tieStart = true;
      }
      i++;
    }
    if (heads.isEmpty) return i;
    final (factor, next, k) = _broken(line, i);
    _emit(v, heads, (first ?? Frac.one) * outer, factor, next);
    return k;
  }

  int _rest(_Voice v, String line, int i, {required bool hidden}) {
    final (mult, j) = _length(line, i);
    final (factor, next, k) = _broken(line, j);
    _emit(v, const [], mult, factor, next, hidden: hidden);
    return k;
  }

  int _measureRest(_Voice v, String line, int i, {required bool hidden}) {
    var j = i;
    while (j < line.length && RegExp(r'\d').hasMatch(line[j])) {
      j++;
    }
    final count = j > i ? int.parse(line.substring(i, j)) : 1;
    final m = v.meter;
    final len = m == null ? Frac(4) : Frac(m.beats * 4, m.beatType);
    for (var k = 0; k < count; k++) {
      if (k > 0) _closeBar(v);
      _beamBreak(v);
      final e = DraftElement(
        measure: v.bar,
        offset: v.pos,
        length: len,
        notated: const NotatedDuration(NoteValue.whole),
        voice: 1,
        wholeMeasure: true,
        hidden: hidden,
        beam: BeamRole.none,
      );
      v.items.add((v.overlay, e));
      _applyDecorations(v, e, v.pending.toList());
      v.pending.clear();
      v.pos = v.pos + len;
      v.barHasContent = true;
      _noteLen(v);
    }
    v.lastHeads = null;
    return j;
  }

  int _graces(_Voice v, String line, int i) {
    final end = line.indexOf('}', i);
    final stop = end < 0 ? line.length : end;
    var k = i;
    final slash = k < stop && line[k] == '/';
    if (slash) k++;
    while (k < stop) {
      final c = line[k];
      if (RegExp(r'[A-Ga-g\^_=]').hasMatch(c)) {
        final p = _parseNote(v, line, k, updateAcc: false);
        if (p == null) {
          k++;
          continue;
        }
        final q = v.unit.scale(4) * p.mult;
        final notated = exactNotated(q) ?? splitQuarters(q).firstOrNull ?? const NotatedDuration(NoteValue.eighth);
        v.items.add((
          v.overlay,
          DraftElement(
            measure: v.bar,
            offset: v.pos,
            length: Frac.zero,
            notated: notated,
            heads: [DraftHead(p.heads.first.$1)],
            voice: 1,
            grace: true,
            graceSlash: slash,
            beam: BeamRole.none,
          ),
        ));
        v.barHasContent = true;
        k = p.end;
      } else {
        k++;
      }
    }
    return end < 0 ? line.length : end + 1;
  }

  int _tuplet(_Voice v, String line, int i) {
    final m = RegExp(r'^(\d+)(?::(\d*))?(?::(\d*))?').firstMatch(line.substring(i))!;
    final p = int.parse(m[1]!);
    var q = int.tryParse(m[2] ?? '');
    final r = int.tryParse(m[3] ?? '') ?? p;
    final compound = v.meter?.isCompound ?? false;
    q ??= switch (p) {
      2 => 3,
      3 => 2,
      4 => 3,
      6 => 2,
      8 => 3,
      _ => compound ? 3 : 2,
    };
    if (p > 0 && q > 0 && p != q) {
      v.tupletLeft = r;
      v.tupletRatio = TupletRatio(p, q);
      v.tupletKey = Object();
    }
    return i + m[0]!.length;
  }

  void _overlay(_Voice v) {
    _beamBreak(v);
    v.overlay++;
    v.pos = Frac.zero;
    v.lastHeads = null;
  }

  void _noteLen(_Voice v) {
    final cur = v.barLen[v.bar] ?? Frac.zero;
    if (v.pos > cur) v.barLen[v.bar] = v.pos;
  }

  void _emit(_Voice v, List<DraftHead> heads, Frac mult, Frac factor, Frac? next, {bool hidden = false}) {
    var nominal = v.unit.scale(4) * mult * factor;
    if (v.brokenNext != null) {
      nominal = nominal * v.brokenNext!;
      v.brokenNext = null;
    }
    v.brokenNext = next;
    TupletRatio? ratio;
    Object? tkey;
    if (v.tupletLeft > 0) {
      ratio = v.tupletRatio;
      tkey = v.tupletKey;
      v.tupletLeft--;
    }
    final actual = ratio == null ? nominal : nominal.scale(ratio.normal, ratio.actual);
    final exact = exactNotated(nominal);
    final pieces = exact != null ? [exact] : splitQuarters(nominal);
    final decos = v.pending.toList();
    v.pending.clear();
    final rest = heads.isEmpty;
    if (rest || pieces.length > 1) _beamBreak(v);

    List<DraftHead> current = heads;
    final ties = [for (final h in heads) h.tieStart];
    DraftElement? first;
    for (var k = 0; k < pieces.length; k++) {
      final last = k == pieces.length - 1;
      final pq = notatedQuarters(pieces[k]);
      final len = ratio == null ? pq : pq.scale(ratio.normal, ratio.actual);
      if (k > 0) {
        current = [for (final h in heads) DraftHead(h.spelling)];
      }
      for (var h = 0; h < current.length; h++) {
        current[h].tieStart = last ? ties[h] : true;
      }
      final e = DraftElement(
        measure: v.bar,
        offset: v.pos,
        length: len,
        notated: NotatedDuration(pieces[k].value, dots: pieces[k].dots, tuplet: ratio),
        heads: current,
        voice: 1,
        tuplet: ratio,
        tupletKey: tkey,
        hidden: rest && hidden,
        beam: BeamRole.none,
      );
      first ??= e;
      v.items.add((v.overlay, e));
      v.pos = v.pos + len;
    }
    if (pieces.isEmpty) v.pos = v.pos + actual;
    v.barHasContent = true;
    _noteLen(v);
    v.lastHeads = rest ? null : current;
    if (first != null) {
      _applyDecorations(v, first, decos, startOffset: first.offset);
      if (!rest && pieces.length == 1 && pieces.first.value.beams > 0) {
        v.beamGroup.add(first);
      } else {
        _beamBreak(v);
      }
    }
  }

  void _applyDecorations(_Voice v, DraftElement e, List<String> decos, {Frac? startOffset}) {
    final at = startOffset ?? e.offset;
    var fingerHead = 0;
    for (final raw in decos) {
      final name = raw.trim();
      final low = name.toLowerCase();
      final finger = int.tryParse(name);
      if (finger != null && finger >= 0 && finger <= 5) {
        if (e.heads.isNotEmpty) {
          e.heads[fingerHead.clamp(0, e.heads.length - 1)].finger = finger;
          fingerHead++;
        }
        continue;
      }
      if (_levelsDyn.contains(low)) {
        v.directions.add(DraftDirection(e.measure, at, DirectionKind.dynamic, text: low));
        continue;
      }
      switch (low) {
        case 'trill' || 'tr':
          e.ornament ??= Ornament.trill;
        case 'mordent' || 'lowermordent':
          e.ornament ??= Ornament.mordent;
        case 'uppermordent' || 'pralltriller':
          e.ornament ??= Ornament.invertedMordent;
        case 'turn' || 'roll':
          e.ornament ??= Ornament.turn;
        case 'invertedturn' || 'invertedturnx' || 'turnx':
          e.ornament ??= Ornament.invertedTurn;
        case 'fermata' || 'invertedfermata':
          e.articulations.add(Articulation.fermata);
        case 'accent' || '>' || 'emphasis':
          e.articulations.add(Articulation.accent);
        case 'tenuto':
          e.articulations.add(Articulation.tenuto);
        case 'staccato':
          e.articulations.add(Articulation.staccato);
        case 'wedge' || 'staccatissimo':
          e.articulations.add(Articulation.staccatissimo);
        case 'marcato' || '^':
          e.articulations.add(Articulation.marcato);
        case 'ped':
          v.directions.add(DraftDirection(e.measure, at, DirectionKind.pedal, pedal: PedalMark.start));
        case 'ped-up' || 'ped-end' || 'pedup':
          v.directions.add(DraftDirection(e.measure, at, DirectionKind.pedal, pedal: PedalMark.stop));
        default:
          _repeatDeco(v, e.measure, name);
      }
    }
  }

  bool _repeatDeco(_Voice v, int bar, String name) {
    final rw = repeatWord(name);
    if (rw == null) return false;
    v.repeats.add(switch (rw) {
      RepeatWord.daCapo => DaCapo(bar),
      RepeatWord.daCapoAlFine => DaCapo(bar, al: JumpTarget.fine),
      RepeatWord.daCapoAlCoda => DaCapo(bar, al: JumpTarget.coda),
      RepeatWord.dalSegno => DalSegno(bar),
      RepeatWord.dalSegnoAlFine => DalSegno(bar, al: JumpTarget.fine),
      RepeatWord.dalSegnoAlCoda => DalSegno(bar, al: JumpTarget.coda),
      RepeatWord.fine => Fine(bar),
      RepeatWord.toCoda => ToCoda(bar),
      RepeatWord.coda => Segno(-1),
      RepeatWord.segno => Segno(bar),
    });
    if (rw == RepeatWord.coda) {
      v.repeats.removeLast();
      v.codaSigns.add(bar);
    }
    return true;
  }

  int _bar(_Voice v, String line, int i) {
    var j = i;
    var before = 0;
    while (j < line.length && line[j] == ':') {
      before++;
      j++;
    }
    var terminator = false;
    var pipe = false;
    if (j < line.length && line[j] == '.') j++;
    if (line.startsWith('[|]', j)) {
      j += 3;
      pipe = true;
    } else if (line.startsWith('[|', j)) {
      j += 2;
      pipe = true;
      terminator = true;
    } else if (j < line.length && line[j] == '|') {
      pipe = true;
      j++;
      if (j < line.length && line[j] == '|') {
        terminator = true;
        j++;
      } else if (j < line.length && line[j] == ']') {
        terminator = true;
        j++;
      }
    }
    var after = 0;
    while (j < line.length && line[j] == ':') {
      after++;
      j++;
    }
    if (!pipe) {
      if (before >= 2) {
        after = before ~/ 2;
        before = before - after;
      } else if (before == 1) {
        return i + 1;
      }
    }
    final endRepeat = before > 0;
    final startRepeat = after > 0;

    final pendingRepeat = <String>[];
    v.pending.removeWhere((p) {
      if (repeatWord(p) != null) {
        pendingRepeat.add(p);
        return true;
      }
      return false;
    });

    int closed;
    if (v.barHasContent) {
      closed = v.bar;
      for (final p in pendingRepeat) {
        _repeatDeco(v, closed, p);
      }
      _closeBar(v);
    } else {
      closed = v.bar - 1;
      for (final p in pendingRepeat) {
        _repeatDeco(v, v.bar, p);
      }
      _beamBreak(v);
    }
    if (endRepeat && closed >= 0) v.repeats.add(RepeatEnd(closed));
    if (endRepeat || terminator || startRepeat) {
      _closeVolta(v, closed, repeatSign: endRepeat || startRepeat);
    }
    if (startRepeat) v.repeats.add(RepeatStart(v.bar));

    if (j < line.length && RegExp(r'\d').hasMatch(line[j])) {
      j = _voltaDigits(v, line, j, closeOnly: false, closedBar: closed);
    }
    return j;
  }

  int _voltaDigits(_Voice v, String line, int i, {required bool closeOnly, int? closedBar}) {
    final m = RegExp(r'^[\d,\-\s]*\d').firstMatch(line.substring(i));
    if (m == null) return i;
    final text = m[0]!;
    if (v.voltaStart != null) {
      final closed = closedBar ?? (v.barHasContent ? v.bar : v.bar - 1);
      _closeVolta(v, closed, repeatSign: true);
    }
    v.voltaStart = v.barHasContent ? v.bar + 1 : v.bar;
    v.voltaPasses = parsePasses(text.replaceAll(' ', ''));
    var j = i + text.length;
    if (j < line.length && line[j] == '.') j++;
    return j;
  }

  void _closeVolta(_Voice v, int closed, {required bool repeatSign}) {
    final start = v.voltaStart;
    if (start == null) return;
    var last = closed < start ? start : closed;
    final prev = v.lastVolta;
    if (!repeatSign && prev != null && prev.$2 + 1 == start) {
      final cap = start + (prev.$2 - prev.$1);
      if (last > cap) last = cap;
    }
    v.repeats.add(Volta(start, last, v.voltaPasses));
    v.lastVolta = (start, last);
    v.voltaStart = null;
  }

  void _closeBar(_Voice v) {
    _beamBreak(v);
    _noteLen(v);
    v.bar++;
    v.pos = Frac.zero;
    v.overlay = 0;
    v.barHasContent = false;
    v.barAcc.clear();
    v.lastHeads = null;
  }

  DraftScore _finish() {
    for (final v in voices.values) {
      for (final p in v.pending.toList()) {
        if (_repeatDeco(v, v.barHasContent ? v.bar : v.bar - 1, p)) v.pending.remove(p);
      }
      if (v.barHasContent) _closeBar(v);
      if (v.voltaStart != null) _closeVolta(v, v.bar - 1, repeatSign: false);
    }
    if (voices.isEmpty) _voice('1');

    final layout = <List<List<String>>>[];
    final listed = <String>{};
    if (scoreSpec != null) {
      List<List<String>>? brace;
      List<String>? paren;
      for (final m in RegExp(r'[{}()\[\]|*]|[^\s{}()\[\]|*]+').allMatches(scoreSpec!)) {
        final t = m[0]!;
        switch (t) {
          case '{':
            brace = [];
          case '}':
            if (brace != null && brace.isNotEmpty) layout.add(brace);
            brace = null;
          case '(':
            paren = [];
          case ')':
            if (paren != null && paren.isNotEmpty) {
              if (brace != null) {
                brace.add(paren);
              } else {
                layout.add([paren]);
              }
            }
            paren = null;
          case '[' || ']' || '|' || '*':
            break;
          default:
            if (!voices.containsKey(t)) continue;
            listed.add(t);
            if (paren != null) {
              paren.add(t);
            } else if (brace != null) {
              brace.add([t]);
            } else {
              layout.add([
                [t],
              ]);
            }
        }
      }
    }
    for (final id in voiceOrder) {
      if (listed.contains(id)) continue;
      final v = voices[id]!;
      if (scoreSpec != null && v.items.isEmpty) continue;
      layout.add([
        [id],
      ]);
    }
    if (layout.isEmpty) {
      layout.add([
        [voiceOrder.first],
      ]);
    }

    _Voice? primary;
    for (final part in layout) {
      for (final staff in part) {
        for (final id in staff) {
          if (primary == null && voices[id]!.items.isNotEmpty) primary = voices[id];
        }
      }
    }
    primary ??= voices[layout.first.first.first]!;

    d.meta = ScoreMeta(
      title: title.isEmpty && name != null ? baseName(name!) : title,
      composer: composer,
      source: SourceFormat.abc,
      sourceName: name,
    );
    d.measure(0)
      ..time = meter
      ..key = key.sig;
    for (final e in primary.meterAt.entries) {
      if (e.value != null) d.measure(e.key).time = e.value;
    }
    for (final e in primary.keyAt.entries) {
      d.measure(e.key).key = e.value;
    }
    d.repeats.addAll(primary.repeats);
    d.codaSigns.addAll(primary.codaSigns);
    if (partOrder != null && labels.isNotEmpty) d.playRanges = _partRanges();

    var pn = 0;
    for (final part in layout) {
      final firstVoice = voices[part.first.first]!;
      final dp = DraftPart(
        'P${++pn}',
        firstVoice.name ?? (layout.length == 1 && title.isNotEmpty ? title : firstVoice.id),
      );
      dp.transpose = firstVoice.transpose;
      dp.program = firstVoice.program ?? _defaultProgram;
      d.parts.add(dp);
      for (var si = 0; si < part.length; si++) {
        final st = dp.staff(si);
        final ids = part[si];
        st.clef = voices[ids.first]!.clef ?? Clef.treble;
        st.lines = voices[ids.first]!.lines ?? 5;
        for (var vi = 0; vi < ids.length; vi++) {
          final v = voices[ids[vi]]!;
          for (final (overlay, e) in v.items) {
            e.voice = vi + 1 + overlay * ids.length;
            st.elements.add(e);
          }
          st.directions.addAll(v.directions);
          if (vi == 0) {
            st.clefs.addAll(v.clefs);
          }
        }
      }
    }
    if (headerTempo != null) {
      d.parts.first.staff(0).directions.add(headerTempo!);
    }
    for (final v in voices.values) {
      for (final e in v.barLen.entries) {
        d.measure(e.key);
      }
    }
    return d;
  }
}

/// Expands an ABC play order such as `AABA`, `A2B`, `(AB)2C` or `A.B.A`
/// into part labels.
List<String> expandPartOrder(String spec) {
  var i = 0;
  int count() {
    final start = i;
    while (i < spec.length && RegExp(r'\d').hasMatch(spec[i])) {
      i++;
    }
    return i > start ? int.parse(spec.substring(start, i)) : 1;
  }

  List<String> group() {
    final out = <String>[];
    while (i < spec.length) {
      final c = spec[i];
      if (c == ')') return out;
      if (c == '(') {
        i++;
        final inner = group();
        if (i < spec.length) i++;
        final n = count();
        for (var k = 0; k < n; k++) {
          out.addAll(inner);
        }
      } else if (RegExp('[A-Za-z]').hasMatch(c)) {
        i++;
        final n = count();
        for (var k = 0; k < n; k++) {
          out.add(c);
        }
      } else {
        i++;
      }
    }
    return out;
  }

  final out = <String>[];
  while (i < spec.length) {
    out.addAll(group());
    if (i < spec.length) i++;
  }
  return out;
}

sealed class _WordToken {}

class _Syllable extends _WordToken {
  _Syllable(this.text, this.syllabic);
  final String text;
  final Syllabic syllabic;
}

class _Skip extends _WordToken {}

class _Hold extends _WordToken {}

class _Bar extends _WordToken {}

/// Splits an ABC 2.1 `w:` line: `-` between syllables, `_` holds, `*` skips, `~` joins words, `|` ends the bar.
List<_WordToken> _syllables(String line) {
  final out = <_WordToken>[];
  final buf = StringBuffer();
  var inWord = false;
  void flush({required bool hyphen}) {
    if (buf.isEmpty) return;
    final syllabic = hyphen
        ? (inWord ? Syllabic.middle : Syllabic.begin)
        : (inWord ? Syllabic.end : Syllabic.single);
    out.add(_Syllable(buf.toString(), syllabic));
    buf.clear();
    inWord = hyphen;
  }

  for (var i = 0; i < line.length; i++) {
    final c = line[i];
    switch (c) {
      case '\\' when i + 1 < line.length:
        buf.write(line[++i]);
      case ' ' || '\t':
        flush(hyphen: false);
      case '-':
        if (buf.isEmpty) {
          out.add(_Skip());
        } else {
          flush(hyphen: true);
        }
      case '_':
        flush(hyphen: false);
        out.add(_Hold());
      case '*':
        flush(hyphen: false);
        out.add(_Skip());
      case '|':
        flush(hyphen: false);
        out.add(_Bar());
      case '~':
        buf.write(' ');
      default:
        buf.write(c);
    }
  }
  flush(hyphen: false);
  return out;
}
