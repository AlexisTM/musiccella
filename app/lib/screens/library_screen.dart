import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:practice_engine/practice_engine.dart' show Difficulty;
import 'package:score_io/score_io.dart';

import '../data/db.dart';
import '../data/library_repository.dart';
import '../session/play_request.dart';
import '../state/providers.dart';
import '../views/fast_scroller.dart';
import 'player_screen.dart';
import 'score_info_sheet.dart';
import 'track_mapping_screen.dart';

const importExtensions = ['mid', 'midi', 'musicxml', 'xml', 'mxl', 'mscz', 'mscx', 'abc'];

enum LibraryCategory {
  all('All', 'Every score', Icons.library_music, Color(0xFF3D7DF5)),
  easy('Easy', 'First pieces', Icons.looks_one_outlined, Color(0xFF2BAE66)),
  medium('Medium', 'Both hands moving', Icons.looks_two_outlined, Color(0xFFE0B020)),
  hard('Hard', 'Faster, fuller, further', Icons.looks_3_outlined, Color(0xFFF08A24)),
  veryHard('Very hard', 'Concert pieces', Icons.local_fire_department_outlined, Color(0xFFE5484D)),
  nursery('Nursery songs', 'Children\'s songs and lullabies', Icons.child_care, Color(0xFFEC6FA8)),
  pop('Pop', 'Hits of their day and new tunes', Icons.mic_external_on, Color(0xFF7C5CFF)),
  folk('Folk', 'Songs from around the world', Icons.public, Color(0xFF1FA39A)),
  dances('Fiddle tunes & dances', 'Jigs, reels, waltzes and polkas', Icons.nightlife, Color(0xFF0E9F8C)),
  holiday('Holiday', 'Carols and winter songs', Icons.ac_unit, Color(0xFFD9453B)),
  hymns('Hymns', 'Four-part hymns and chorales', Icons.church_outlined, Color(0xFF8D6E63)),
  artsongs('Art songs', 'Lieder and mélodies with piano', Icons.record_voice_over_outlined, Color(0xFFB05CC8)),
  baroque('Baroque', 'Bach, Handel, Scarlatti', Icons.account_balance_outlined, Color(0xFF6D5BD0)),
  classical('Classical', 'Haydn, Mozart, Beethoven', Icons.piano, Color(0xFF2E6BD8)),
  romantic('Romantic', 'Chopin, Schumann, Grieg', Icons.favorite_border, Color(0xFFD6457A)),
  modern('Early modern', 'Debussy, Satie, Scriabin', Icons.water_drop_outlined, Color(0xFF2A9BD8)),
  ragtime('Ragtime', 'Joplin and friends', Icons.music_note, Color(0xFFE08A1E)),
  studies('Studies', 'Études for the fingers', Icons.fitness_center, Color(0xFF5E7D8A)),
  blues('Blues & boogie', 'Shuffles, boogies, jazz flavours', Icons.nightlight_round, Color(0xFF3B5BA9)),
  cinematic('Cinematic', 'Film-like and new-age pieces', Icons.movie_outlined, Color(0xFF8E6CEF)),
  imports('Your imports', 'Files you added', Icons.file_open_outlined, Color(0xFF8A8F98));

  const LibraryCategory(this.title, this.subtitle, this.icon, this.colour);
  final String title;
  final String subtitle;
  final IconData icon;
  final Color colour;

  static const levels = [easy, medium, hard, veryHard];
  static const groups = {
    'Songs and tunes': [nursery, pop, folk, dances, holiday, hymns, artsongs],
    'Piano classics': [baroque, classical, romantic, modern, ragtime, studies],
    'New music': [blues, cinematic],
  };
  static List<LibraryCategory> get styles => [for (final g in groups.values) ...g];

  bool contains(Piece p) => switch (this) {
    all => true,
    imports => !p.builtIn,
    easy || medium || hard || veryHard => p.level != null && difficultyOfLevel(p.level!).index == index - easy.index,
    _ => p.style == name,
  };
}

Color difficultyColour(Difficulty d) => LibraryCategory.levels[d.index].colour;

String difficultyName(Difficulty d) => LibraryCategory.levels[d.index].title;

Future<void> _import(BuildContext context, WidgetRef ref) async {
  final picked = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: importExtensions);
  final file = picked.singleOrNull;
  if (file == null) return;
  final String id;
  try {
    id = await ref.read(libraryRepoProvider).import(await file.readAsBytes(), file.name);
  } on Object catch (e) {
    final why = e is ImportException ? e.message : '$e';
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(why.contains(file.name) ? why : 'Could not import ${file.name}: $why')));
    }
    return;
  }
  if (context.mounted) {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => TrackMappingScreen(pieceId: id, firstTime: true)));
  }
}

