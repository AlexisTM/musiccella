import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:score_io/score_io.dart';

import '../data/db.dart';
import '../session/play_request.dart';
import '../state/providers.dart';
import 'player_screen.dart';
import 'track_mapping_screen.dart';

const importExtensions = ['mid', 'midi', 'musicxml', 'xml', 'mxl', 'mscz', 'mscx', 'abc'];

class LibraryScreen extends ConsumerWidget {
  const LibraryScreen({super.key});

  Future<void> _import(BuildContext context, WidgetRef ref) async {
    final picked = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: importExtensions);
    final file = picked.singleOrNull;
    if (file == null) return;
    try {
      final id = await ref.read(libraryRepoProvider).import(await file.readAsBytes(), file.name);
      if (context.mounted) {
        await Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => TrackMappingScreen(pieceId: id, firstTime: true)));
      }
    } on ImportException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Could not import ${file.name}: ${e.message}')));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pieces = ref.watch(piecesProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Library')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _import(context, ref),
        icon: const Icon(Icons.file_open),
        label: const Text('Import'),
      ),
      body: pieces.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('$e')),
        data: (list) {
          final builtIn = list.where((p) => p.builtIn).toList();
          final imported = list.where((p) => !p.builtIn).toList();
          return ListView(
            padding: const EdgeInsets.only(bottom: 96),
            children: [
              if (imported.isNotEmpty) const _Header('Your imports'),
              for (final (i, p) in imported.indexed) _PieceTile(piece: p, autofocus: i == 0),
              const _Header('Classics'),
              for (final (i, p) in builtIn.indexed) _PieceTile(piece: p, autofocus: imported.isEmpty && i == 0),
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'Import MIDI, MusicXML, MuseScore or ABC files. Each part of the file can be '
                  'played, heard as accompaniment, or muted.',
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );
}

class _PieceTile extends ConsumerWidget {
  const _PieceTile({required this.piece, this.autofocus = false});
  final Piece piece;
  final bool autofocus;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ListTile(
      autofocus: autofocus,
      leading: CircleAvatar(child: Text(piece.level?.toString() ?? piece.sourceFormat.substring(0, 1).toUpperCase())),
      title: Text(piece.title),
      subtitle: Text(piece.composer.isEmpty ? piece.sourceFormat : piece.composer),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PlayerScreen(
            request: PieceRequest(pieceId: piece.id, title: piece.title),
          ),
        ),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Tracks',
            icon: const Icon(Icons.tune),
            onPressed: () =>
                Navigator.of(context)
                    .push(MaterialPageRoute<void>(builder: (_) => TrackMappingScreen(pieceId: piece.id))),
          ),
          if (!piece.builtIn)
            IconButton(
              tooltip: 'Delete',
              icon: const Icon(Icons.delete_outline),
              onPressed: () => ref.read(libraryRepoProvider).delete(piece.id),
            ),
        ],
      ),
    );
  }
}
