import 'dart:typed_data';

import 'package:score_model/score_model.dart';
import 'package:xml/xml.dart';

import 'draft.dart';
import 'frac.dart';
import 'importer.dart';
import 'musicxml_importer.dart' show parsePasses;
import 'performance_deriver.dart';
import 'roadmap.dart';
import 'xml_util.dart';

class _OpenTuplet {
  _OpenTuplet(this.ratio, this.outer);
  final TupletRatio ratio;

  /// Ratio of the enclosing tuplets, as actual:normal.
  final TupletRatio outer;
  final key = Object();

  TupletRatio get total => TupletRatio(ratio.actual * outer.actual, ratio.normal * outer.normal);
}

class _Marker {
  _Marker(this.measure, this.label, this.subtype, this.right);
  final int measure;
  final String label;
  final String subtype;
  final bool right;
}

class _Span {
  _Span(this.staff, this.from, this.to, this.shift, {this.end});
  final DraftStaff staff;
  final Frac from;
  final Frac? to;
  final int shift;

  /// End as (measure, offset) when it lies in a measure not read yet.
  final (int, Frac)? end;
}

/// What the staves of one file share: measure layout, roadmap, cross-staff
/// references by element id.
class _Context {
  _Context(this.d, this.division);
  final DraftScore d;
  final int division;
  final measureStarts = <Frac>[Frac.zero];
  final measureEids = <String, int>{};
  final sectionStarts = <int>{};
  final irregular = <int>{};
  final noOffset = <int, int>{};
  final markers = <_Marker>[];
  final jumps = <RoadJump>[];
  final repeatStarts = <int>{};
  final repeatEnds = <int, int>{};
  final voltas = <Volta>[];
  final hooklessVoltas = <int>{};
  final headsByEid = <String, DraftHead>{};
  final tieStarts = <String, String?>{};
  final ottavas = <_Span>[];
  final trills = <(DraftStaff, Frac)>[];
  var measureCount = 0;

  Frac start(int mi) {
    while (measureStarts.length <= mi) {
      measureStarts.add(measureStarts.last + nominal(measureStarts.length - 1));
    }
    return measureStarts[mi];
  }

  Frac nominal(int mi) {
    var ts = TimeSignature.common;
    for (var i = 0; i <= mi && i < d.measures.length; i++) {
      ts = d.measures[i].time ?? ts;
    }
    return d.measures.length > mi && d.measures[mi].length != null
        ? d.measures[mi].length!
        : Frac(ts.beats * 4, ts.beatType);
  }

  /// Measure and offset of an absolute position in quarters.
  (int, Frac) locate(Frac at) {
    start(measureCount);
    var mi = 0;
    while (mi + 1 < measureCount && measureStarts[mi + 1] <= at) {
      mi++;
    }
    return (mi, at - measureStarts[mi]);
  }
}

/// MuseScore files, `.mscz` (zipped) or `.mscx`: versions 3 and 4, the newer
/// 4.x layout with a spanner map, and the older 2.x layout.
class MuseScoreImporter implements ScoreImporter {
  @override
  bool canRead(Uint8List bytes, String name) {
    final ext = extensionOf(name);
    final zip = openZip(bytes);
    if (zip != null) return zip.files.any((f) => f.name.toLowerCase().endsWith('.mscx'));
    final head = headText(bytes);
    if (head.contains('<museScore')) return true;
    if (head.contains('<score-partwise') || head.contains('<score-timewise')) return false;
    return ext == 'mscx' || ext == 'mscz';
  }

