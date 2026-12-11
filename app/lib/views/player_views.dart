import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:instrument_kit/instrument_kit.dart';
import 'package:notation_render/notation_render.dart' as nr;
import 'package:practice_engine/practice_engine.dart';
import 'package:score_model/score_model.dart';

import 'falling_notes.dart';
import 'fretboard_view.dart';
import 'guitar_highway.dart';
import 'keyboard.dart';
import 'lyrics_strip.dart';
import 'pitch_meter.dart';
import 'recorder_fingering.dart';

/// The stacked practice views for one resolved config: staff, falling notes,
/// and the keys, key ruler or pitch meter.
class PlayerViewStack extends StatefulWidget {
  const PlayerViewStack({
    super.key,
    required this.config,
    required this.score,
    required this.part,
    required this.played,
    required this.shownRoles,
    required this.position,
    required this.highlights,
    required this.noteColours,
    required this.keys,
    required this.roleColour,
    this.visualizer = VisualizerKind.keyboard,
    this.appPlays = const {},
    this.hideNotes = false,
    this.onKey,
    this.expected,
    this.heard,
    this.rangeBar = _plain,
    this.system = NoteNames.letters,
    this.fretboard,
    this.highway3d = true,
    this.fingering = false,
  });

  final ResolvedConfig config;

  /// C D E or Do Re Mi, for names shown whatever [config] says.
  final NoteNames system;
  final Score score;
  final PartId part;
  final Set<RoleId> played;
  final Set<RoleId> shownRoles;
  final ValueNotifier<double> position;
  final ValueNotifier<KeyHighlights> highlights;
  final ValueNotifier<Map<NoteEventId, Color>> noteColours;
  final KeyboardLayout keys;
  final Color Function(RoleId) roleColour;
  final VisualizerKind visualizer;
  final Set<NoteEventId> appPlays;
  final bool hideNotes;
  final void Function(int pitch, bool down)? onKey;
  final ValueNotifier<Set<int>>? expected;
  final ValueNotifier<int?>? heard;

  /// The neck for a fretted instrument; with [visualizer] fretboard it replaces the keys.
  final FretboardLayout? fretboard;
  final bool highway3d;

  /// Shows the recorder's holes beside the pitch meter.
  final bool fingering;

  /// Wraps the strip above the keys, where panning and zooming happen.
  final Widget Function(Widget child) rangeBar;

  static Widget _plain(Widget child) => child;

  @override
  State<PlayerViewStack> createState() => _PlayerViewStackState();
}

class _PlayerViewStackState extends State<PlayerViewStack> {
  FallingNotesModel? _model;
  LyricsStrip? _lyrics;
  HighwayBeats? _beats;
  final _noExpected = ValueNotifier<Set<int>>(const {});

  FallingNotesModel get model =>
      _model ??= FallingNotesModel(widget.score, part: widget.part, played: widget.played, shown: widget.shownRoles);

  HighwayBeats get beats => _beats ??= HighwayBeats(widget.score);

  LyricsStrip get lyrics => _lyrics ??= LyricsStrip(score: widget.score, part: widget.part, position: widget.position);

  @override
  void didUpdateWidget(PlayerViewStack old) {
    super.didUpdateWidget(old);
    final sameScore = old.score == widget.score && old.part == widget.part;
    if (!sameScore || !setEquals(old.played, widget.played) || !setEquals(old.shownRoles, widget.shownRoles)) {
      _model = null;
    }
    if (!sameScore || old.position != widget.position) _lyrics = null;
    if (!sameScore) _beats = null;
  }

