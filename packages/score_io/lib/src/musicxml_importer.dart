import 'dart:math';
import 'dart:typed_data';

import 'package:score_model/score_model.dart';
import 'package:xml/xml.dart';

import 'draft.dart';
import 'frac.dart';
import 'importer.dart';
import 'performance_deriver.dart';
import 'roadmap.dart';
import 'xml_util.dart';

class _Measure {
  _Measure(this.element, this.children);
  final XmlElement element;
  final List<XmlElement> children;
}

class _Tuplet {
  _Tuplet(this.ratio, this.base);
  final TupletRatio ratio;
  final Frac? base;
  Frac nominal = Frac.zero;
}

/// MusicXML, partwise or timewise, plain or compressed (.mxl).
class MusicXmlImporter implements ScoreImporter {
  @override
  bool canRead(Uint8List bytes, String name) {
    final ext = extensionOf(name);
    final zip = openZip(bytes);
    if (zip != null) {
      if (zip.files.any((f) => f.name.toLowerCase().endsWith('.mscx'))) return false;
      final roots = containerRootFiles(zip);
      if (roots.any(_isXmlPath)) return true;
      return ext == 'mxl';
    }
    final head = headText(bytes, 16384);
    if (head.contains('<score-partwise') || head.contains('<score-timewise')) return true;
    if (head.contains('<museScore')) return false;
    return ext == 'musicxml' || ext == 'mxl';
  }

  static bool _isXmlPath(String p) {
    final l = p.toLowerCase();
    return l.endsWith('.xml') || l.endsWith('.musicxml');
  }

  @override
  Score read(Uint8List bytes, {String? name}) {
    String text;
    final zip = openZip(bytes);
    if (zip != null) {
      final roots = containerRootFiles(zip).where(_isXmlPath).toList();
      var file = roots.isEmpty ? null : findFile(zip, roots.first);
      file ??= zip.files.where((f) => f.isFile && _isXmlPath(f.name) && !f.name.startsWith('META-INF')).firstOrNull;
      if (file == null) throw ImportException('No MusicXML document inside the archive');
      text = decodeText(file.content);
    } else {
      text = decodeText(bytes);
    }
    final root = parseXml(text).rootElement;
    final parts = <String, List<_Measure>>{};
    if (root.tag == 'score-partwise') {
      for (final p in root.kids('part')) {
        parts[p.attr('id') ?? 'P${parts.length + 1}'] = [
          for (final m in p.kids('measure')) _Measure(m, m.childElements.toList()),
        ];
      }
    } else if (root.tag == 'score-timewise') {
      for (final m in root.kids('measure')) {
        for (final p in m.kids('part')) {
          parts.putIfAbsent(p.attr('id') ?? 'P1', () => []).add(_Measure(m, p.childElements.toList()));
        }
      }
    } else {
      throw ImportException('Not a MusicXML score');
    }
    if (parts.isEmpty) throw ImportException('MusicXML score has no parts');

    final d = DraftScore();
    d.meta = _meta(root, name);
    final info = <String, XmlElement>{};
    final partList = root.child('part-list');
    if (partList != null) {
      for (final sp in partList.kids('score-part')) {
        info[sp.attr('id') ?? ''] = sp;
      }
    }

    final software = [
      for (final s in root.child('identification')?.child('encoding')?.kids('software') ?? const <XmlElement>[])
        s.innerText.toLowerCase(),
    ];
    final octaveDisplayed =
        software.any((s) => s.contains('sibelius')) && !software.any((s) => s.trimLeft().startsWith('dolet'));
    final keysByPart = <List<KeySignature?>>[];
    final transposes = <int>[];
    var sawBeam = false;
    var divisionsLcm = 1;
    var pi = 0;
    final tempoOwner = <(int, Frac), DraftPart>{};
    for (final entry in parts.entries) {
      final sp = info[entry.key];
      final dp = DraftPart(entry.key, sp?.txt('part-name') ?? entry.key);
      dp.abbreviation = sp?.txt('part-abbreviation') ?? '';
      final midi = sp?.child('midi-instrument');
      final ch = midi?.intOf('midi-channel');
      final prog = midi?.intOf('midi-program');
      if (ch != null) dp.channel = (ch - 1).clamp(0, 15);
      if (prog != null) dp.program = (prog - 1).clamp(0, 127);
      d.parts.add(dp);
      final keys = <KeySignature?>[];
      final unpitched = <String, int>{
        for (final mi in sp?.kids('midi-instrument') ?? const <XmlElement>[])
          if (mi.attr('id') != null &&
              (mi.intOf('midi-unpitched') ?? 0) >= 28 &&
              (mi.intOf('midi-unpitched') ?? 0) <= 88)
            mi.attr('id')!: mi.intOf('midi-unpitched')! - 1,
      };
      final r = _PartReader(d, dp, pi == 0, keys, unpitched, octaveDisplayed, tempoOwner);
      r.read(entry.value);
      if (ch == null && r.sawUnpitched && !r.sawPitched) dp.channel = 9;
      keysByPart.add(keys);
      transposes.add(dp.transpose);
      sawBeam |= r.sawBeam;
      divisionsLcm = lcm(divisionsLcm, r.divisionsLcm);
      pi++;
    }
    var keyPart = transposes.indexWhere((t) => t == 0);
    if (keyPart < 0) keyPart = 0;
    final keys = keysByPart[keyPart];
    for (var i = 0; i < keys.length; i++) {
      if (keys[i] != null) d.measure(i).key = keys[i];
    }
    d.ppqBase = divisionsLcm;
    d.autoBeam = !sawBeam;
    final built = d.build();
    return const PerformanceDeriver().derive(built, sound: d.headSound);
  }