  @override
  Score read(Uint8List bytes, {String? name}) {
    String text;
    final zip = openZip(bytes);
    if (zip != null) {
      final roots = containerRootFiles(zip).where((r) => r.toLowerCase().endsWith('.mscx')).toList();
      var file = roots.isEmpty ? null : findFile(zip, roots.first);
      file ??= zip.files.where((f) => f.isFile && f.name.toLowerCase().endsWith('.mscx')).firstOrNull;
      if (file == null) throw ImportException('No MuseScore document inside the archive');
      text = decodeText(file.content);
    } else {
      text = decodeText(bytes);
    }
    final root = parseXml(text).rootElement;
    if (root.tag != 'museScore') throw ImportException('Not a MuseScore file');
    final score = root.child('Score') ?? root;

    final d = DraftScore();
    d.autoBeam = true;
    final ctx = _Context(d, score.intOf('Division') ?? 480);
    var title = '', composer = '', arranger = '', copyright = '';
    for (final m in score.kids('metaTag')) {
      final v = m.innerText.trim();
      switch (m.attr('name')) {
        case 'workTitle':
          title = v;
        case 'composer':
          composer = v;
        case 'arranger':
          arranger = v;
        case 'copyright':
          copyright = v;
      }
    }

    final staffOwner = <int, (DraftPart, int)>{};
    final staffOrder = <(DraftPart, int)>[];
    final transposes = <DraftPart, int>{};
    final keysByPart = <DraftPart, List<KeySignature?>>{};
    final drums = <DraftPart, Map<int, int>?>{};
    var nextGlobal = 1;
    for (final p in score.kids('Part')) {
      final inst = p.child('Instrument');
      final dp = DraftPart(
        'P${d.parts.length + 1}',
        p.txt('trackName') ?? inst?.txt('longName') ?? inst?.txt('trackName') ?? 'Part ${d.parts.length + 1}',
      );
      dp.abbreviation = inst?.txt('shortName') ?? '';
      dp.transpose = inst?.intOf('transposeChromatic') ?? 0;
      final prog = inst?.child('Channel')?.child('program')?.intAttr('value');
      if (prog != null) dp.program = prog.clamp(0, 127);
      d.parts.add(dp);
      transposes[dp] = dp.transpose;
      keysByPart[dp] = [];
      var percussion = inst?.txt('useDrumset') == '1';
      var local = 0;
      for (final s in p.kids('Staff')) {
        final id = s.intAttr('id') ?? nextGlobal;
        nextGlobal = id + 1;
        staffOwner[id] = (dp, local);
        staffOrder.add((dp, local));
        final st = dp.staff(local);
        final type = s.child('StaffType');
        final lines = type?.intOf('lines');
        if (lines != null) st.lines = lines;
        if (type?.attr('group') == 'percussion') percussion = true;
        String? clefName = s.txt('defaultClef');
        if (clefName == null && inst != null) {
          for (final c in inst.kids('clef')) {
            final n = c.intAttr('staff') ?? 1;
            if (n == local + 1) clefName = c.innerText.trim();
          }
        }
        st.clef = type?.attr('group') == 'percussion' ? const Clef(ClefSign.percussion, 3) : _clef(clefName ?? 'G');
        local++;
      }
      if (local == 0) {
        dp.staff(0);
        staffOrder.add((dp, 0));
      }
      if (percussion) {
        dp.channel = 9;
        drums[dp] = {
          for (final dr in inst?.kids('Drum') ?? const <XmlElement>[])
            if (dr.intAttr('pitch') != null && dr.intOf('line') != null) dr.intAttr('pitch')!: dr.intOf('line')!,
        };
      }
    }

    var first = true;
    for (final s in score.kids('Staff')) {
      final id = s.intAttr('id') ?? 1;
      final owner = staffOwner[id];
      if (owner == null) continue;
      final (dp, local) = owner;
      final reader = _StaffReader(ctx, dp, local, first, keysByPart[dp]!, drums[dp]);
      var mi = 0;
      for (final m in s.childElements) {
        if (m.tag == 'Measure') {
          reader.measure(mi++, m);
        } else if (first && _sectionBreak(m) && mi > 0) {
          ctx.sectionStarts.add(mi);
        }
      }
      if (first) ctx.measureCount = mi;
      first = false;
    }

    for (final e in ctx.tieStarts.entries) {
      final head = ctx.headsByEid[e.key];
      if (head == null) continue;
      head.tieStart = true;
      head.tieTo = ctx.headsByEid[e.value];
    }
    final map = score.child('SpannerMap');
    if (map != null) _spannerMap(ctx, map, staffOrder);
    for (final o in ctx.ottavas) {
      final to = o.to ?? ctx.start(o.end!.$1) + o.end!.$2;
      for (final e in o.staff.elements) {
        final at = ctx.start(e.measure) + e.offset;
        if (at >= o.from && at < to) {
          for (final h in e.heads) {
            h.shift += o.shift;
          }
        }
      }
    }
    for (final (st, at) in ctx.trills) {
      final els = st.elements.where((e) => !e.isRest && !e.grace).toList()
        ..sort((a, b) => (ctx.start(a.measure) + a.offset).compareTo(ctx.start(b.measure) + b.offset));
      for (final e in els) {
        if (ctx.start(e.measure) + e.offset >= at) {
          e.ornament ??= Ornament.trill;
          break;
        }
      }
    }

    if (title.isEmpty) {
      for (final box in score.descendantElements.where((e) => e.name.local == 'VBox')) {
        for (final t in box.kids('Text')) {
          if ((t.txt('style') ?? '').toLowerCase() == 'title') {
            title = _flatText(t.child('text')).trim();
            break;
          }
        }
        if (title.isNotEmpty) break;
      }
    }
    d.meta = ScoreMeta(
      title: title.isEmpty && name != null ? baseName(name) : title,
      composer: composer,
      arranger: arranger,
      copyright: copyright,
      source: SourceFormat.museScore,
      sourceName: name,
    );

    final keyPart = d.parts.firstWhere((p) => transposes[p] == 0, orElse: () => d.parts.first);
    final keys = keysByPart[keyPart] ?? const [];
    for (var i = 0; i < keys.length; i++) {
      if (keys[i] != null) d.measure(i).key = keys[i];
    }
    _numbering(ctx);
    _roadmap(ctx);
    final built = d.build();
    return const PerformanceDeriver().derive(built, sound: d.headSound);
  }