  @override
  void dispose() {
    _noExpected.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final PlayerViewStack(
      :config,
      :score,
      :part,
      :position,
      :highlights,
      :noteColours,
      :keys,
      :roleColour,
      :visualizer,
      :appPlays,
      :hideNotes,
      :onKey,
      :expected,
      :heard,
      :rangeBar,
      :system,
    ) = widget;
    final cfg = config;
    final neck = visualizer == VisualizerKind.fretboard ? widget.fretboard : null;
    final views = <Widget>[];
    if (cfg.staff) {
      views.add(
        Expanded(
          flex: 3,
          child: ValueListenableBuilder(
            valueListenable: noteColours,
            builder: (context, colours, _) => nr.StaffView(
              score: score,
              part: part,
              position: position,
              noteColours: colours,
              noteNames: nr.NoteNames.values.byName(cfg.noteNames.name),
              fingering: cfg.fingering,
              hideNotes: hideNotes,
              appPlays: appPlays,
              roleColour: roleColour,
              tab: neck == null
                  ? null
                  : nr.TabStaff(labels: [for (var s = 1; s <= neck.strings; s++) neck.tuning.label(s)]),
            ),
          ),
        ),
      );
    }
    if (cfg.fallingNotes && neck != null) {
      views.add(
        Expanded(
          flex: 4,
          child: ValueListenableBuilder(
            valueListenable: noteColours,
            builder: (context, colours, _) => GuitarHighwayView(
              model: model,
              layout: neck,
              position: position,
              beats: beats,
              threeD: widget.highway3d,
              noteColours: colours,
              appPlays: appPlays,
              hidden: hideNotes,
            ),
          ),
        ),
      );
    } else if (cfg.fallingNotes) {
      views.add(
        Expanded(
          flex: 4,
          child: ValueListenableBuilder(
            valueListenable: noteColours,
            builder: (context, colours, _) => rangeBar(
              FallingNotesView(
                model: model,
                layout: keys,
                position: position,
                roleColour: roleColour,
                noteColours: colours,
                appPlays: appPlays,
                hidden: hideNotes,
              ),
            ),
          ),
        ),
      );
    }
    // Without the staff the words have no notes to sit under, so the line being sung shows above the keys,
    // and above the falling notes so they still land on their keys.
    if (!cfg.staff && !lyrics.isEmpty) {
      if (cfg.fallingNotes) {
        views.insert(0, lyrics);
      } else {
        views.add(lyrics);
      }
    }
    if (neck != null) {
      if (cfg.visualizer) {
        views.add(
          Expanded(
            flex: views.isEmpty ? 1 : 3,
            child: FretboardView(
              layout: neck,
              model: model,
              position: position,
              highlights: highlights,
              hidden: hideNotes,
              onNote: cfg.touch && !cfg.touchDisplayOnly ? onKey : null,
            ),
          ),
        );
      } else if (cfg.keyRuler) {
        views.add(FretRuler(layout: neck));
      }
    } else if (visualizer == VisualizerKind.pitchMeter && cfg.visualizer && expected != null && heard != null) {
      // Ear steps hide the note to play, so the meter gets nothing to show or match.
      final meter = PitchMeter(
        expected: hideNotes ? _noExpected : expected,
        heard: heard,
        noteNames: cfg.noteNames,
        system: system,
      );
      views.add(
        Expanded(
          flex: widget.fingering ? 3 : 2,
          child: !widget.fingering
              ? meter
              : LayoutBuilder(
                  builder: (context, box) {
                    final holes = _fingering(hideNotes ? _noExpected : expected, heard, cfg.noteNames);
                    return box.maxWidth >= 640
                        ? Row(
                            children: [
                              Expanded(flex: 3, child: holes),
                              Expanded(flex: 2, child: meter),
                            ],
                          )
                        : holes;
                  },
                ),
        ),
      );
    } else if (cfg.keyRuler) {
      views.add(rangeBar(KeyRuler(layout: keys, system: system)));
    } else if (cfg.visualizer) {
      views.add(
        Expanded(
          flex: views.isEmpty ? 1 : 3,
          child: Column(
            children: [
              if (!cfg.fallingNotes) rangeBar(const SizedBox(height: 10)),
              Expanded(
                child: KeyboardView(
                  system: system,
                  layout: keys,
                  highlights: highlights,
                  noteNames: cfg.noteNames,
                  onKey: cfg.touch && !cfg.touchDisplayOnly ? onKey : null,
                  displayOnlyReason: cfg.touchDisplayOnly ? 'Keys too small to play by touch' : null,
                ),
              ),
            ],
          ),
        ),
      );
    }
    return Column(children: views);
  }

  /// The holes for the note to play now, the next note of the part ghosted.
  Widget _fingering(ValueNotifier<Set<int>> expected, ValueNotifier<int?> heard, NoteNames names) => ListenableBuilder(
    listenable: Listenable.merge([expected, heard, widget.position]),
    builder: (context, _) {
      final got = heard.value;
      final want = expected.value.isEmpty ? null : expected.value.reduce(math.max);
      int? next;
      if (!widget.hideNotes) {
        final now = model.tempo.secondsAt(widget.position.value);
        for (final n in model.window(now, now + 4)) {
          if (n.played && n.startSeconds > now + 0.05 && n.event.pitch != want) {
            next = n.event.pitch;
            break;
          }
        }
      }
      return RecorderFingeringView(pitch: want, next: next, matched: want != null && got == want, names: names);
    },
  );
}
