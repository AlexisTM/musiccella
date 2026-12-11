import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:audio_io/audio_io.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

void main() => runApp(const MaterialApp(home: DemoPage()));

class DemoPage extends StatefulWidget {
  const DemoPage({super.key});

  @override
  State<DemoPage> createState() => _DemoPageState();
}

class _DemoPageState extends State<DemoPage> {
  AudioEngine? _engine;
  MicStream? _mic;
  double _level = 0;
  Timer? _ticker;
  StreamSubscription<double>? _levelSub;
  String _status = 'starting';
  String? _micStatus;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    final AudioEngine e;
    try {
      e = await AudioEngine.start();
    } on AudioException catch (err) {
      if (mounted) setState(() => _status = '$err');
      return;
    }
    if (!mounted) {
      unawaited(e.dispose());
      return;
    }
    _engine = e;
    try {
      await e.synth.loadSoundFontBytes(_squareFont());
      if (!mounted) return;
      if (await _micAllowed()) {
        if (!mounted) return;
        try {
          final mic = await e.openMic();
          _levelSub = mic.level.listen((l) => _level = l);
          _mic = mic;
        } on AudioException catch (err) {
          debugPrint('audio_io: no mic: $err');
          _micStatus = 'Mic off: $err';
        }
      } else {
        _micStatus =
            'Mic off: microphone permission denied. Allow it in system '
            'settings to see the input level.';
      }
      if (!mounted) return;
      _ticker = Timer.periodic(const Duration(milliseconds: 100), (t) {
        if (t.tick % 20 == 0) {
          debugPrint(
            'audio_io: ${e.backend} clock=${e.clock.now().micros}us '
            'latency=${e.outputLatency.inMilliseconds}ms source=${e.latencySource} gaps=${e.gaps} '
            'mic=${_mic == null ? 'off' : 'level ${_level.toStringAsFixed(2)} input ${_mic!.platformInputLatency.inMilliseconds}ms dropped ${_mic!.droppedSamples}'}',
          );
        }
        setState(() {});
      });
      setState(() => _status = 'running on ${e.backend}');
    } catch (err) {
      // dispose() already tore the engine down if the page is gone.
      if (!mounted) return;
      _engine = null;
      unawaited(e.dispose());
      setState(() => _status = '$err');
    }
  }

  Future<bool> _micAllowed() async {
    // permission_handler has no Linux backend; desktop needs no runtime grant.
    if (!Platform.isAndroid) return true;
    try {
      return (await Permission.microphone.request()).isGranted;
    } on Exception {
      return false;
    }
  }

  void _play() {
    final e = _engine;
    if (e == null) return;
    final at = e.clock.now() + const Duration(milliseconds: 50);
    for (var i = 0; i < 4; i++) {
      final t = at + Duration(milliseconds: 250 * i);
      e.synth.scheduleClick(t, accent: i == 0);
      e.synth.scheduleNoteOn(60 + 4 * i, 100, t);
      e.synth.scheduleNoteOff(
        60 + 4 * i,
        t + const Duration(milliseconds: 200),
      );
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _levelSub?.cancel();
    _engine?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final e = _engine;
    return Scaffold(
      appBar: AppBar(title: const Text('audio_io')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_status),
            if (_micStatus != null)
              Text(
                _micStatus!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (_mic != null) Text('mic level ${_level.toStringAsFixed(2)}'),
            if (e != null) ...[
              Text('clock ${e.clock.now().seconds.toStringAsFixed(2)} s'),
              Text(
                'output latency ${e.outputLatency.inMilliseconds} ms (${e.latencySource})',
              ),
              const SizedBox(height: 16),
              FilledButton(onPressed: _play, child: const Text('Play')),
            ],
          ],
        ),
      ),
    );
  }
}

Uint8List _squareFont() {
  // 183 samples at 48 kHz is about 262 Hz, so rootKey 60 plays in tune.
  final pcm = Int16List(183 * 50);
  for (var i = 0; i < pcm.length; i++) {
    pcm[i] = (i % 183) < 92 ? 8000 : -8000;
  }
  return Sf2Writer.write(
    name: 'square',
    samples: [
      Sf2Sample.pcm(
        name: 'square',
        pcm: pcm,
        sampleRate: 48000,
        rootKey: 60,
        loopEnd: pcm.length,
      ),
    ],
    zones: [const Sf2Zone(sample: 0, loop: true, releaseSeconds: 0.1)],
  );
}
