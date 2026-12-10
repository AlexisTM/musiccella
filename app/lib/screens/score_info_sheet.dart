import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../curriculum/course.dart';
import '../data/db.dart';
import '../state/providers.dart';
import 'about_screen.dart' show openLink;

const _assetPrefix = 'asset:';

/// Where a score comes from, its licence and credit, and its file to keep.
class ScoreInfoSheet extends ConsumerWidget {
  const ScoreInfoSheet({super.key, required this.piece});
  final Piece piece;

  Future<Uint8List> _bytes() async => piece.originalPath.startsWith(_assetPrefix)
      ? (await rootBundle.load(piece.originalPath.substring(_assetPrefix.length))).buffer.asUint8List()
      : await File(piece.originalPath).readAsBytes();

  Future<void> _save(BuildContext context) async {
    final name = piece.originalPath.split('/').last;
    try {
      await FilePicker.saveFile(dialogTitle: 'Save ${piece.title}', fileName: name, bytes: await _bytes());
    } on Object catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not save $name: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final LibraryEntry? e = ref.watch(libraryIndexProvider).value?[piece.id];
    Widget row(String label, String text, {String? url}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 96,
            child: Text(label, style: theme.textTheme.labelLarge?.copyWith(color: scheme.onSurfaceVariant)),
          ),
          Expanded(
            child: url == null || url.isEmpty
                ? SelectableText(text)
                : InkWell(
                    onTap: () => openLink(Uri.parse(url)),
                    child: Text(
                      text,
                      style: TextStyle(color: scheme.primary, decoration: TextDecoration.underline),
                    ),
                  ),
          ),
        ],
      ),
    );
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(piece.title, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            if (piece.composer.isNotEmpty)
              Text(piece.composer, style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
            const SizedBox(height: 12),
            if (e == null)
              row('Source', piece.builtIn ? '' : 'Your import (${piece.sourceFormat})')
            else ...[
              row('Licence', e.license, url: e.licenseUrl),
              if (e.source.isNotEmpty) row('About', e.source),
              if (e.sourceUrl.isNotEmpty) row('Source', e.sourceUrl, url: e.sourceUrl),
              if (e.attribution.isNotEmpty) row('Credit', e.attribution),
              if (e.changes.isNotEmpty) row('Changes', e.changes),
            ],
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.tonalIcon(
                key: const Key('saveScore'),
                onPressed: () => _save(context),
                icon: const Icon(Icons.download),
                label: const Text('Save score file'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