  static ScoreMeta _meta(XmlElement root, String? name) {
    final title = root.child('work')?.txt('work-title') ?? root.txt('movement-title') ?? '';
    var composer = '', arranger = '', rights = '';
    final ident = root.child('identification');
    if (ident != null) {
      for (final c in ident.kids('creator')) {
        if (c.attr('type') == 'composer') composer = c.innerText.trim();
        if (c.attr('type') == 'arranger') arranger = c.innerText.trim();
      }
      rights = ident.txt('rights') ?? '';
    }
    return ScoreMeta(
      title: title.isEmpty && name != null ? baseName(name) : title,
      composer: composer,
      arranger: arranger,
      copyright: rights,
      source: SourceFormat.musicXml,
      sourceName: name,
    );
  }
}

class _PartReader {
  _PartReader(this.d, this.part, this.global, this.keys, this.unpitched, this.octaveDisplayed, this._tempoOwner);
  final DraftScore d;
  final DraftPart part;
  final bool global;
  final List<KeySignature?> keys;

  /// Instrument id to MIDI pitch for unpitched percussion.
  final Map<String, int> unpitched;

  /// Notes under octave lines are written as displayed (Sibelius direct
  /// export) rather than at sounding pitch as MusicXML specifies.
  final bool octaveDisplayed;

  /// Where a tempo mark sits, and the first part that wrote one there.
  final Map<(int, Frac), DraftPart> _tempoOwner;
  bool _ownsTempo(int mi, Frac at) => identical(_tempoOwner.putIfAbsent((mi, at), () => part), part);
  var divisions = 1;
  var divisionsLcm = 1;
  var sawBeam = false;
  var transposeSet = false;
  var sawPitched = false;
  var sawUnpitched = false;
  static const _maxStaff = 15;

  final _openPedals = <ControlKind>[];
  final _markers = <RoadMarker>[];
  final _jumps = <(int, RoadWord)>[];
  final _bareCodas = <int>[];
  (int, String)? _numeral;
  var _slash = false;
  final _voiceNames = <String, int>{};
  final _octave = <(int, int), int>{};

  /// Octave lines: staff, start, end (exclusive, null to the end), semitones.
  final _ottavas = <(int, (int, Frac), (int, Frac)?, int)>[];

  /// Staves written as tablature.
  final _tabStaves = <int>{};

  /// Measure-repeat length per staff index, null for every staff.
  final _measureRepeat = <int?, int>{};
  int? _repeatOn(int staff) => _measureRepeat[staff] ?? _measureRepeat[null];
  int? _voltaStart;
  Set<int> _voltaPasses = {};

  void read(List<_Measure> measures) {
    for (var mi = 0; mi < measures.length; mi++) {
      _measure(mi, measures[mi]);
    }
    bool before((int, Frac) a, (int, Frac) b) => a.$1 < b.$1 || (a.$1 == b.$1 && a.$2 < b.$2);
    for (final (staff, from, to, semis) in _ottavas) {
      if (staff >= part.staves.length) continue;
      final inside = [
        for (final e in part.staves[staff].elements)
          if (!e.isRest && !before((e.measure, e.offset), from) && (to == null || before((e.measure, e.offset), to))) e,
      ];
      final first = inside.isEmpty
          ? null
          : inside.map((e) => (e.measure, e.offset)).reduce((a, b) => before(a, b) ? a : b);
      inside.sort((a, b) => before((a.measure, a.offset), (b.measure, b.offset)) ? -1 : 1);
      // Written pitches per voice whose tie continues into that voice's next note.
      final tied = <int, Set<int>>{};
      for (final e in inside) {
        // Sibelius writes the first note under the line (and its tied notes) at
        // sounding pitch, later ones as shown.
        final at = (e.measure, e.offset);
        final cont = e.grace ? const <int>{} : tied.remove(e.voice) ?? const <int>{};
        final sounding = !octaveDisplayed || at == first || e.heads.any((h) => cont.contains(h.spelling.pitch));
        for (final h in e.heads) {
          final written = h.spelling.pitch;
          h.shift += semis;
          if (sounding) h.spelling = h.spelling.copyWith(octave: h.spelling.octave - semis ~/ 12);
          if (sounding && h.tieStart && !e.grace) tied.putIfAbsent(e.voice, () => {}).add(written);
        }
      }
    }
    _foldTabStaves();
    if (!global) return;
    for (var i = 0; i < _bareCodas.length; i++) {
      final last = i == _bareCodas.length - 1;
      _markers.add(RoadMarker(_bareCodas[i], last ? 'codab' : 'coda', right: !last));
    }
    final labels = {for (final m in _markers) m.label};
    final hasFine = labels.contains('fine');
    d.roadMarkers = _markers;
    d.roadJumps = [
      for (final (m, w) in _jumps)
        () {
          var coda = 'coda${w.alSuffix}';
          if (!labels.contains(coda)) coda = 'coda';
          final until = switch (w.al) {
            JumpTarget.fine => 'fine',
            JumpTarget.coda => coda,
            JumpTarget.none => hasFine ? 'fine' : (labels.contains(coda) ? coda : 'end'),
          };
          var segno = 'segno${w.suffix}';
          if (!labels.contains(segno)) segno = 'segno';
          return RoadJump(
            m,
            jumpTo: w.kind == RepeatWord.daCapo ? 'start' : segno,
            playUntil: until,
            continueAt: until.startsWith('coda') ? 'codab${until.substring(4)}' : '',
            playRepeats: w.playRepeats,
          );
        }(),
    ];
  }

