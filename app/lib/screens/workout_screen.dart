import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:practice_engine/practice_engine.dart';
import 'package:score_model/score_model.dart';

import '../curriculum/names.dart';
import '../session/play_request.dart';
import '../state/providers.dart';
import 'player_screen.dart';
import '../platform/keep_awake.dart';

const _roles = {
  'rh': GeneratorRole(id: 'rh', clef: Clef.treble, comfortable: PitchRange(60, 79)),
  'lh': GeneratorRole(id: 'lh', clef: Clef.bass, comfortable: PitchRange(43, 60)),
};

/// Three generated drills on the weakest skills, then one known song.
class WorkoutScreen extends ConsumerStatefulWidget {
  const WorkoutScreen({super.key});

  @override
  ConsumerState<WorkoutScreen> createState() => _WorkoutScreenState();
}

class _WorkoutScreenState extends ConsumerState<WorkoutScreen> {
  List<PlayRequest>? _items;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _plan();
  }

  Future<void> _plan() async {
    try {
      final items = await _build();
      if (mounted) setState(() => _items = items);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _retry() {
    setState(() => _error = null);
    _plan();
  }

  Future<List<PlayRequest>> _build() async {
    final progress = ref.read(progressRepoProvider);
    final mastery = await progress.mastery();
    var known = await progress.songsPlayed();
    final pieces = await ref.read(piecesProvider.future);
    if (known.isEmpty) {
      known = [
        for (final p in pieces)
          if (p.builtIn && (p.level ?? 1) == 1) p.id,
      ];
    }
    final now = DateTime.now();
    final seed = DateTime.utc(now.year, now.month, now.day).millisecondsSinceEpoch ~/ 86400000;
    final plan = Workout.plan(mastery, known, seed, now);
    const generator = ExerciseGenerator();
    final items = <PlayRequest>[];
    for (final (i, d) in plan.drills.indexed) {
      final role = _roles[d.role] ?? _roles['rh']!;
      final (:score, placed: kept) = generator.generateDrill(d.skills, role, d.bars, d.seed);
      items.add(
        DrillRequest(
          score: score,
          title: kept.isEmpty ? 'Drill ${i + 1}' : 'Drill: ${skillName(d.skills.keys.firstWhere(kept.contains))}',
          skills: [...d.skills.keys.where(kept.contains), 'role:${role.id}'],
          role: role.id,
        ),
      );
    }
    final song = plan.songId == null ? null : pieces.where((p) => p.id == plan.songId).firstOrNull;
    if (song != null) items.add(PieceRequest(pieceId: song.id, title: song.title));
    return items;
  }

  void _open(int i) {
    final items = _items!;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlayerScreen(
          request: items[i],
          onNext: i + 1 < items.length
              ? () {
                  Navigator.of(context).pop();
                  _open(i + 1);
                }
              : null,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => KeepAwake(child: _screen(context));

  Widget _screen(BuildContext context) {
    final items = _items;
    return Scaffold(
      appBar: AppBar(title: const Text('5 minute workout')),
      body: _error != null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Could not build the workout.'),
                  const SizedBox(height: 16),
                  FilledButton(autofocus: true, onPressed: _retry, child: const Text('Retry')),
                ],
              ),
            )
          : items == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Text('Short drills built from the skills that need it most, then a song you know.'),
                const SizedBox(height: 16),
                for (final (i, r) in items.indexed)
                  Card(
                    child: ListTile(
                      leading: Icon(r is DrillRequest ? Icons.fitness_center : Icons.music_note),
                      title: Text(r.title),
                      subtitle: r is DrillRequest
                          ? Text(r.skills.take(4).map(skillName).join(', '))
                          : const Text('Song'),
                      onTap: () => _open(i),
                    ),
                  ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  autofocus: true,
                  onPressed: items.isEmpty ? null : () => _open(0),
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('Start'),
                ),
              ],
            ),
    );
  }
}