  static bool _sectionBreak(XmlElement e) =>
      e.kids('LayoutBreak').any((b) => (b.txt('subtype') ?? '').toLowerCase() == 'section');

  static void _numbering(_Context ctx) {
    var n = 0;
    for (var mi = 0; mi < ctx.measureCount; mi++) {
      if (ctx.sectionStarts.contains(mi)) n = 0;
      n += ctx.noOffset[mi] ?? 0;
      ctx.d.measure(mi).number = '${n + 1}';
      if (!ctx.irregular.contains(mi)) n++;
    }
  }

  /// Plays the file's own roadmap (labels, sections) and keeps generic
  /// repeat marks alongside for the notation.
  static void _roadmap(_Context ctx) {
    final d = ctx.d;
    d.roadMarkers = [for (final m in ctx.markers) RoadMarker(m.measure, m.label, right: m.right)];
    d.roadJumps = ctx.jumps;
    d.sectionStarts.addAll(ctx.sectionStarts);
    d.hooklessVoltas.addAll(ctx.hooklessVoltas);

    for (final s in ctx.repeatStarts) {
      d.repeats.add(RepeatStart(s));
    }
    for (final e in ctx.repeatEnds.entries) {
      d.repeats.add(RepeatEnd(e.key, times: e.value));
      d.explicitTimes.add(e.key);
    }
    d.repeats.addAll(ctx.voltas);
    final role = <String, String>{};
    for (final j in ctx.jumps) {
      if (j.jumpTo != 'start') role.putIfAbsent(j.jumpTo, () => 'segno');
      if (j.playUntil != 'end' && j.playUntil.isNotEmpty) {
        role.putIfAbsent(j.playUntil, () => j.continueAt.isEmpty ? 'fine' : 'tocoda');
      }
      if (j.continueAt.isNotEmpty) role.putIfAbsent(j.continueAt, () => 'coda');
    }
    for (final m in ctx.markers) {
      final r = _markerRole(m) ?? role[m.label];
      switch (r) {
        case 'segno':
          d.repeats.add(Segno(m.measure));
        case 'coda':
          d.repeats.add(Coda(m.measure));
        case 'tocoda':
          d.repeats.add(ToCoda(m.measure));
        case 'fine':
          d.repeats.add(Fine(m.measure));
      }
    }
    for (final j in ctx.jumps) {
      final until = j.playUntil;
      final untilMarker = ctx.markers.where((m) => m.label == until).firstOrNull;
      final al = until == 'end' || until.isEmpty
          ? JumpTarget.none
          : (untilMarker != null && (_markerRole(untilMarker) ?? role[until]) == 'fine') ||
                (untilMarker == null && until == 'fine')
          ? JumpTarget.fine
          : JumpTarget.coda;
      d.repeats.add(j.jumpTo == 'start' ? DaCapo(j.measure, al: al) : DalSegno(j.measure, al: al));
    }
  }

  static String? _markerRole(_Marker m) {
    final s = m.subtype.toLowerCase();
    if (s.isNotEmpty) {
      if (s.contains('segno')) return 'segno';
      if (s.startsWith('to') || s.startsWith('da')) return 'tocoda';
      if (s.contains('coda')) return 'coda';
      if (s == 'fine') return 'fine';
      return null;
    }
    return switch (m.label.toLowerCase()) {
      'segno' || 'varsegno' => 'segno',
      'codab' || 'varcoda' || 'codetta' => 'coda',
      'coda' => 'tocoda',
      'fine' => 'fine',
      _ => null,
    };
  }