  void _addMarker(int m, String label, {bool right = false}) {
    final pending = _numeral;
    if (pending != null && (pending.$1 == m || pending.$1 + 1 == m) && !label.endsWith('i')) {
      label = '$label${pending.$2}';
      _numeral = null;
    }
    final prev = _markers.lastOrNull;
    if (label == 'segno' && prev != null && prev.measure == m && prev.label == 'segno') {
      _markers[_markers.length - 1] = RoadMarker(m, 'segnoii');
      return;
    }
    _markers.add(RoadMarker(m, label, right: right));
    if (label.startsWith('segno')) {
      d.repeats.add(Segno(m));
    } else if (label.startsWith('codab')) {
      d.repeats.add(Coda(m));
    } else if (label.startsWith('coda')) {
      d.repeats.add(ToCoda(m));
    } else if (label == 'fine') {
      d.repeats.add(Fine(m));
    }
  }

  void _addJump(int m, RoadWord w) {
    _jumps.add((m, w));
    d.repeats.add(w.kind == RepeatWord.daCapo ? DaCapo(m, al: w.al) : DalSegno(m, al: w.al));
  }

  Frac _dur(int? v) => Frac(v ?? 0, divisions);

  void _measure(int mi, _Measure m) {
    if (global) {
      final dm = d.measure(mi);
      if (m.element.attr('implicit') == 'yes') dm.implicit = true;
      final num = m.element.attr('number');
      if (num != null && num.isNotEmpty) dm.number = num;
    }
    while (keys.length <= mi) {
      keys.add(null);
    }
    var cursor = Frac.zero;
    var lastStart = Frac.zero;
    DraftElement? last;
    final positions = <Frac>{Frac.zero};
    var drift = Frac.zero;
    final tuplets = <(int, int, int), Object>{};
    final autoTuplets = <(int, int), (Object, _Tuplet)>{};

    for (final c in m.children) {
      switch (c.tag) {
        case 'attributes':
          _attributes(mi, c, cursor);
        case 'backup':
          cursor = _snap(cursor - _dur(c.intOf('duration')), positions, drift);
          if (cursor.isNegative) cursor = Frac.zero;
        case 'forward':
          cursor = _snap(cursor + _dur(c.intOf('duration')), positions, drift);
          positions.add(cursor);
        case 'direction':
          _direction(mi, c, cursor, end: _nominal(mi), notesSeen: last != null);
        case 'barline':
          _barline(mi, c);
        case 'sound':
          _sound(
            mi,
            c,
            cursor,
            ((c.intAttr('staff') ?? 1) - 1).clamp(0, _maxStaff),
            pedals: const {},
            hasMarks: const {},
          );
        case 'note':
          final grace = c.has('grace');
          final chord = c.has('chord');
          final dur = _dur(c.intOf('duration'));
          final staff = ((c.intOf('staff') ?? 1) - 1).clamp(0, _maxStaff);
          final voice = _voiceNumber(c.txt('voice'));
          final head = _head(c, staff);
          if (head != null && c.has('cue')) head.silent = true;
          final notations = c.kids('notations').toList();
          if (chord && last != null && head != null) {
            last.heads.add(head);
            _decorate(last, c, notations, mi, staff);
            _lyrics(last, c);
            continue;
          }
          final start = chord ? lastStart : cursor;
          TupletRatio? ratio;
          final tm = c.child('time-modification');
          if (tm != null) {
            final a = tm.intOf('actual-notes') ?? 1;
            final n = tm.intOf('normal-notes') ?? 1;
            if (a != n && a > 0 && n > 0) ratio = TupletRatio(a, n);
          }
          final typeText = c.txt('type') ?? '';
          var type = noteValueNames[typeText];
          final tiny = type == null && RegExp(r'^\d+th$').hasMatch(typeText);
          if (tiny) type = NoteValue.thousandTwentyFourth;
          final dots = c.kids('dot').length;
          final rest = c.child('rest');
          var whole = false;
          Frac length;
          if (grace) {
            length = Frac.zero;
          } else if (rest != null &&
              (rest.attr('measure') == 'yes' ||
                  (type == NoteValue.whole && dots == 0 && ratio == null && dur.isPositive && dur != Frac(4)) ||
                  (type == null && dur.isPositive && _isFullMeasure(mi, dur)))) {
            whole = true;
            length = dur;
          } else if (type == null || tiny) {
            length = dur;
          } else {
            final expected = notatedQuarters(NotatedDuration(type, dots: dots, tuplet: ratio));
            final inferred = ratio == null && dur.isPositive ? _tupletOf(dur / expected) : null;
            if (inferred != null) {
              ratio = inferred;
              length = dur;
            } else {
              length = expected;
            }
          }
          NotatedDuration notated;
          if (type != null) {
            notated = NotatedDuration(type, dots: dots, tuplet: ratio);
          } else {
            final q = grace ? Frac(1, 2) : dur;
            notated =
                exactNotated(q, tuplet: ratio) ??
                splitQuarters(q.isPositive ? q : Frac.one).firstOrNull ??
                const NotatedDuration(NoteValue.hundredTwentyEighth);
          }
          final e = DraftElement(
            measure: mi,
            offset: start,
            length: length,
            notated: notated,
            heads: head == null ? [] : [head],
            voice: voice,
            grace: grace,
            graceSlash: grace && c.child('grace')?.attr('slash') == 'yes',
            tuplet: ratio,
            hidden: rest != null && c.attr('print-object') == 'no',
            wholeMeasure: whole,
          );
          final stem = c.txt('stem');
          if (stem == 'up') e.stem = StemDirection.up;
          if (stem == 'down') e.stem = StemDirection.down;
          for (final b in c.kids('beam')) {
            if ((b.attr('number') ?? '1') != '1') continue;
            sawBeam = true;
            e.beam = switch (b.innerText.trim()) {
              'begin' => BeamRole.begin,
              'continue' => BeamRole.middle,
              'end' => BeamRole.end,
              _ => BeamRole.none,
            };
          }
          if (!chord && !grace) {
            positions
              ..add(start)
              ..add(start + length);
            drift = drift + (dur - length).abs();
          }
          if (head == null && rest == null) {
            if (!chord && !grace) cursor = cursor + length;
            continue;
          }
          if (_repeatOn(staff) == null) part.staff(staff).elements.add(e);
          _decorate(e, c, notations, mi, staff);
          _lyrics(e, c);

          if (ratio != null && !grace) {
            Object? key;
            var stopAfter = false;
            for (final n in notations) {
              for (final t in n.kids('tuplet')) {
                final num = t.intAttr('number') ?? 1;
                if (t.attr('type') == 'start') {
                  tuplets[(staff, voice, num)] = Object();
                  if (t.attr('show-number') == 'none') e.tupletShowNumber = false;
                }
              }
            }
            final open = tuplets.entries.where((x) => x.key.$1 == staff && x.key.$2 == voice).toList()
              ..sort((a, b) => a.key.$3 - b.key.$3);
            if (open.isNotEmpty) {
              key = open.first.value;
            } else {
              var auto = autoTuplets[(staff, voice)];
              final normalType = noteValueNames[tm?.txt('normal-type') ?? ''];
              if (auto == null || auto.$2.ratio != ratio) {
                auto = (Object(), _Tuplet(ratio, normalType == null ? null : quartersOf(normalType)));
                autoTuplets[(staff, voice)] = auto;
              }
              key = auto.$1;
              final t = auto.$2;
              final base = t.base ?? quartersOf(notated.value);
              t.nominal = t.nominal + notatedQuarters(NotatedDuration(notated.value, dots: notated.dots));
              if (t.nominal >= base.scale(ratio.actual)) autoTuplets.remove((staff, voice));
            }
            e.tupletKey = key;
            for (final n in notations) {
              for (final t in n.kids('tuplet')) {
                if (t.attr('type') == 'stop') {
                  tuplets.remove((staff, voice, t.intAttr('number') ?? 1));
                  stopAfter = true;
                }
              }
            }
            if (stopAfter) autoTuplets.remove((staff, voice));
          }
          last = e;
          if (!chord) lastStart = start;
          if (!chord && !grace) cursor = cursor + length;
      }
    }
    for (var si = 0; si < part.staves.length; si++) {
      final rep = _repeatOn(si);
      if (rep != null && mi - rep >= 0) repeatMeasureContent(part.staves[si], mi - rep, mi);
    }
  }

