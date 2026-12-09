import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:practice_engine/practice_engine.dart';
import 'package:score_model/score_model.dart';

import '../curriculum/names.dart';
import '../session/play_request.dart';
import '../state/providers.dart';
import 'player_screen.dart';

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

  @override
  void initState() {
    super.initState();
    _plan();
  }

  Future<void> _plan() async {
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
    final seed = DateTime.now().millisecondsSinceEpoch ~/ 86400000;
    final plan = Workout.plan(mastery, known, seed, DateTime.now());
    final items = <PlayRequest>[];
    for (final (i, d) in plan.drills.indexed) {
      final role = _roles[d.role] ?? _roles['rh']!;
      final score = ExerciseGenerator().generate(d.skills, role, d.bars, d.seed);
      items.add(
        DrillRequest(
          score: score,
          title: d.skills.isEmpty ? 'Drill ${i + 1}' : 'Drill: ${skillName(d.skills.keys.first)}',
          skills: [...d.skills.keys, 'role:${role.id}'],
          role: role.id,
        ),
      );
    }
    final song = plan.songId == null ? null : pieces.where((p) => p.id == plan.songId).firstOrNull;
    if (song != null) items.add(PieceRequest(pieceId: song.id, title: song.title));
    if (mounted) setState(() => _items = items);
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
  Widget build(BuildContext context) {
    final items = _items;
    return Scaffold(
      appBar: AppBar(title: const Text('5 minute workout')),
      body: items == null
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