  static void _spannerMap(_Context ctx, XmlElement map, List<(DraftPart, int)> staffOrder) {
    DraftStaff? staffOf(XmlElement e) {
      final track = e.intOf('track') ?? 0;
      final i = track ~/ 4;
      if (i < 0 || i >= staffOrder.length) return null;
      final (p, s) = staffOrder[i];
      return p.staff(s);
    }

    for (final e in map.childElements) {
      final from = _parseFrac(e.txt('startTick'))?.scale(4);
      final len = _parseFrac(e.txt('ticks'))?.scale(4);
      switch (e.tag) {
        case 'Volta':
          final a = ctx.measureEids[e.txt('startElement') ?? ''];
          final b = ctx.measureEids[e.txt('endElement') ?? ''];
          if (a != null) {
            final v = Volta(a, b ?? a, parsePasses(e.txt('endings') ?? '1'));
            ctx.voltas.add(v);
            if ((e.intOf('endHookType') ?? 0) == 0) ctx.hooklessVoltas.add(v.measure);
          }
        case 'Pedal':
          final st = staffOf(e);
          if (st == null || from == null) continue;
          final (m0, o0) = ctx.locate(from);
          st.directions.add(DraftDirection(m0, o0, DirectionKind.pedal, pedal: PedalMark.start));
          if (len != null) {
            final (m1, o1) = ctx.locate(from + len);
            st.directions.add(DraftDirection(m1, o1, DirectionKind.pedal, pedal: PedalMark.stop));
          }
        case 'Ottava':
          final st = staffOf(e);
          if (st == null || from == null || len == null) continue;
          ctx.ottavas.add(_Span(st, from, from + len, _ottavaShift(e.txt('subtype') ?? '8va')));
        case 'Trill':
          final st = staffOf(e);
          if (st != null && from != null) ctx.trills.add((st, from));
      }
    }
  }
}

int _ottavaShift(String subtype) => switch (subtype.trim().toLowerCase()) {
  '8vb' || '1' || '8va bassa' => -12,
  '15ma' || '2' => 24,
  '15mb' || '3' => -24,
  '22ma' || '4' => 36,
  '22mb' || '5' => -36,
  _ => 12,
};

Clef _clef(String name) => switch (name.trim().toUpperCase().replaceAll('_', '')) {
  'G8VB' || 'G8VBO' || 'G8VBP' => Clef.treble8vb,
  'G8VA' => const Clef(ClefSign.g, 2, 1),
  'G15MA' => const Clef(ClefSign.g, 2, 2),
  'G15MB' => const Clef(ClefSign.g, 2, -2),
  'G1' => const Clef(ClefSign.g, 1),
  'F' => Clef.bass,
  'F8VB' => const Clef(ClefSign.f, 4, -1),
  'F8VA' => const Clef(ClefSign.f, 4, 1),
  'F15MB' => const Clef(ClefSign.f, 4, -2),
  'F15MA' => const Clef(ClefSign.f, 4, 2),
  'F3' || 'FB' => const Clef(ClefSign.f, 3),
  'F5' || 'FC' => const Clef(ClefSign.f, 5),
  'C1' => const Clef(ClefSign.c, 1),
  'C2' => const Clef(ClefSign.c, 2),
  'C3' => Clef.alto,
  'C4' => Clef.tenor,
  'C5' => const Clef(ClefSign.c, 5),
  'PERC' || 'PERC2' => const Clef(ClefSign.percussion, 3),
  _ => Clef.treble,
};

/// Text of a MuseScore text element, with `<sym>` names kept as `{name}`.
String _flatText(XmlElement? e) {
  if (e == null) return '';
  final out = StringBuffer();
  for (final n in e.children) {
    if (n is XmlText || n is XmlCDATA) {
      out.write(n.value);
    } else if (n is XmlElement) {
      out.write(n.name.local == 'sym' ? '{${n.innerText.trim()}}' : _flatText(n));
    }
  }
  return out.toString();
}

Frac? _parseFrac(String? s) {
  if (s == null) return null;
  final m = RegExp(r'^\s*(-?\d+)\s*/\s*(\d+)\s*$').firstMatch(s);
  if (m != null) {
    final den = int.parse(m[2]!);
    return den == 0 ? null : Frac(int.parse(m[1]!), den);
  }
  final i = int.tryParse(s.trim());
  return i == null ? null : Frac(i);
}

/// A 2.x duration written as `z`/`n` attributes, or a 3.x+ `n/d` text.
Frac? _duration(XmlElement? e) {
  if (e == null) return null;
  final z = e.intAttr('z'), n = e.intAttr('n');
  if (z != null && n != null && n > 0) return Frac(z, n);
  return _parseFrac(e.innerText);
}

const _durationTypes = {
  'long': NoteValue.breve,
  'breve': NoteValue.breve,
  'whole': NoteValue.whole,
  'half': NoteValue.half,
  'quarter': NoteValue.quarter,
  'eighth': NoteValue.eighth,
  '16th': NoteValue.sixteenth,
  '32nd': NoteValue.thirtySecond,
  '64th': NoteValue.sixtyFourth,
  '128th': NoteValue.hundredTwentyEighth,
  '256th': NoteValue.twoHundredFiftySixth,
  '512th': NoteValue.fiveHundredTwelfth,
  '1024th': NoteValue.thousandTwentyFourth,
};

const _graceTags = {
  'acciaccatura',
  'appoggiatura',
  'grace4',
  'grace8after',
  'grace16',
  'grace16after',
  'grace32',
  'grace32after',
};