  /// Snaps a position reached by backup or forward onto a known position
  /// when the file's rounded durations leave it slightly off.
  Frac _snap(Frac at, Set<Frac> positions, Frac drift) {
    final tol = drift + Frac(1, divisions);
    Frac? best;
    for (final p in positions) {
      final dist = (p - at).abs();
      if (dist <= tol && (best == null || dist < (best - at).abs())) best = p;
    }
    return best ?? at;
  }

  /// A triplet or duplet ratio when a written length is that fraction of its
  /// type and the file left out the time modification.
  static TupletRatio? _tupletOf(Frac r) {
    if (r == Frac(2, 3)) return TupletRatio.triplet;
    if (r == Frac(3, 2)) return const TupletRatio(2, 3);
    return null;
  }

  int _voiceNumber(String? text) {
    final t = (text ?? '1').trim();
    final n = int.tryParse(t);
    if (n != null) return n;
    return _voiceNames.putIfAbsent(t, () => 1000 + _voiceNames.length);
  }

  Frac _nominal(int mi) {
    var ts = TimeSignature.common;
    for (var i = 0; i <= mi && i < d.measures.length; i++) {
      ts = d.measures[i].time ?? ts;
    }
    return Frac(ts.beats * 4, ts.beatType);
  }

  bool _isFullMeasure(int mi, Frac dur) {
    var ts = TimeSignature.common;
    for (var i = 0; i <= mi && i < d.measures.length; i++) {
      ts = d.measures[i].time ?? ts;
    }
    return dur == Frac(ts.beats * 4, ts.beatType);
  }

