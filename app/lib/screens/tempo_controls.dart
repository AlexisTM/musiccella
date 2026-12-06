import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:practice_engine/practice_engine.dart';

import '../session/session_controller.dart';

String tempoPercent(double scale) => '${(scale * 100).round()}%';

/// `♩=72 (75%)`: the scaled tempo where the music is now.
class TempoReadout extends StatelessWidget {
  const TempoReadout({super.key, required this.c, this.style});
  final SessionController c;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: c.position,
    builder: (_, pos, _) {
      final bpm = c.piece.score.tempoMap.bpmAt(math.max(0, pos)) * c.tempoScale;
      return Text('♩=${bpm.round()} (${tempoPercent(c.tempoScale)})', style: style);
    },
  );
}

/// Slower, slider, faster, readout and a way back to the target tempo.
class TempoControl extends StatelessWidget {
  const TempoControl({super.key, required this.c, this.sliderWidth = 120});
  final SessionController c;
  final double sliderWidth;

  @override
  Widget build(BuildContext context) {
    final target = c.targetTempo;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(tooltip: 'Slower', icon: const Icon(Icons.remove), onPressed: () => c.nudgeTempo(-1)),
        SizedBox(
          width: sliderWidth,
          child: Slider(
            min: Transport.minScale,
            max: Transport.maxScale,
            divisions: ((Transport.maxScale - Transport.minScale) / SessionController.tempoStep).round(),
            value: c.tempoScale,
            label: tempoPercent(c.tempoScale),
            onChanged: c.setTempoScale,
          ),
        ),
        IconButton(tooltip: 'Faster', icon: const Icon(Icons.add), onPressed: () => c.nudgeTempo(1)),
        TempoReadout(c: c),
        if ((c.tempoScale - target).abs() > 1e-6) ...[
          const SizedBox(width: 6),
          ActionChip(
            avatar: const Icon(Icons.restart_alt, size: 16),
            label: Text(tempoPercent(target)),
            tooltip: 'Back to ${tempoPercent(target)}',
            visualDensity: VisualDensity.compact,
            onPressed: c.resetTempo,
          ),
        ],
      ],
    );
  }
}

/// Stays on screen while the compact toolbar hides; opens the tempo pop-up.
class TempoChip extends StatelessWidget {
  const TempoChip({super.key, required this.c});
  final SessionController c;

  @override
  Widget build(BuildContext context) => ActionChip(
    avatar: Icon(c.trainer == null ? Icons.speed : Icons.trending_up, size: 16),
    label: TempoReadout(c: c),
    tooltip: 'Tempo',
    visualDensity: VisualDensity.compact,
    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    onPressed: () => showTempoPopup(context, c),
  );
}

Future<void> showTempoPopup(BuildContext context, SessionController c) => showDialog<void>(
  context: context,
  barrierColor: Colors.black26,
  builder: (context) => Dialog(
    alignment: Alignment.topCenter,
    insetPadding: const EdgeInsets.fromLTRB(16, 40, 16, 16),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: ListenableBuilder(
        listenable: c,
        builder: (context, _) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TempoControl(c: c, sliderWidth: 200),
            if (c.loop != null)
              TextButton.icon(
                icon: const Icon(Icons.trending_up),
                label: Text(c.trainer == null ? 'Speed trainer' : 'Speed trainer is on'),
                onPressed: () => showSpeedTrainerDialog(context, c),
              ),
          ],
        ),
      ),
    ),
  ),
);

Future<void> showSpeedTrainerDialog(BuildContext context, SessionController c) => showDialog<void>(
  context: context,
  builder: (_) => SpeedTrainerDialog(c: c),
);

/// Start, target and step of the speed trainer on the A-B loop.
class SpeedTrainerDialog extends StatefulWidget {
  const SpeedTrainerDialog({super.key, required this.c});
  final SessionController c;

  @override
  State<SpeedTrainerDialog> createState() => _SpeedTrainerDialogState();
}

class _SpeedTrainerDialogState extends State<SpeedTrainerDialog> {
  late double _start;
  late double _target;
  late double _step;
  late int _clean;

  static double _grid(double v) =>
      Transport.clampScale((v / SessionController.tempoStep).round() * SessionController.tempoStep);

  @override
  void initState() {
    super.initState();
    final t = widget.c.trainer;
    _target = t?.target ?? widget.c.targetTempo;
    _start = t?.start ?? _grid(0.6 * _target);
    _step = t?.step ?? 0.05;
    _clean = t?.cleanLoopsPerStep ?? 2;
  }

  Widget _slider(String label, double value, ValueChanged<double> onChanged) => Row(
    children: [
      SizedBox(width: 64, child: Text(label)),
      Expanded(
        child: Slider(
          min: Transport.minScale,
          max: Transport.maxScale,
          divisions: ((Transport.maxScale - Transport.minScale) / SessionController.tempoStep).round(),
          value: value,
          label: tempoPercent(value),
          onChanged: onChanged,
        ),
      ),
      SizedBox(width: 48, child: Text(tempoPercent(value), textAlign: TextAlign.end)),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    return AlertDialog(
      title: const Text('Speed up as I get it right'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('The loop starts slow and gets faster after clean passes, and slower after poor ones.'),
              const SizedBox(height: 8),
              _slider(
                'From',
                _start,
                (v) => setState(() {
                  _start = v;
                  if (_target < v) _target = v;
                }),
              ),
              _slider(
                'To',
                _target,
                (v) => setState(() {
                  _target = v;
                  if (_start > v) _start = v;
                }),
              ),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text('Step'),
                  SegmentedButton<double>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: 0.05, label: Text('5%')),
                      ButtonSegment(value: 0.1, label: Text('10%')),
                    ],
                    selected: {_step},
                    onSelectionChanged: (s) => setState(() => _step = s.first),
                  ),
                  const Text('Clean passes'),
                  SegmentedButton<int>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: 1, label: Text('1')),
                      ButtonSegment(value: 2, label: Text('2')),
                      ButtonSegment(value: 3, label: Text('3')),
                    ],
                    selected: {_clean},
                    onSelectionChanged: (s) => setState(() => _clean = s.first),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        if (c.trainer != null)
          TextButton(
            onPressed: () {
              c.setSpeedTrainer(null);
              Navigator.of(context).pop();
            },
            child: const Text('Turn off'),
          ),
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          autofocus: true,
          onPressed: () {
            c.setSpeedTrainer(SpeedTrainer(start: _start, target: _target, step: _step, cleanLoopsPerStep: _clean));
            Navigator.of(context).pop();
          },
          child: const Text('Start'),
        ),
      ],
    );
  }
}