class _StaffReader {
  _StaffReader(this.ctx, this.part, this.staffIndex, this.global, this.keys, this.drums);
  final _Context ctx;
  final DraftPart part;
  final int staffIndex;
  final bool global;
  final List<KeySignature?> keys;

  /// Drum pitch to staff line (0 = top line) when the part is percussion.
  final Map<int, int>? drums;
  final _openVoltas = <(int, bool)>[];
  final _openPedals = <(int, Frac)>[];
  int? _repeatOf;

  /// Local time signature stretch (local meter over the measure's meter).
  TupletRatio? _stretch;

  DraftScore get d => ctx.d;
  DraftStaff get staff => part.staff(staffIndex);

  void measure(int mi, XmlElement m) {
    while (keys.length <= mi) {
      keys.add(null);
    }
    if (global) {
      final len = _parseFrac(m.attr('len'));
      if (len != null && len.isPositive) {
        d.measure(mi)
          ..length = len.scale(4)
          ..implicit = true;
      } else {
        d.measure(mi);
      }
      final eid = m.txt('eid');
      if (eid != null) ctx.measureEids[eid] = mi;
      final irr = m.child('irregular');
      if (irr != null && irr.innerText.trim() != '0') ctx.irregular.add(mi);
      final off = m.intOf('noOffset');
      if (off != null) ctx.noOffset[mi] = off;
      if (MuseScoreImporter._sectionBreak(m)) ctx.sectionStarts.add(mi + 1);
    }
    final voices = m.kids('voice').toList();
    for (final c in m.childElements) {
      switch (c.tag) {
        case 'startRepeat':
          if (global) ctx.repeatStarts.add(mi);
        case 'endRepeat':
          if (global) ctx.repeatEnds[mi] = parseIntLoose(c.innerText) ?? 2;
        case 'Jump':
          _jump(mi, c);
        case 'Marker':
          _marker(mi, c);
      }
    }
    if (voices.isEmpty) {
      _voice(mi, 1, m, legacy: true);
    } else {
      for (var vi = 0; vi < voices.length; vi++) {
        _voice(mi, vi + 1, voices[vi]);
      }
    }
    final count = m.intOf('measureRepeatCount');
    final source = count != null && count > 0 ? mi - count : _repeatOf;
    if (source != null && source >= 0) repeatMeasureContent(staff, source, mi);
    _repeatOf = null;
    if (global) ctx.start(mi + 1);
  }

  void _jump(int mi, XmlElement c) {
    if (!global) return;
    final sub = (c.txt('subtype') ?? '').toLowerCase();
    var to = c.txt('jumpTo') ?? '';
    var until = c.txt('playUntil') ?? '';
    var cont = c.txt('continueAt') ?? '';
    if (to.isEmpty) {
      to = sub.startsWith('dc') ? 'start' : 'segno';
      until = sub.contains('fine') ? 'fine' : (sub.contains('coda') ? 'coda' : 'end');
      cont = sub.contains('coda') ? 'codab' : '';
    }
    ctx.jumps.add(
      RoadJump(
        mi,
        jumpTo: to,
        playUntil: until.isEmpty ? 'end' : until,
        continueAt: cont,
        playRepeats: c.txt('playRepeats') == '1',
      ),
    );
  }

  void _marker(int mi, XmlElement c) {
    if (!global) return;
    final sub = c.txt('subtype') ?? '';
    final label = c.txt('label') ?? sub;
    final kind = sub.isNotEmpty ? sub.toLowerCase() : label.toLowerCase();
    final right =
        const {'fine', 'tocoda', 'tocodasym', 'dacoda', 'dadblcoda'}.contains(kind) ||
        (sub.isEmpty && label.toLowerCase() == 'coda') ||
        (c.txt('style') ?? '').toLowerCase().contains('right');
    ctx.markers.add(_Marker(mi, label, sub, right));
  }