AppBar _appBar(BuildContext context, String title) => AppBar(
  leading: IconButton(
    icon: const BackButtonIcon(),
    tooltip: MaterialLocalizations.of(context).backButtonTooltip,
    onPressed: () => Navigator.maybePop(context),
  ),
  title: Text(title),
);

/// The first step: which scores to look at, by style or by level.
class LibraryScreen extends ConsumerWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pieces = ref.watch(piecesProvider);
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const BackButtonIcon(),
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          onPressed: () => Navigator.maybePop(context),
        ),
        title: const Text('Library'),
        actions: [
          IconButton(
            key: const Key('searchAll'),
            tooltip: 'Search every score',
            icon: const Icon(Icons.search),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const PieceListScreen(category: LibraryCategory.all, search: true),
              ),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _import(context, ref),
        icon: const Icon(Icons.file_open),
        label: const Text('Import'),
      ),
      body: pieces.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('$e')),
        data: (list) {
          final counts = <LibraryCategory, int>{};
          for (final p in list) {
            for (final c in LibraryCategory.values) {
              if (c.contains(p)) counts[c] = (counts[c] ?? 0) + 1;
            }
          }
          int count(LibraryCategory c) => counts[c] ?? 0;
          final hasImports = count(LibraryCategory.imports) > 0;
          Widget grid(List<LibraryCategory> cats, {bool first = false}) => LayoutBuilder(
            builder: (context, box) {
              final columns = (box.maxWidth / 220).floor().clamp(2, 6);
              const gap = 12.0;
              final w = (box.maxWidth - gap * (columns - 1)) / columns;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final (i, c) in cats.indexed)
                    SizedBox(
                      width: w,
                      height: 104,
                      child: _CategoryCard(
                        category: c,
                        count: count(c),
                        autofocus: first && i == 0,
                        onTap: () =>
                            Navigator.of(context)
                                .push(MaterialPageRoute<void>(builder: (_) => PieceListScreen(category: c))),
                      ),
                    ),
                ],
              );
            },
          );
          final theme = Theme.of(context);
          Widget header(String t) => Padding(
            padding: const EdgeInsets.fromLTRB(4, 20, 4, 10),
            child: Text(t, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          );
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
            children: [
              header('By level'),
              grid([
                LibraryCategory.all,
                ...LibraryCategory.levels,
                if (hasImports) LibraryCategory.imports,
              ], first: true),
              for (final g in LibraryCategory.groups.entries)
                if (g.value.any((c) => count(c) > 0)) ...[
                  header(g.key),
                  grid([
                    for (final c in g.value)
                      if (count(c) > 0) c,
                  ]),
                ],
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 20, 4, 0),
                child: Text(
                  'Every score here is free to play: public domain, openly licensed or written for Musiccella. '
                  'Import MIDI, MusicXML, MuseScore or ABC files to add your own.',
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _CategoryCard extends StatelessWidget {
  const _CategoryCard({required this.category, required this.count, required this.onTap, this.autofocus = false});
  final LibraryCategory category;
  final int count;
  final VoidCallback onTap;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final accent = category.colour;
    return Card(
      key: ValueKey('category-${category.name}'),
      elevation: 0,
      margin: EdgeInsets.zero,
      color: Color.alphaBlend(accent.withValues(alpha: dark ? 0.16 : 0.10), theme.colorScheme.surfaceContainerLow),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: accent.withValues(alpha: dark ? 0.35 : 0.22)),
      ),
      child: InkWell(
        autofocus: autofocus,
        onTap: onTap,
        child: Stack(
          children: [
            Positioned(
              right: -14,
              bottom: -18,
              child: Icon(category.icon, size: 84, color: accent.withValues(alpha: dark ? 0.14 : 0.10)),
            ),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      DecoratedBox(
                        decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(10)),
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child: Icon(category.icon, size: 20, color: Colors.white),
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '$count',
                        style: theme.textTheme.titleMedium?.copyWith(color: accent, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                  const Spacer(),
                  Text(
                    category.title,
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    category.subtitle,
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// What the piece list is ordered by.
enum PieceOrder {
  title('Title', Icons.sort_by_alpha),
  composer('Composer', Icons.person_outline),
  complexity('Complexity', Icons.signal_cellular_alt);

  const PieceOrder(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// The scores of one category, easiest first, with a search on title and composer.
class PieceListScreen extends ConsumerStatefulWidget {
  const PieceListScreen({super.key, required this.category, this.search = false});
  final LibraryCategory category;

  /// Opens with the search field focused.
  final bool search;

  @override
  ConsumerState<PieceListScreen> createState() => _PieceListScreenState();
}

class _PieceListScreenState extends ConsumerState<PieceListScreen> {
  var _query = '';
  final _scroll = ScrollController();

  // Kept for the app's lifetime so every category opens in the order last picked.
  static var _order = PieceOrder.complexity;
  static var _ascending = true;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _pick(PieceOrder order) {
    setState(() {
      _ascending = order == _order ? !_ascending : true;
      _order = order;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  static final _foldMap = {
    for (final (from, to) in const [
      ('àáâãäåāăą', 'a'),
      ('èéêëēėęě', 'e'),
      ('ìíîïīįı', 'i'),
      ('òóôõöøōő', 'o'),
      ('ùúûüūůűų', 'u'),
      ('ýÿ', 'y'),
      ('çćč', 'c'),
      ('ďđ', 'd'),
      ('ğ', 'g'),
      ('ľĺł', 'l'),
      ('ñńň', 'n'),
      ('řŕ', 'r'),
      ('śšşș', 's'),
      ('ťţț', 't'),
      ('źżž', 'z'),
      ('ß', 'ss'),
      ('æ', 'ae'),
      ('œ', 'oe'),
    ])
      for (final c in from.runes) c: to,
  };

  // Folded "title composer" per piece object, so typing does not refold the whole library.
  static final _folded = Expando<String>();

  static String _fold(String s) {
    final out = StringBuffer();
    for (final c in s.toLowerCase().runes) {
      if (c >= 0x300 && c <= 0x36F) continue;
      final to = _foldMap[c];
      to == null ? out.writeCharCode(c) : out.write(to);
    }
    return out.toString();
  }

  static final _titleKey = Expando<String>();
  static final _composerKey = Expando<String>();
  static final _leading = RegExp(r'^[^a-z0-9]+');

  // Folded, with leading quotes and brackets dropped so "(The) Ash Grove" files under A.
  static String _sortKey(String s) => _fold(s).replaceFirst(_leading, '');

  static String _titleOf(Piece p) => _titleKey[p] ??= _sortKey(p.title);
  static String _composerOf(Piece p) => _composerKey[p] ??= _sortKey(p.composer);

  static String _letter(String key) {
    if (key.isEmpty) return '–';
    final c = key.codeUnitAt(0);
    return c >= 0x61 && c <= 0x7A ? String.fromCharCode(c - 0x20) : '#';
  }

  static String _sectionOf(Piece p, PieceOrder order) => switch (order) {
    PieceOrder.title => _letter(_titleOf(p)),
    PieceOrder.composer => _letter(_composerOf(p)),
    PieceOrder.complexity => p.complexity == null ? '–' : '${p.complexity!.floor().clamp(0, 10)}',
  };

  static int _compare(Piece a, Piece b, PieceOrder order, bool ascending) {
    int byTitle() => _titleOf(a).compareTo(_titleOf(b));
    switch (order) {
      case PieceOrder.title:
        final c = byTitle();
        return ascending ? c : -c;
      case PieceOrder.composer:
        // Scores without a composer stay at the end either way.
        final ea = _composerOf(a).isEmpty, eb = _composerOf(b).isEmpty;
        if (ea != eb) return ea ? 1 : -1;
        final c = _composerOf(a).compareTo(_composerOf(b));
        return c != 0 ? (ascending ? c : -c) : byTitle();
      case PieceOrder.complexity:
        if ((a.complexity == null) != (b.complexity == null)) return a.complexity == null ? 1 : -1;
        final c = (a.complexity ?? 0).compareTo(b.complexity ?? 0);
        return c != 0 ? (ascending ? c : -c) : byTitle();
    }
  }

  static List<ScrollSection> _sections(List<Piece> list, PieceOrder order) {
    final out = <ScrollSection>[];
    for (var i = 0; i < list.length; i++) {
      final label = _sectionOf(list[i], order);
      if (out.isEmpty || out.last.label != label) out.add(ScrollSection(label, i));
    }
    return out;
  }

  static Widget _gap(Widget tile) => Padding(padding: const EdgeInsets.only(bottom: 8), child: tile);

  static bool _matches(Piece p, List<String> words) {
    if (words.isEmpty) return true;
    final hay = _folded[p] ??= _fold('${p.title} ${p.composer}');
    return words.every(hay.contains);
  }

  Widget _sortButton() => PopupMenuButton<PieceOrder>(
    key: const Key('librarySort'),
    tooltip: 'Order by ${_order.label.toLowerCase()}, ${_ascending ? 'ascending' : 'descending'}',
    icon: Row(
      mainAxisSize: MainAxisSize.min,
      children: [Icon(_order.icon), Icon(_ascending ? Icons.arrow_upward : Icons.arrow_downward, size: 16)],
    ),
    onSelected: _pick,
    itemBuilder: (_) => [
      for (final o in PieceOrder.values)
        PopupMenuItem(
          key: ValueKey('sort-${o.name}'),
          value: o,
          child: Row(
            children: [
              Icon(o.icon),
              const SizedBox(width: 12),
              Expanded(child: Text(o.label)),
              if (o == _order) Icon(_ascending ? Icons.arrow_upward : Icons.arrow_downward, size: 18),
            ],
          ),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final category = widget.category;
    final pieces = ref.watch(piecesProvider);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: _appBar(context, category.title),
      body: pieces.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('$e')),
        data: (all) {
          final words = _fold(_query).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
          final list = all.where((p) => category.contains(p) && _matches(p, words)).toList()
            ..sort((a, b) => _compare(a, b, _order, _ascending));
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: TextField(
                  key: const Key('librarySearch'),
                  autofocus: widget.search,
                  decoration: InputDecoration(
                    prefixIcon: Icon(Icons.search, color: category.colour),
                    suffixIcon: _sortButton(),
                    hintText: 'Search title or composer',
                    filled: true,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide.none),
                    isDense: true,
                  ),
                  onChanged: (v) => setState(() => _query = v.trim()),
                ),
              ),
              Expanded(
                child: list.isEmpty
                    ? Center(child: Text('Nothing here yet', style: theme.textTheme.bodyLarge))
                    : FastScroller(
                        controller: _scroll,
                        sections: _sections(list, _order),
                        itemCount: list.length,
                        child: ListView.builder(
                          controller: _scroll,
                          padding: const EdgeInsets.fromLTRB(16, 0, FastScroller.gutter + 4, 16),
                          itemCount: list.length,
                          prototypeItem: _gap(_PieceTile(piece: list.first)),
                          itemBuilder: (context, i) =>
                              _gap(_PieceTile(piece: list[i], autofocus: !widget.search && i == 0)),
                        ),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _PieceTile extends ConsumerWidget {
  const _PieceTile({required this.piece, this.autofocus = false});
  final Piece piece;
  final bool autofocus;

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${piece.title}?'),
        content: const Text('The imported file and its settings will be removed.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (sure != true) return;
    try {
      await ref.read(libraryRepoProvider).delete(piece.id);
    } on Object catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not delete ${piece.title}: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final difficulty = piece.level == null ? null : difficultyOfLevel(piece.level!);
    final accent = difficulty == null ? scheme.outline : difficultyColour(difficulty);
    final style = LibraryCategory.styles.where((c) => c.name == piece.style).firstOrNull;
    Widget pill(String text, Color colour, {IconData? icon}) => DecoratedBox(
      decoration: BoxDecoration(color: colour.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[Icon(icon, size: 14, color: colour), const SizedBox(width: 4)],
            Text(
              text,
              style: theme.textTheme.labelMedium?.copyWith(color: colour, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
    return Card(
      key: ValueKey('piece-${piece.id}'),
      elevation: 0,
      margin: EdgeInsets.zero,
      color: scheme.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: accent.withValues(alpha: 0.25)),
      ),
      child: InkWell(
        autofocus: autofocus,
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => PlayerScreen(
              request: PieceRequest(pieceId: piece.id, title: piece.title),
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
          child: Row(
            children: [
              Tooltip(
                message: difficulty == null ? 'Not measured yet' : 'Complexity, ${difficultyName(difficulty)}',
                child: Container(
                  width: 52,
                  height: 52,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(16)),
                  child: Text(
                    piece.complexity?.toStringAsFixed(1) ?? '–',
                    key: ValueKey('complexity-${piece.id}'),
                    style: theme.textTheme.titleMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      piece.title,
                      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      piece.composer.isEmpty ? piece.sourceFormat.toUpperCase() : piece.composer,
                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 6),
                    // One line of pills, clipped, so every tile has the same height and the list can scrub exactly.
                    UnconstrainedBox(
                      alignment: Alignment.centerLeft,
                      constrainedAxis: Axis.vertical,
                      clipBehavior: Clip.hardEdge,
                      child: Row(
                        spacing: 6,
                        children: [
                          if (piece.bpm != null) pill('♩ = ${piece.bpm!.round()}', scheme.primary, icon: Icons.speed),
                          if (difficulty != null) pill(difficultyName(difficulty), accent),
                          if (style != null) pill(style.title, style.colour),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                key: ValueKey('info-${piece.id}'),
                tooltip: 'About this score',
                icon: const Icon(Icons.info_outline),
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  showDragHandle: true,
                  builder: (_) => ScoreInfoSheet(piece: piece),
                ),
              ),
              if (!piece.builtIn)
                IconButton(
                  tooltip: 'Delete',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => _delete(context, ref),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
