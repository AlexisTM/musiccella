import 'package:score_model/score_model.dart';

/// Names drawn inside note heads.
enum NoteNames { off, letters, solfege }

enum Accidental {
  doubleFlat(-2),
  flat(-1),
  natural(0),
  sharp(1),
  doubleSharp(2);

  const Accidental(this.alter);
  final int alter;

  static Accidental ofAlter(int alter) => values[(alter.clamp(-2, 2)) + 2];
}

/// One drawn occurrence of a note head on the unrolled timeline.
class PlacedHead {
  const PlacedHead({
    required this.headId,
    required this.event,
    required this.role,
    required this.staff,
    required this.voice,
    required this.measure,
    required this.pass,
    required this.tick,
    required this.spelling,
    required this.staffPosition,
    required this.accidental,
    required this.grace,
    required this.tiedBackward,
    required this.dx,
    required this.y,
  });

  final NoteHeadId headId;

  /// Performance event sounding this occurrence. Tied continuations carry
  /// the event of their chain.
  final NoteEventId? event;
  final RoleId role;
  final int staff;
  final int voice;

  /// Written measure index.
  final int measure;
  final int pass;

  /// Performance tick of the chord.
  final Tick tick;
  final Spelling spelling;

  /// Half spaces above the bottom staff line.
  final int staffPosition;
  final Accidental? accidental;
  final bool grace;
  final bool tiedBackward;

  /// Head centre in staff spaces right of `xOfTick(tick)`.
  final double dx;

  /// Head centre in staff spaces below the layout top.
  final double y;
}

/// One syllable under its chord, on the unrolled timeline.
class PlacedLyric {
  const PlacedLyric({
    required this.tick,
    required this.dx,
    required this.staff,
    required this.y,
    required this.text,
    required this.syllabic,
    required this.extend,
  });

  /// Performance tick of the chord it is sung on.
  final Tick tick;

  /// Centre in staff spaces right of `xOfTick(tick)`.
  final double dx;
  final int staff;

  /// Baseline in staff spaces below the layout top.
  final double y;
  final String text;
  final Syllabic syllabic;

  /// Held over the next notes, drawn as a line.
  final bool extend;

  /// The word goes on in the next syllable, joined by a hyphen.
  bool get hyphenAfter => syllabic == Syllabic.begin || syllabic == Syllabic.middle;
}

/// Clefs, key and time signature pinned at the left edge from [at] on.
class HeaderState {
  const HeaderState({
    required this.at,
    required this.clefs,
    required this.key,
    required this.time,
    required this.width,
  });

  final Tick at;

  /// One per staff.
  final List<Clef> clefs;
  final KeySignature key;
  final TimeSignature time;

  /// In staff spaces.
  final double width;
}