  void _voice(int mi, int voice, XmlElement v, {bool legacy = false}) {
    var cursor = Frac.zero;
    final stack = <_OpenTuplet>[];
    final byId = <String, _OpenTuplet>{};
    final pendingArts = <Articulation>{};
    Ornament? pendingOrnament;
    for (final c in v.childElements) {
      final track = legacy ? c.intOf('track') : null;
      final vn = track == null ? voice : track % 4 + 1;
      switch (c.tag) {
        case 'tick':
          final t = parseIntLoose(c.innerText);
          if (t != null) cursor = Frac(t, ctx.division) - ctx.start(mi);
          if (cursor.isNegative) cursor = Frac.zero;
        case 'location':
          final f = _parseFrac(c.txt('fractions'));
          if (f != null) cursor = cursor + f.scale(4);
          if (cursor.isNegative) cursor = Frac.zero;
        case 'Clef':
          final name = c.txt('concertClefType') ?? c.txt('transposingClefType') ?? c.txt('subtype');
          if (name != null) staff.clefs.add(DraftClef(mi, cursor, _clef(name)));
        case 'KeySig':
          final k = c.intOf('actualKey') ?? c.intOf('accidental') ?? c.intOf('concertKey');
          if (k != null) {
            keys[mi] = KeySignature(
              k.clamp(-7, 7),
              (c.txt('mode') ?? '').toLowerCase() == 'minor' ? KeyMode.minor : KeyMode.major,
            );
          }
        case 'TimeSig':
          final n = c.intOf('sigN');
          final den = c.intOf('sigD');
          final sn = c.intOf('stretchN') ?? 1;
          final sd = c.intOf('stretchD') ?? 1;
          _stretch = sn > 0 && sd > 0 && sn != sd ? TupletRatio(sn, sd) : null;
          if (global && n != null && den != null && n > 0 && den > 0) {
            if (_stretch == null) {
              d.measure(mi).time = TimeSignature(n, den);
            } else {
              final real = Frac(n * sd, den * sn);
              d.measure(mi).time = TimeSignature(real.num, real.den);
            }
          }
        case 'Tempo':
          _tempo(mi, cursor, c);
        case 'Dynamic':
          final t = c.txt('subtype') ?? _flatText(c.child('text')).trim();
          if (t.isNotEmpty) {
            staff.directions.add(DraftDirection(mi, cursor, DirectionKind.dynamic, text: t));
          }
        case 'StaffText' || 'SystemText' || 'Expression':
          final t = _flatText(c.child('text')).replaceAll(RegExp(r'\{[^}]*\}'), '').trim();
          if (t.isNotEmpty) {
            staff.directions.add(DraftDirection(mi, cursor, DirectionKind.text, text: t));
          }
        case 'Jump':
          _jump(mi, c);
        case 'Marker':
          _marker(mi, c);
        case 'Fermata':
          pendingArts.add(Articulation.fermata);
        case 'Spanner':
          _spanner(mi, cursor, c, () => pendingOrnament = Ornament.trill);
        case 'Tuplet':
          final a = c.intOf('actualNotes') ?? 3;
          final n = c.intOf('normalNotes') ?? 2;
          final parent = c.txt('Tuplet');
          final enclosing = parent != null ? byId[parent] : stack.lastOrNull;
          final t = _OpenTuplet(TupletRatio(a, n), enclosing?.total ?? const TupletRatio(1, 1));
          final id = c.attr('id');
          if (id != null) {
            byId[id] = t;
          } else {
            stack.add(t);
          }
        case 'endTuplet':
          if (stack.isNotEmpty) stack.removeLast();
        case 'RepeatMeasure':
          _repeatOf = mi - 1;
          cursor = cursor + (_duration(c.child('duration'))?.scale(4) ?? ctx.nominal(mi));
        case 'MeasureRepeat':
          cursor = cursor + (_duration(c.child('duration'))?.scale(4) ?? ctx.nominal(mi));
        case 'Chord' || 'Rest':
          final e = _chordRest(mi, vn, cursor, c, stack, byId);
          if (e == null) continue;
          if (!e.isRest || pendingArts.contains(Articulation.fermata)) {
            e.articulations.addAll(pendingArts);
            if (!e.isRest && pendingOrnament != null) e.ornament ??= pendingOrnament;
            pendingArts.clear();
            if (!e.isRest) pendingOrnament = null;
          }
          staff.elements.add(e);
          if (!e.grace) cursor = cursor + e.length;
      }
    }
  }