  DraftHead? _head(XmlElement note, int staff) {
    final p = note.child('pitch');
    final u = note.child('unpitched');
    Spelling? s;
    int? sounding;
    var silent = false;
    if (p != null) {
      final step = Step.parse(p.txt('step') ?? 'C');
      final alter = (double.tryParse(p.txt('alter') ?? '') ?? 0).round().clamp(-2, 2);
      final octave = p.intOf('octave') ?? 4;
      final acc = note.child('accidental');
      final courtesy =
          acc != null &&
          (acc.attr('cautionary') == 'yes' ||
              acc.attr('editorial') == 'yes' ||
              acc.attr('parentheses') == 'yes' ||
              acc.attr('bracket') == 'yes');
      s = Spelling(step, octave, alter, courtesy ? true : null);
      sawPitched = true;
    } else if (u != null) {
      sawUnpitched = true;
      s = Spelling(Step.parse(u.txt('display-step') ?? 'C'), u.intOf('display-octave') ?? 4);
      final id = note.child('instrument')?.attr('id');
      sounding = id != null ? unpitched[id] : (unpitched.length == 1 ? unpitched.values.first : null);
      sounding ??= _defaultDrum(s, note.txt('notehead') ?? '');
    }
    if (s == null) return null;
    if (_slash) silent = true;
    var tie = note.kids('tie').any((t) => t.attr('type') == 'start');
    for (final n in note.kids('notations')) {
      if (n.kids('tied').any((t) => t.attr('type') == 'start')) tie = true;
    }
    int? finger, string, fret;
    for (final n in note.kids('notations')) {
      final t = n.child('technical');
      final f = t?.child('fingering');
      if (f != null) finger ??= parseIntLoose(RegExp(r'\d').firstMatch(f.innerText)?.group(0));
      string ??= t?.intOf('string');
      fret ??= t?.intOf('fret');
    }
    final placed = string != null && fret != null && string >= 1 && string <= 12 && fret >= 0 && fret <= 36;
    return DraftHead(s, tieStart: tie, finger: finger, stringNumber: placed ? string : null, fret: placed ? fret : null)
      ..soundingPitch = sounding
      ..silent = silent;
  }

  /// MuseScore's default drum kit by staff line and notehead, for unpitched
  /// notes whose part gives no MIDI mapping.
  static int _defaultDrum(Spelling s, String notehead) {
    final line = 5 * 7 + Step.f.index - s.diatonicIndex;
    final head = switch (notehead.trim()) {
      'x' || 'cross' => 'x',
      'diamond' => 'diamond',
      'circle-x' => 'circlex',
      'slash' => 'slash',
      _ => 'normal',
    };
    const normal = {8: 35, 7: 36, 6: 41, 5: 43, 4: 45, 3: 38, 2: 47, 1: 48, 0: 50, -2: 81};
    const cross = {9: 44, 2: 59, 0: 51, -1: 42, -2: 49, -3: 57, -4: 55};
    final hit = switch (head) {
      'x' => cross[line],
      'diamond' => const {0: 53, 1: 54}[line],
      'circlex' => const {-1: 46}[line],
      'slash' => const {3: 40}[line],
      _ => normal[line],
    };
    return hit ?? normal[line] ?? s.pitch;
  }

  void _decorate(DraftElement e, XmlElement note, List<XmlElement> notations, int mi, int staff) {
    for (final n in notations) {
      for (final c in n.childElements) {
        switch (c.tag) {
          case 'fermata':
            e.articulations.add(Articulation.fermata);
          case 'articulations':
            for (final a in c.childElements) {
              switch (a.tag) {
                case 'staccato':
                  e.articulations.add(Articulation.staccato);
                case 'staccatissimo' || 'spiccato':
                  e.articulations.add(Articulation.staccatissimo);
                case 'tenuto':
                  e.articulations.add(Articulation.tenuto);
                case 'accent':
                  e.articulations.add(Articulation.accent);
                case 'strong-accent':
                  e.articulations.add(Articulation.marcato);
                case 'detached-legato':
                  e.articulations
                    ..add(Articulation.tenuto)
                    ..add(Articulation.staccato);
              }
            }
          case 'ornaments':
            for (final o in c.childElements) {
              final orn = switch (o.tag) {
                'trill-mark' || 'shake' => Ornament.trill,
                'wavy-line' when o.attr('type') == 'start' => Ornament.trill,
                'mordent' => Ornament.mordent,
                'inverted-mordent' => Ornament.invertedMordent,
                'turn' || 'delayed-turn' || 'vertical-turn' => Ornament.turn,
                'inverted-turn' || 'delayed-inverted-turn' || 'inverted-vertical-turn' => Ornament.invertedTurn,
                _ => null,
              };
              if (orn != null) e.ornament ??= orn;
            }
          case 'dynamics':
            for (final dyn in c.childElements) {
              final t = dyn.tag == 'other-dynamics' ? dyn.innerText.trim() : dyn.tag;
              if (t.isNotEmpty) {
                part.staff(staff).directions.add(DraftDirection(mi, e.offset, DirectionKind.dynamic, text: t));
              }
            }
        }
      }
    }
  }

