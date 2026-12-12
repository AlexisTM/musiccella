import 'dart:async';
import 'dart:math' as math;

import 'package:audio_io/audio_io.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:score_model/score_model.dart';

import '../data/repositories.dart';
import '../state/providers.dart';
import '../state/services.dart';
import '../platform/keep_awake.dart';

/// Bluetooth output latency is often misreported: a click and a bouncing
/// ball, and one slider to line them up by eye and ear.
class SyncScreen extends ConsumerStatefulWidget {
  const SyncScreen({super.key});

  @override
  ConsumerState<SyncScreen> createState() => _SyncScreenState();
}

class _SyncScreenState extends ConsumerState<SyncScreen> with SingleTickerProviderStateMixin {
  static const period = Duration(milliseconds: 1000);
  AudioEngine? _engine;
  Ticker? _ticker;
  final _phase = ValueNotifier<double>(0);
  Timestamp? _origin;
  int _scheduled = 0;
  double _correctionMs = 0;
  LatencyRepository? _repo;
  String? _deviceKey;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final audio = ref.read(audioServiceProvider);
    final repo = ref.read(latencyRepoProvider);
    try {
      final key = await outputDeviceKey();
      final engine = await audio.ensure();
      final saved = await repo.get(key, LatencyDirection.correction);
      if (!mounted) return;
      engine.setLatencyCorrection(saved ?? Duration.zero);
      _correctionMs = (saved?.inMicroseconds ?? 0) / 1000;
      _repo = repo;
      _deviceKey = key;
      _engine = engine;
      _origin = engine.clock.now() + const Duration(milliseconds: 500);
      _scheduled = 0;
      _ticker = createTicker(_tick)..start();
      setState(() {});
    } on Object catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Audio did not start: $e')));
    }
  }

  void _tick(Duration _) {
    final e = _engine;
    final origin = _origin;
    if (e == null || origin == null) return;
    final now = e.clock.now();
    while (_scheduled < 1 << 30) {
      final at = origin + period * _scheduled;
      if (at.difference(now) > const Duration(milliseconds: 400)) break;
      if (at > now) e.synth.scheduleClick(at, accent: true);
      _scheduled++;
    }
    final elapsed = now.difference(origin).inMicroseconds / period.inMicroseconds;
    _phase.value = elapsed - elapsed.floorToDouble();
  }

  void _setCorrection(double ms) {
    setState(() => _correctionMs = ms);
    _engine?.setLatencyCorrection(Duration(microseconds: (ms * 1000).round()));
  }

  @override
  void dispose() {
    _ticker?.dispose();
    final repo = _repo;
    final key = _deviceKey;
    if (repo != null && key != null) {
      unawaited(repo.put(key, LatencyDirection.correction, Duration(microseconds: (_correctionMs * 1000).round())));
    }
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => KeepAwake(child: _screen(context));

  Widget _screen(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Audio sync')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            const Text(
              'The click should sound exactly when the ball touches the line. '
              'If you hear it late, slide right. If early, slide left.',
            ),
            const SizedBox(height: 24),
            Expanded(
              child: ValueListenableBuilder<double>(
                valueListenable: _phase,
                builder: (context, phase, _) => CustomPaint(
                  painter: _BallPainter(phase, theme.colorScheme.primary, theme.colorScheme.outline),
                  size: Size.infinite,
                ),
              ),
            ),
            Row(
              children: [
                const Text('Earlier'),
                Expanded(
                  child: Slider(
                    autofocus: true,
                    min: -300,
                    max: 500,
                    divisions: 160,
                    value: _correctionMs.clamp(-300, 500),
                    label: '${_correctionMs.round()} ms',
                    onChanged: _setCorrection,
                  ),
                ),
                const Text('Later'),
              ],
            ),
            Text('${_correctionMs.round()} ms'),
          ],
        ),
      ),
    );
  }
}

class _BallPainter extends CustomPainter {
  _BallPainter(this.phase, this.ball, this.line);
  final double phase;
  final Color ball;
  final Color line;

  @override
  void paint(Canvas canvas, Size size) {
    final floor = size.height * 0.85;
    canvas.drawLine(
      Offset(0, floor),
      Offset(size.width, floor),
      Paint()
        ..color = line
        ..strokeWidth = 3,
    );
    // Lands at phase 0 and 1, top of the arc halfway.
    final height = math.sin(math.pi * phase).abs() * floor * 0.8;
    canvas.drawCircle(Offset(size.width / 2, floor - 24 - height), 24, Paint()..color = ball);
  }

  @override
  bool shouldRepaint(_BallPainter old) => old.phase != phase;
}