  void _spanner(int mi, Frac cursor, XmlElement c, void Function() trill) {
    final type = c.attr('type');
    final next = c.child('next')?.child('location');
    final isStart = c.childElements.any((e) => e.name.local == type) || next != null;
    (int, Frac)? end() {
      if (next == null) return null;
      final ms = next.intOf('measures') ?? 0;
      final fr = _parseFrac(next.txt('fractions')) ?? Frac.zero;
      return (mi + ms, cursor + fr.scale(4));
    }

    switch (type) {
      case 'Volta':
        if (!global) return;
        if (isStart) {
          final passes = parsePasses(c.child('Volta')?.txt('endings') ?? '1');
          final hookless = (c.child('Volta')?.intOf('endHookType') ?? 0) == 0;
          final e = end();
          if (e != null) {
            final last = e.$2.isPositive ? e.$1 : e.$1 - 1;
            final v = Volta(mi, last < mi ? mi : last, passes);
            ctx.voltas.add(v);
            if (hookless) ctx.hooklessVoltas.add(v.measure);
          } else {
            _openVoltas.add((mi, hookless));
            ctx.voltas.add(Volta(mi, -1, passes));
          }
        } else if (_openVoltas.isNotEmpty) {
          final (start, hookless) = _openVoltas.removeLast();
          final i = ctx.voltas.lastIndexWhere((r) => r.measure == start && r.lastMeasure == -1);
          if (i >= 0) {
            final last = cursor.isPositive ? mi : mi - 1;
            final v = Volta(start, last < start ? start : last, ctx.voltas[i].passes);
            ctx.voltas[i] = v;
            if (hookless) ctx.hooklessVoltas.add(v.measure);
          }
        }
      case 'Pedal':
        if (isStart) {
          staff.directions.add(DraftDirection(mi, cursor, DirectionKind.pedal, pedal: PedalMark.start));
          final e = end();
          if (e != null) {
            staff.directions.add(DraftDirection(e.$1, e.$2, DirectionKind.pedal, pedal: PedalMark.stop));
          } else {
            _openPedals.add((mi, cursor));
          }
        } else if (_openPedals.isNotEmpty) {
          _openPedals.removeLast();
          staff.directions.add(DraftDirection(mi, cursor, DirectionKind.pedal, pedal: PedalMark.stop));
        }
      case 'Ottava':
        final e = end();
        if (isStart && e != null) {
          final shift = _ottavaShift(c.child('Ottava')?.txt('subtype') ?? '8va');
          ctx.ottavas.add(_Span(staff, ctx.start(mi) + cursor, null, shift, end: e));
        }
      case 'Trill':
        if (isStart) trill();
    }
  }

  DraftElement? _chordRest(
    int mi,
    int voice,
    Frac cursor,
    XmlElement c,
    List<_OpenTuplet> stack,
    Map<String, _OpenTuplet> byId,
  ) {
    final dt = c.txt('durationType') ?? 'quarter';
    final dots = c.intOf('dots') ?? 0;
    final grace = c.childElements.any((e) => _graceTags.contains(e.name.local));
    final ref = c.txt('Tuplet');
    final tup = ref != null ? byId[ref] : stack.lastOrNull;
    final rest = c.tag == 'Rest';
    if (dt == 'measure') {
      final len = _duration(c.child('duration'))?.scale(4) ?? ctx.nominal(mi);
      return DraftElement(
        measure: mi,
        offset: cursor,
        length: len,
        notated: const NotatedDuration(NoteValue.whole),
        voice: voice,
        wholeMeasure: rest,
        hidden: c.txt('visible') == '0',
      );
    }
    final value = _durationTypes[dt] ?? NoteValue.quarter;
    var total = grace ? null : tup?.total;
    final stretch = _stretch;
    if (!grace && stretch != null) {
      total = TupletRatio((total?.actual ?? 1) * stretch.actual, (total?.normal ?? 1) * stretch.normal);
    }
    final notated = NotatedDuration(value, dots: dots, tuplet: total);
    final length = grace ? Frac.zero : notatedQuarters(notated);
    final e = DraftElement(
      measure: mi,
      offset: cursor,
      length: length,
      notated: notated,
      voice: voice,
      grace: grace,
      graceSlash: c.has('acciaccatura'),
      tuplet: grace ? null : tup?.ratio,
      tupletKey: grace ? null : tup?.key,
      hidden: rest && c.txt('visible') == '0',
    );
    final stem = c.txt('StemDirection');
    if (stem == 'up') e.stem = StemDirection.up;
    if (stem == 'down') e.stem = StemDirection.down;
    if (rest) return e;
    // A chord with no pitched notes still takes its time, as a hidden rest.
    if (!c.kids('Note').any((n) => n.intOf('pitch') != null)) return grace ? null : (e..hidden = true);
    for (final l in c.kids('Lyrics')) {
      final text = _flatText(l.child('text')).trim();
      final verse = (l.intOf('no') ?? 0) + 1;
      if (text.isEmpty || e.lyrics.any((x) => x.verse == verse)) continue;
      e.lyrics.add(
        Lyric(
          text,
          verse: verse,
          syllabic: Syllabic.values.asNameMap()[l.txt('syllabic')] ?? Syllabic.single,
          extend: l.has('ticks') || l.has('ticks_f'),
        ),
      );
    }
    for (final n in c.kids('Note')) {
      final pitch = n.intOf('pitch');
      if (pitch == null) continue;
      final line = drums?[pitch];
      Spelling spelling;
      if (line != null) {
        final dia = 5 * 7 + Step.f.index - line;
        spelling = Spelling(Step.values[dia % 7], dia ~/ 7);
      } else {
        final written = pitch - part.transpose;
        final tpc = part.transpose != 0 ? (n.intOf('tpc2') ?? n.intOf('tpc')) : n.intOf('tpc');
        spelling = tpc == null ? Spelling.fromPitch(written) : _fromTpc(tpc, written);
      }
      var tie = n.kids('Spanner').any((s) => s.attr('type') == 'Tie' && s.has('next'));
      for (final t in n.kids('Tie')) {
        final startEid = t.txt('startElement');
        if (startEid == null) {
          tie = true;
        } else {
          ctx.tieStarts[startEid] = t.txt('endElement');
        }
      }
      int? finger;
      for (final f in n.kids('Fingering')) {
        final digit = RegExp(r'\d').firstMatch(_flatText(f.child('text')));
        if (digit != null) {
          finger = int.parse(digit[0]!);
          break;
        }
      }
      final head = DraftHead(spelling, tieStart: tie, finger: finger);
      if (drums != null) head.soundingPitch = pitch;
      if (n.txt('play') == '0') head.silent = true;
      final eid = n.txt('eid');
      if (eid != null) ctx.headsByEid[eid] = head;
      e.heads.add(head);
    }
    for (final a in c.kids('Articulation')) {
      _articulation(e, (a.txt('subtype') ?? '').toLowerCase());
    }
    for (final o in c.kids('Ornament')) {
      _articulation(e, (o.txt('subtype') ?? '').toLowerCase());
    }
    return e;
  }