  void _attributes(int mi, XmlElement a, Frac cursor) {
    final div = a.intOf('divisions');
    if (div != null && div > 0) {
      divisions = div;
      divisionsLcm = lcm(divisionsLcm, div);
    }
    for (final k in a.kids('key')) {
      final fifths = k.intOf('fifths');
      if (fifths == null) continue;
      keys[mi] = KeySignature(fifths.clamp(-7, 7), k.txt('mode') == 'minor' ? KeyMode.minor : KeyMode.major);
    }
    final t = a.child('time');
    if (t != null && global && !t.has('senza-misura')) {
      final beats = (t.txt('beats') ?? '4').split('+').map((x) => int.tryParse(x.trim()) ?? 0).fold(0, (x, y) => x + y);
      final type = t.intOf('beat-type') ?? 4;
      if (beats > 0 && type > 0) d.measure(mi).time = TimeSignature(beats, type);
    }
    for (final ms in a.kids('measure-style')) {
      final sl = ms.child('slash');
      if (sl != null) _slash = sl.attr('type') == 'start';
      final mr = ms.child('measure-repeat');
      if (mr == null) continue;
      final n = ms.intAttr('number');
      final staff = n == null ? null : (n - 1).clamp(0, _maxStaff);
      if (mr.attr('type') == 'start') {
        _measureRepeat[staff] = parseIntLoose(mr.innerText) ?? 1;
      } else if (staff == null) {
        _measureRepeat.clear();
      } else {
        _measureRepeat.remove(staff);
      }
    }
    final staves = a.intOf('staves');
    if (staves != null && staves > 0) part.staff(min(staves - 1, _maxStaff));
    for (final c in a.kids('clef')) {
      final n = ((c.intAttr('number') ?? 1) - 1).clamp(0, _maxStaff);
      final sign = (c.txt('sign') ?? 'G').toUpperCase();
      final oct = c.intOf('clef-octave-change') ?? 0;
      final clef = switch (sign) {
        'F' => Clef(ClefSign.f, c.intOf('line') ?? 4, oct),
        'C' => Clef(ClefSign.c, c.intOf('line') ?? 3, oct),
        'PERCUSSION' => Clef(ClefSign.percussion, c.intOf('line') ?? 3),
        // Tablature shows as the guitar's usual treble clef an octave down.
        'TAB' => const Clef(ClefSign.g, 2, -1),
        _ => Clef(ClefSign.g, c.intOf('line') ?? 2, oct),
      };
      if (sign == 'TAB') {
        _tabStaves.add(n);
      } else {
        _tabStaves.remove(n);
      }
      part.staff(n).clefs.add(DraftClef(mi, cursor, clef));
    }
    for (final sd in a.kids('staff-details')) {
      final lines = sd.intOf('staff-lines');
      final n = ((sd.intAttr('number') ?? 1) - 1).clamp(0, _maxStaff);
      if (lines != null) part.staff(n).lines = lines;
    }
    final tr = a.child('transpose');
    if (tr != null && !transposeSet) {
      part.transpose = (tr.intOf('chromatic') ?? 0) + 12 * (tr.intOf('octave-change') ?? 0);
      transposeSet = true;
    }
  }

  /// A tab staff that repeats the notation staff's notes (Guitar Pro, linked MuseScore staves) would
  /// double every note: its positions move onto the matching notes and the staff goes.
  void _foldTabStaves() {
    final tabs = _tabStaves.where((i) => i < part.staves.length).toList()..sort();
    if (tabs.isEmpty || tabs.length == part.staves.length) return;
    final heads = <(int, Frac, int), List<DraftHead>>{};
    for (var si = 0; si < part.staves.length; si++) {
      if (tabs.contains(si)) continue;
      for (final e in part.staves[si].elements) {
        if (e.grace) continue;
        for (final h in e.heads) {
          heads.putIfAbsent((e.measure, e.offset, h.spelling.pitch + h.shift), () => []).add(h);
        }
      }
    }
    for (final si in tabs) {
      for (final e in part.staves[si].elements) {
        if (e.grace) continue;
        for (final h in e.heads) {
          if (h.fret == null) continue;
          final target = heads[(e.measure, e.offset, h.spelling.pitch + h.shift)]
              ?.where((t) => t.fret == null)
              .firstOrNull;
          target
            ?..stringNumber = h.stringNumber
            ..fret = h.fret;
        }
      }
    }
    for (final si in tabs.reversed) {
      part.staves.removeAt(si);
    }
  }

