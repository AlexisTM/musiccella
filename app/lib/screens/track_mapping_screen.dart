import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:instrument_kit/instrument_kit.dart';
import 'package:score_model/score_model.dart';

import '../data/library_repository.dart';
import '../state/note_system.dart';
import '../state/providers.dart';

/// Per part: play it, hear it as accompaniment, or mute it, and which role
/// each of its staves maps to (8.2).
class TrackMappingScreen extends ConsumerStatefulWidget {
  const TrackMappingScreen({super.key, required this.pieceId, this.firstTime = false});
  final String pieceId;
  final bool firstTime;

  @override
  ConsumerState<TrackMappingScreen> createState() => _TrackMappingScreenState();
}

class _TrackMappingScreenState extends ConsumerState<TrackMappingScreen> {
  Score? _score;
  List<PartMapping>? _parts;
  Object? _error;
  bool _saving = false;
  final _profile = Profiles.piano();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = ref.read(libraryRepoProvider);
    try {
      final score = await repo.load(widget.pieceId);
      final parts = await repo.mapping(widget.pieceId);
      if (!mounted) return;
      final roleIds = [for (final r in _profile.roles) r.id];
      setState(() {
        _score = score;
        _parts = [
          for (final m in parts)
            if (m.staffRoles case final roles?)
              m.copyWith(
                staffRoles: [
                  for (var s = 0; s < (score.partOrNull(m.partId)?.staves.length ?? 1); s++)
                    s < roles.length && roleIds.contains(roles[s]) ? roles[s] : roleIds[s.clamp(0, roleIds.length - 1)],
                ],
              )
            else
              m,
        ];
      });
    } on Object catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _setMode(int i, PartMode mode) {
    setState(() {
      final parts = [..._parts!];
      if (mode == PartMode.play) {
        for (var j = 0; j < parts.length; j++) {
          if (parts[j].mode == PartMode.play) parts[j] = parts[j].copyWith(mode: PartMode.accompany);
        }
      }
      parts[i] = parts[i].copyWith(mode: mode);
      _parts = parts;
    });
  }

  @override
  Widget build(BuildContext context) {
    final score = _score;
    final parts = _parts;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.firstTime ? 'Parts found' : 'Tracks'),
        actions: [
          TextButton(
            onPressed: parts == null || _saving || !parts.any((m) => m.mode == PartMode.play)
                ? null
                : () async {
                    setState(() => _saving = true);
                    try {
                      await ref.read(libraryRepoProvider).saveMapping(widget.pieceId, parts);
                      if (context.mounted) Navigator.of(context).pop();
                    } on Object catch (e) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context)
                            .showSnackBar(SnackBar(content: Text('Could not save the tracks: $e')));
                      }
                    } finally {
                      if (mounted) setState(() => _saving = false);
                    }
                  },
            child: const Text('Save'),
          ),
        ],
      ),
      body: _error != null
          ? Center(
              child: Padding(padding: const EdgeInsets.all(24), child: Text('Could not open this score: $_error')),
            )
          : score == null || parts == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                if (!parts.any((m) => m.mode == PartMode.play))
                  const Card(
                    child: ListTile(leading: Icon(Icons.info), title: Text('Choose one part to play.')),
                  ),
                for (final (i, m) in parts.indexed) _partCard(i, m, score.partOrNull(m.partId)),
              ],
            ),
    );
  }

  Widget _partCard(int i, PartMapping m, Part? part) {
    final theme = Theme.of(context);
    final staves = part?.staves.length ?? 1;
    final range = part == null ? null : PitchRange.cover(part.notes.map((n) => n.pitch));
    final roleIds = [for (final r in _profile.roles) r.id];
    final automatic = m.staffRoles == null;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(m.name, style: theme.textTheme.titleMedium),
            Text(
              '${part?.notes.length ?? 0} notes, $staves staff${staves == 1 ? '' : 's'}'
              '${range == null ? '' : ', ${ref.pitchText(range.low)} to ${ref.pitchText(range.high)}'}',
            ),
            const SizedBox(height: 8),
            SegmentedButton<PartMode>(
              segments: const [
                ButtonSegment(value: PartMode.play, label: Text('Play'), icon: Icon(Icons.piano)),
                ButtonSegment(value: PartMode.accompany, label: Text('Hear'), icon: Icon(Icons.volume_up)),
                ButtonSegment(value: PartMode.mute, label: Text('Mute'), icon: Icon(Icons.volume_off)),
              ],
              selected: {m.mode},
              onSelectionChanged: (s) => _setMode(i, s.first),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Assign hands automatically'),
              value: automatic,
              onChanged: (v) => setState(() {
                _parts![i] = v
                    ? m.copyWith(clearRoles: true)
                    : m.copyWith(
                        staffRoles: [for (var s = 0; s < staves; s++) roleIds[s.clamp(0, roleIds.length - 1)]],
                      );
              }),
            ),
            if (!automatic)
              for (var s = 0; s < staves; s++)
                Row(
                  children: [
                    Text('Staff ${s + 1}'),
                    const SizedBox(width: 16),
                    DropdownButton<String>(
                      value: m.staffRoles![s],
                      items: [for (final r in _profile.roles) DropdownMenuItem(value: r.id, child: Text(r.label))],
                      onChanged: (v) => setState(() {
                        final roles = [...m.staffRoles!];
                        roles[s] = v!;
                        _parts![i] = m.copyWith(staffRoles: roles);
                      }),
                    ),
                  ],
                ),
          ],
        ),
      ),
    );
  }
}
