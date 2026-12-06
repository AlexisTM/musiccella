import 'package:flutter/material.dart';
import 'package:instrument_kit/instrument_kit.dart';
import 'package:notation_render/notation_render.dart' as nr;
import 'package:practice_engine/practice_engine.dart';
import 'package:score_model/score_model.dart';

import 'falling_notes.dart';
import 'keyboard.dart';
import 'pitch_meter.dart';

/// The stacked practice views for one resolved config: staff, falling notes,
/// tap pad, and the keys, key ruler or pitch meter.
class PlayerViewStack extends StatelessWidget {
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
    this.tapPad = false,
    this.onTap,
    this.onKey,
    this.expected,
    this.heard,
    this.rangeBar = _plain,
  });

  final ResolvedConfig config;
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
  final bool tapPad;
  final VoidCallback? onTap;
  final void Function(int pitch, bool down)? onKey;
  final ValueNotifier<Set<int>>? expected;
  final ValueNotifier<int?>? heard;

  /// Wraps the strip above the keys, where panning and zooming happen.
  final Widget Function(Widget child) rangeBar;

  static Widget _plain(Widget child) => child;

  @override
  Widget build(BuildContext context) {
    final cfg = config;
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
            ),
          ),
        ),
      );
    }
    if (cfg.fallingNotes) {
      views.add(
        Expanded(
          flex: 4,
          child: ValueListenableBuilder(
            valueListenable: noteColours,
            builder: (context, colours, _) => FallingNotesView(
              model: FallingNotesModel(score, part: part, played: played, shown: shownRoles),
              layout: keys,
              position: position,
              roleColour: roleColour,
              noteColours: colours,
              appPlays: appPlays,
              hidden: hideNotes,
            ),
          ),
        ),
      );
    }
    if (tapPad && onTap != null) {
      final scheme = Theme.of(context).colorScheme;
      views.add(
        Padding(
          padding: const EdgeInsets.all(8),
          child: Material(
            color: scheme.secondaryContainer,
            borderRadius: BorderRadius.circular(16),
            child: Listener(
              onPointerDown: (_) => onTap!(),
              child: SizedBox(
                height: 80,
                child: Center(
                  child: Text('Tap the beat', style: TextStyle(color: scheme.onSecondaryContainer)),
                ),
              ),
            ),
          ),
        ),
      );
    }
    if (visualizer == VisualizerKind.pitchMeter && cfg.visualizer && expected != null && heard != null) {
      views.add(
        Expanded(
          flex: 2,
          child: PitchMeter(expected: expected!, heard: heard!, noteNames: cfg.noteNames),
        ),
      );
    } else if (cfg.keyRuler) {
      views.add(rangeBar(KeyRuler(layout: keys)));
    } else if (cfg.visualizer) {
      views.add(
        Expanded(
          flex: views.isEmpty ? 1 : 2,
          child: Column(
            children: [
              rangeBar(const SizedBox(height: 10)),
              Expanded(
                child: KeyboardView(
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
}