  void _direction(int mi, XmlElement dir, Frac cursor, {required Frac end, required bool notesSeen}) {
    final staff = ((dir.intOf('staff') ?? 1) - 1).clamp(0, _maxStaff);
    final off = dir.intOf('offset');
    var at = off == null ? cursor : cursor + Frac(off, divisions);
    if (at.isNegative) at = Frac.zero;
    final words = <String>[];
    double? bpm;
    NotatedDuration? unit;
    final pedals = <ControlKind>{};
    final marks = <Type>{};
    var segnos = 0, codas = 0;
    final st = part.staff(staff);
    for (final dt in dir.kids('direction-type')) {
      for (final c in dt.childElements) {
        switch (c.tag) {
          case 'dynamics':
            for (final dyn in c.childElements) {
              final t = dyn.tag == 'other-dynamics' ? dyn.innerText.trim() : dyn.tag;
              if (t.isNotEmpty) {
                st.directions.add(DraftDirection(mi, at, DirectionKind.dynamic, text: t));
              }
            }
          case 'words':
            final t = c.innerText.trim();
            if (t.isNotEmpty) words.add(t);
          case 'other-direction':
            final t = c.innerText.trim();
            if (t.isNotEmpty && roadWord(t) != null) words.add(t);
          case 'metronome':
            final v = noteValueNames[c.txt('beat-unit') ?? 'quarter'] ?? NoteValue.quarter;
            unit = NotatedDuration(v, dots: c.kids('beat-unit-dot').length);
            bpm = c.doubleOf('per-minute');
          case 'pedal':
            final type = c.attr('type');
            final mark = switch (type) {
              'start' || 'sostenuto' || 'resume' => PedalMark.start,
              'stop' || 'discontinue' => PedalMark.stop,
              'change' => PedalMark.change,
              _ => null,
            };
            if (mark == null) break;
            ControlKind kind;
            if (type == 'sostenuto') {
              kind = ControlKind.sostenuto;
            } else if (mark == PedalMark.start) {
              kind = ControlKind.sustain;
            } else {
              kind = _openPedals.isEmpty ? ControlKind.sustain : _openPedals.last;
            }
            if (mark == PedalMark.start) {
              _openPedals.add(kind);
            } else if (mark == PedalMark.stop) {
              _openPedals.remove(kind);
            }
            pedals.add(kind);
            st.directions.add(DraftDirection(mi, at, DirectionKind.pedal, pedal: mark, pedalKind: kind));
          case 'octave-shift':
            final num = c.intAttr('number') ?? 1;
            final size = c.intAttr('size') ?? 8;
            final semis = size >= 22 ? 36 : (size >= 15 ? 24 : 12);
            switch (c.attr('type')) {
              case 'down' || 'up':
                _octave[(staff, num)] = _ottavas.length;
                _ottavas.add((staff, (mi, at), null, c.attr('type') == 'down' ? semis : -semis));
              case 'stop':
                final i = _octave.remove((staff, num));
                if (i != null) {
                  final o = _ottavas[i];
                  _ottavas[i] = (o.$1, o.$2, (mi, at), o.$4);
                }
            }
          case 'segno':
            segnos++;
          case 'coda':
            codas++;
        }
      }
    }
    final free = <String>[];
    RoadWord? road;
    var signSuffix = '';
    for (final w in words) {
      final rw = roadWord(w);
      final number = RegExp(r'^\s*(i+|I+|\d+)\s*$').firstMatch(w);
      if (rw != null) {
        road ??= rw;
      } else if (number != null && global) {
        final n = number[1]!.toLowerCase();
        signSuffix = n == 'i' || n == '1' ? '' : (int.tryParse(n) == null ? n : 'i' * int.parse(n));
        if (segnos == 0 && codas == 0 && words.length == 1) _numeral = (mi, signSuffix);
      } else {
        free.add(w);
      }
    }
    final sound = dir.child('sound');
    if (global) {
      final left = at.isPositive && at >= end ? mi + 1 : mi;
      final right = at.isZero && !notesSeen && mi > 0 ? mi - 1 : mi;
      final r = road;
      if (r != null) {
        switch (r.kind) {
          case RepeatWord.daCapo || RepeatWord.dalSegno:
            _addJump(right, r);
            marks.add(r.kind == RepeatWord.daCapo ? DaCapo : DalSegno);
          case RepeatWord.toCoda:
            _addMarker(right, 'coda${r.suffix}', right: true);
            marks.add(ToCoda);
          case RepeatWord.coda:
            _addMarker(left, 'codab${r.suffix}');
            marks.add(Coda);
          case RepeatWord.segno:
            _addMarker(left, 'segno${r.suffix}');
            marks.add(Segno);
          case RepeatWord.fine:
            _addMarker(right, 'fine', right: true);
            marks.add(Fine);
          default:
            break;
        }
      }
      if (segnos > 0 && !marks.contains(Segno)) {
        _addMarker(left, 'segno${segnos > 1 ? 'ii' : signSuffix}');
        marks.add(Segno);
      }
      if (codas > 0 && !marks.contains(Coda) && !marks.contains(ToCoda)) {
        if (sound?.attr('tocoda') != null) {
          _addMarker(right, 'coda$signSuffix', right: true);
          marks.add(ToCoda);
        } else if (sound?.attr('coda') != null || signSuffix.isNotEmpty) {
          _addMarker(left, 'codab$signSuffix');
          marks.add(Coda);
        } else {
          _bareCodas.add(left);
          d.codaSigns.add(left);
          marks.add(Coda);
        }
      }
    }
    if (bpm == null && sound != null) {
      final t = double.tryParse(sound.attr('tempo') ?? '');
      if (t != null && t > 0) {
        bpm = t;
        unit = const NotatedDuration(NoteValue.quarter);
      }
    }
    if (bpm != null && bpm > 0) {
      if (_ownsTempo(mi, at)) {
        st.directions.add(
          DraftDirection(
            mi,
            at,
            DirectionKind.tempoMark,
            text: free.isEmpty ? null : free.join(' '),
            bpm: bpm,
            beatUnit: unit,
          ),
        );
      } else if (free.isNotEmpty) {
        st.directions.add(DraftDirection(mi, at, DirectionKind.text, text: free.join(' ')));
      }
    } else if (free.isNotEmpty) {
      st.directions.add(DraftDirection(mi, at, DirectionKind.text, text: free.join(' ')));
    }
    if (sound != null) {
      _sound(mi, sound, at, staff, pedals: pedals, hasMarks: marks, tempoDone: true);
    }
  }

