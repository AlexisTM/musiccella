import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:musiccella/data/db.dart';
import 'package:musiccella/data/library_repository.dart';
import 'package:musiccella/screens/library_screen.dart';
import 'package:musiccella/state/providers.dart';
import 'package:practice_engine/practice_engine.dart';
import 'package:score_io/score_io.dart';
import 'package:yaml/yaml.dart';

final _styles = {for (final c in LibraryCategory.styles) c.name};

List<YamlMap> _index() => [
  for (final e in (loadYaml(File('assets/library/index.yaml').readAsStringSync()) as YamlMap)['pieces'] as YamlList)
    e as YamlMap,
];

void main() {
  group('the library index', () {
    final entries = _index();

    test('names every score once, with a style, a licence and why it is free', () {
      expect(entries.map((e) => e['id']).toSet(), hasLength(entries.length));
      expect(entries.map((e) => e['file']).toSet(), hasLength(entries.length));
      for (final e in entries) {
        expect(_styles, contains(e['style']), reason: '${e['id']} style');
        expect(e['license'], isNotEmpty, reason: '${e['id']} license');
        expect(e['source'], isNotEmpty, reason: '${e['id']} source');
        expect(File('assets/library/${e['file']}').existsSync(), isTrue, reason: '${e['file']}');
      }
      final files = Directory('assets/library')
          .listSync(recursive: true)
          .whereType<File>()
          .map((f) => f.path.replaceFirst('assets/library/', ''))
          .where((n) => !n.startsWith('batches/') && !n.endsWith('.yaml'));
      expect(files.toSet(), entries.map((e) => e['file']).toSet(), reason: 'every score file is indexed');
    });

    test('licenses each score under terms the app can honour, with credit, link and changes', () {
      const urls = {
        'public domain': 'https://creativecommons.org/publicdomain/mark/1.0/',
        'CC0 1.0': 'https://creativecommons.org/publicdomain/zero/1.0/',
        'CC BY 3.0': 'https://creativecommons.org/licenses/by/3.0/',
        'CC BY 4.0': 'https://creativecommons.org/licenses/by/4.0/',
        'CC BY-SA 2.5': 'https://creativecommons.org/licenses/by-sa/2.5/',
        'CC BY-SA 3.0': 'https://creativecommons.org/licenses/by-sa/3.0/',
        'CC BY-SA 4.0': 'https://creativecommons.org/licenses/by-sa/4.0/',
      };
      final wrong = <String>[];
      for (final e in entries) {
        final id = e['id'];
        final license = e['license'] as String;
        if (!urls.containsKey(license)) {
          wrong.add('$id: licence "$license" is not one the library accepts');
          continue;
        }
        if (e['license_url'] != urls[license]) wrong.add('$id: license_url should be ${urls[license]}');
        for (final k in ['source_url', 'attribution', 'changes']) {
          if (e[k] is! String) wrong.add('$id: no $k');
        }
        if (!license.startsWith('CC BY')) continue;
        for (final k in ['source_url', 'attribution', 'changes']) {
          if ((e[k] as String? ?? '').isEmpty) wrong.add('$id: $license needs $k');
        }
        if (license.startsWith('CC BY-SA') &&
            !(e['changes'] as String? ?? '').endsWith('These changes are shared under the same licence.')) {
          wrong.add('$id: share-alike changes must say they are shared under the same licence');
        }
        final file = File('assets/library/${e['file']}');
        final text = file.path.endsWith('.abc') ? file.readAsStringSync() : latin1.decode(file.readAsBytesSync());
        if (!text.contains(license) || !text.contains(urls[license]!)) {
          wrong.add('$id: the file does not carry its licence notice');
        }
      }
      expect(wrong, isEmpty);
    });

    test('has each score\'s written tempo and complexity (dart run tool/check_scores.dart --write)', () {
      final wrong = <String>[];
      for (final e in entries) {
        final file = e['file'] as String;
        final score = ImportRegistry().read(File('assets/library/$file').readAsBytesSync(), file.split('/').last);
        final bpm = (score.tempoMap.changes.first.bpm * 10).round() / 10;
        final c = Complexity.of(score).score;
        if (e['bpm'] != bpm || e['complexity'] != c) wrong.add('${e['id']}: bpm $bpm, complexity $c');
      }
      expect(wrong, isEmpty);
    });

    test('has scores at every level, each in a style the library shows', () {
      final levels = entries.map((e) => Complexity.band((e['complexity'] as num).toDouble())).toSet();
      expect(levels, Difficulty.values.toSet());
      expect(_styles, containsAll(entries.map((e) => e['style']).toSet()));
    });
  });

  group('built-in scores', () {
    setUp(rootBundle.clear);

    testWidgets('are seeded with style, tempo and complexity and read fresh each run', (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final storage = Directory.systemTemp.createTempSync('library_test');
      addTearDown(() => storage.deleteSync(recursive: true));
      final repo = LibraryRepository(db, storage);
      await tester.runAsync(() async {
        await repo.seedBuiltIns();
        final row = await (db.select(db.pieces)..where((t) => t.id.equals('lib:twinkle-twinkle'))).getSingle();
        expect(row.style, 'nursery');
        expect(row.bpm, 96);
        expect(row.complexity, isNotNull);
        expect(row.level, levelOf(row.complexity!));
        await repo.load('lib:twinkle-twinkle');
        final after = await (db.select(db.pieces)..where((t) => t.id.equals('lib:twinkle-twinkle'))).getSingle();
        expect(after.cachePath, isNull, reason: 'no disk cache to go stale after an update');

        await db
            .into(db.pieces)
            .insert(
              PiecesCompanion.insert(
                id: 'lib:gone',
                title: 'Gone',
                sourceFormat: 'abc',
                originalPath: 'asset:assets/library/gone.abc',
                builtIn: const Value(true),
                importedAt: DateTime(2000),
              ),
            );
        await repo.seedBuiltIns();
        expect(
          await (db.select(db.pieces)..where((t) => t.id.equals('lib:gone'))).getSingleOrNull(),
          isNotNull,
          reason: 'an unchanged index is not written again',
        );
        await db.putSetting('libraryIndex', 'older');
        await repo.seedBuiltIns();
        expect(
          await (db.select(db.pieces)..where((t) => t.id.equals('lib:gone'))).getSingleOrNull(),
          isNull,
          reason: 'a built-in the new index no longer lists is dropped',
        );
      });
    });

    testWidgets('the library opens on categories, and a level lists its scores easiest first', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final storage = Directory.systemTemp.createTempSync('library_test');
      addTearDown(() => storage.deleteSync(recursive: true));
      // Seeding a thousand rows needs real time, so it runs before the widgets, which get the rows as they are.
      late List<Piece> rows;
      await tester.runAsync(() async {
        await LibraryRepository(db, storage).seedBuiltIns();
        rows = await db.select(db.pieces).get();
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            storageDirProvider.overrideWithValue(storage),
            piecesProvider.overrideWith((ref) => Stream.value(rows)),
          ],
          child: const MaterialApp(home: LibraryScreen()),
        ),
      );
      await tester.pumpAndSettle();
      for (final c in ['all', 'easy', 'medium', 'hard', 'veryHard', 'nursery', 'pop', 'classical']) {
        expect(find.byKey(ValueKey('category-$c')), findsOneWidget, reason: c);
      }
      expect(find.byKey(const ValueKey('category-imports')), findsNothing, reason: 'no imports yet');

      await tester.tap(find.byKey(const ValueKey('category-easy')));
      await tester.pumpAndSettle();
      expect(find.text('Easy'), findsWidgets);
      final complexity = {for (final r in rows) r.id: r.complexity};
      final values = [
        for (final w in tester.widgetList<Text>(
          find.descendant(
            of: find.byType(PieceListScreen),
            matching: find.byWidgetPredicate(
              (w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('complexity-'),
            ),
          ),
        ))
          complexity[(w.key! as ValueKey<String>).value.substring('complexity-'.length)]!,
      ];
      expect(values, isNotEmpty);
      expect(values, orderedEquals([...values]..sort()));
      expect(values.every((v) => v < Complexity.bands.first), isTrue);
      expect(find.textContaining('♩ = '), findsWidgets);
      expect(
        find.byTooltip('About this score'),
        findsNWidgets(find.byType(Card).evaluate().length),
        reason: 'every score in the list has its information button',
      );
    });

    testWidgets('the list orders by title, composer or complexity and scrubs by section', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final storage = Directory.systemTemp.createTempSync('library_order_test');
      addTearDown(() => storage.deleteSync(recursive: true));
      late List<Piece> rows;
      await tester.runAsync(() async {
        await LibraryRepository(db, storage).seedBuiltIns();
        rows = await db.select(db.pieces).get();
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            storageDirProvider.overrideWithValue(storage),
            piecesProvider.overrideWith((ref) => Stream.value(rows)),
          ],
          child: const MaterialApp(home: PieceListScreen(category: LibraryCategory.all)),
        ),
      );
      await tester.pumpAndSettle();
      final byId = {for (final r in rows) r.id: r};

      List<Piece> shown() {
        final cards = find.byWidgetPredicate(
          (w) => w is Card && w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('piece-'),
        );
        final els = cards.evaluate().toList()
          ..sort(
            (a, b) =>
                tester.getTopLeft(find.byWidget(a.widget)).dy.compareTo(tester.getTopLeft(find.byWidget(b.widget)).dy),
          );
        return [for (final e in els) byId[(e.widget.key! as ValueKey<String>).value.substring('piece-'.length)]!];
      }

      Future<void> order(String name) async {
        await tester.tap(find.byKey(const Key('librarySort')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(ValueKey('sort-$name')));
        await tester.pumpAndSettle();
      }

      String first(String s) => s.toLowerCase().replaceFirst(RegExp(r'^[^a-z0-9]+'), '');

      final easiest = shown();
      expect([for (final p in easiest) p.complexity!], orderedEquals([...easiest.map((p) => p.complexity!)]..sort()));

      await order('title');
      final az = [for (final p in shown()) first(p.title)];
      expect(az.first.compareTo(az.last), lessThanOrEqualTo(0), reason: 'titles A to Z');
      expect(az.first.compareTo('b'), lessThan(0), reason: 'the list starts at the top of the alphabet');

      await order('title');
      final za = [for (final p in shown()) first(p.title)];
      expect(za.first.compareTo(za.last), greaterThanOrEqualTo(0), reason: 'tapping the same order flips it');

      await order('composer');
      final composers = [for (final p in shown()) first(p.composer)];
      expect(composers, orderedEquals([...composers]..sort()), reason: 'composers A to Z');

      // Scrubbing halfway shows the bubble and only letters some title starts with.
      await order('title');
      final scroller = find.byKey(const Key('fastScroller'));
      final box = tester.getRect(scroller);
      final drag = await tester.startGesture(box.center.translate(0, -box.height / 2 + 14));
      await drag.moveTo(box.center);
      await tester.pump();
      expect(find.byKey(const Key('fastScrollerBubble')), findsOneWidget);
      final present = {for (final r in rows) first(r.title)}.map((t) => t.isEmpty ? '–' : t[0]).map((c) {
        final u = c.codeUnitAt(0);
        return u >= 0x61 && u <= 0x7A ? c.toUpperCase() : '#';
      }).toSet();
      for (final c in 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'.split('')) {
        if (!present.contains(c)) expect(find.text(c), findsNothing, reason: 'no title starts with $c');
      }
      final top = shown().first;
      expect(first(top.title).compareTo(az.first), greaterThan(0), reason: 'the list jumped into the middle');
      await drag.up();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(find.byKey(const Key('fastScrollerBubble')), findsNothing, reason: 'labels fade once idle');
    });
  });
}