  void _articulation(DraftElement e, String s) {
    if (s.startsWith('ornament') || const {'trill', 'mordent', 'prall', 'turn', 'reverseturn'}.contains(s)) {
      final o = switch (s) {
        'ornamenttrill' || 'trill' => Ornament.trill,
        'ornamentmordent' || 'mordent' => Ornament.mordent,
        'ornamentshorttrill' || 'ornamentmordentinverted' || 'ornamentprall' || 'prall' => Ornament.invertedMordent,
        'ornamentturn' || 'turn' => Ornament.turn,
        'ornamentturninverted' || 'ornamentturnslash' || 'reverseturn' => Ornament.invertedTurn,
        _ => null,
      };
      if (o != null) e.ornament ??= o;
      return;
    }
    if (s.contains('staccatissimo')) {
      e.articulations.add(Articulation.staccatissimo);
    } else if (s.contains('staccato')) {
      e.articulations.add(Articulation.staccato);
    }
    if (s.contains('tenuto') || s.contains('portato')) e.articulations.add(Articulation.tenuto);
    if (s.contains('portato')) e.articulations.add(Articulation.staccato);
    if (s.contains('accent') || s.contains('sforzato')) e.articulations.add(Articulation.accent);
    if (s.contains('marcato')) e.articulations.add(Articulation.marcato);
    if (s.contains('fermata')) e.articulations.add(Articulation.fermata);
  }

  void _tempo(int mi, Frac cursor, XmlElement c) {
    final flat = _flatText(c.child('text')).replaceAll('{space}', ' ');
    final m = RegExp(r'\{metNote(\w+?)(?:Up|Down)?\}((?:\s*\{metAugmentationDot\})*)\s*=\s*(\d+(?:\.\d+)?)')
        .firstMatch(flat);
    double? bpm;
    var unit = const NotatedDuration(NoteValue.quarter);
    String rest = flat;
    if (m != null) {
      final v = switch (m[1]!.toLowerCase()) {
        'doublewhole' => NoteValue.breve,
        'whole' => NoteValue.whole,
        'half' => NoteValue.half,
        'quarter' => NoteValue.quarter,
        '8th' => NoteValue.eighth,
        '16th' => NoteValue.sixteenth,
        '32nd' => NoteValue.thirtySecond,
        _ => NoteValue.quarter,
      };
      unit = NotatedDuration(v, dots: '{metAugmentationDot}'.allMatches(m[2]!).length);
      bpm = double.parse(m[3]!);
      rest = flat.replaceRange(m.start, m.end, '');
    }
    if (bpm == null) {
      final t = c.doubleOf('tempo');
      if (t == null || t <= 0) return;
      bpm = double.parse((t * 60).toStringAsFixed(2));
    }
    final words = rest.replaceAll(RegExp(r'\{[^}]*\}'), '').replaceAll(RegExp(r'[()]'), '').trim();
    staff.directions.add(
      DraftDirection(mi, cursor, DirectionKind.tempoMark, text: words.isEmpty ? null : words, bpm: bpm, beatUnit: unit),
    );
  }
}

/// Spelling from a tonal pitch class on the line of fifths (C = 14).
Spelling _fromTpc(int tpc, int pitch) {
  const steps = [Step.f, Step.c, Step.g, Step.d, Step.a, Step.e, Step.b];
  final i = tpc - 14 + 1;
  final step = steps[i % 7];
  final alter = (i / 7).floor().clamp(-2, 2);
  final octave = ((pitch - step.semitone - alter) / 12).floor() - 1;
  return Spelling(step, octave, alter);
}