  void _sound(
    int mi,
    XmlElement s,
    Frac at,
    int staff, {
    required Set<ControlKind> pedals,
    required Set<Type> hasMarks,
    bool tempoDone = false,
  }) {
    final st = part.staff(staff < 0 ? 0 : staff);
    if (!tempoDone) {
      final t = double.tryParse(s.attr('tempo') ?? '');
      if (t != null && t > 0 && _ownsTempo(mi, at)) {
        st.directions.add(
          DraftDirection(mi, at, DirectionKind.tempoMark, bpm: t, beatUnit: const NotatedDuration(NoteValue.quarter)),
        );
      }
    }
    if (global) {
      if (s.attr('segno') != null && !hasMarks.contains(Segno)) _addMarker(mi, 'segno');
      if (s.attr('coda') != null && !hasMarks.contains(Coda)) _addMarker(mi, 'codab');
      if (s.attr('tocoda') != null && !hasMarks.contains(ToCoda) && !hasMarks.contains(Coda)) {
        _addMarker(mi, 'coda', right: true);
      }
      if (s.attr('fine') != null && !hasMarks.contains(Fine)) _addMarker(mi, 'fine', right: true);
      if (s.attr('dacapo') == 'yes' && !hasMarks.contains(DaCapo)) {
        _addJump(mi, const RoadWord(RepeatWord.daCapo));
      }
      if (s.attr('dalsegno') != null && !hasMarks.contains(DalSegno)) {
        _addJump(mi, const RoadWord(RepeatWord.dalSegno));
      }
    }
    void pedal(String? v, ControlKind kind) {
      if (v == null || pedals.contains(kind)) return;
      final down = v == 'yes' || (int.tryParse(v) ?? 0) > 0;
      st.directions.add(
        DraftDirection(mi, at, DirectionKind.pedal, pedal: down ? PedalMark.start : PedalMark.stop, pedalKind: kind),
      );
    }

    pedal(s.attr('damper-pedal'), ControlKind.sustain);
    pedal(s.attr('soft-pedal'), ControlKind.soft);
    pedal(s.attr('sostenuto-pedal'), ControlKind.sostenuto);
  }

  void _barline(int mi, XmlElement b) {
    if (!global) return;
    final rep = b.child('repeat');
    if (rep != null) {
      if (rep.attr('direction') == 'forward') d.repeats.add(RepeatStart(mi));
      if (rep.attr('direction') == 'backward') {
        final times = rep.intAttr('times');
        d.repeats.add(RepeatEnd(mi, times: times ?? 2));
        if (times != null) d.explicitTimes.add(mi);
      }
    }
    final end = b.child('ending');
    if (end != null) {
      final type = end.attr('type');
      if (type == 'start') {
        _voltaStart = mi;
        _voltaPasses = parsePasses(end.attr('number') ?? '');
      } else if (type == 'stop' || type == 'discontinue') {
        final start = _voltaStart ?? mi;
        final passes = _voltaPasses.isEmpty ? parsePasses(end.attr('number') ?? '') : _voltaPasses;
        d.repeats.add(Volta(start, mi, passes));
        _voltaStart = null;
        _voltaPasses = {};
      }
    }
    if (b.child('segno') != null) _addMarker(mi, 'segno');
    if (b.child('coda') != null) {
      _bareCodas.add(mi);
      d.codaSigns.add(mi);
    }
  }
}

/// Ending numbers like `1`, `1, 2`, `1-3`.
Set<int> parsePasses(String s) {
  final out = <int>{};
  for (final part in s.split(RegExp(r'[,\s]+'))) {
    if (part.isEmpty) continue;
    final range = RegExp(r'^(\d+)-(\d+)$').firstMatch(part);
    if (range != null) {
      final a = int.parse(range[1]!), b = int.parse(range[2]!);
      for (var i = a; i <= b && i - a < 32; i++) {
        out.add(i);
      }
    } else {
      final n = int.tryParse(part.replaceAll(RegExp(r'\D'), ''));
      if (n != null) out.add(n);
    }
  }
  return out.isEmpty ? {1} : out;
}

/// `<lyric>` syllables of a note, one per verse.
void _lyrics(DraftElement e, XmlElement note) {
  for (final l in note.kids('lyric')) {
    final text = l.kids('text').map((t) => t.innerText).join(' ').trim();
    if (text.isEmpty) continue;
    final verse = int.tryParse(RegExp(r'\d+').firstMatch(l.attr('number') ?? '1')?[0] ?? '1') ?? 1;
    if (e.lyrics.any((x) => x.verse == verse)) continue;
    e.lyrics.add(
      Lyric(
        text,
        verse: verse,
        syllabic: Syllabic.values.asNameMap()[l.txt('syllabic')] ?? Syllabic.single,
        extend: l.has('extend'),
      ),
    );
  }
}
