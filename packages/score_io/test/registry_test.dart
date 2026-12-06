import 'dart:convert';
import 'dart:typed_data';

import 'package:score_io/score_io.dart';
import 'package:score_model/score_model.dart';
import 'package:test/test.dart';

import 'support/normalize.dart';

void main() {
  final registry = ImportRegistry();

  test('picks the importer by content and name', () {
    expect(registry.read(fixture('golden.abc'), 'golden.abc').meta.source, SourceFormat.abc);
    expect(registry.read(fixture('golden.musicxml'), 'golden.xml').meta.source, SourceFormat.musicXml);
    expect(registry.read(fixture('golden.mxl'), 'golden.mxl').meta.source, SourceFormat.musicXml);
    expect(registry.read(fixture('golden.mscz'), 'golden.mscz').meta.source, SourceFormat.museScore);
    expect(registry.read(fixture('golden_v4.mscx'), 'renamed.xml').meta.source, SourceFormat.museScore);
    final midi = const MidiExporter().write(registry.read(fixture('golden.abc'), 'g.abc'));
    expect(registry.read(midi, 'song.midi').meta.source, SourceFormat.midi);
  });

  test('unknown files and broken content raise ImportException with a message', () {
    expect(
      () => registry.read(Uint8List.fromList([0, 1, 2]), 'x.png'),
      throwsA(isA<ImportException>().having((e) => e.message, 'message', contains('x.png'))),
    );
    expect(
      () => registry.read(Uint8List.fromList(utf8.encode('<score-partwise><part')), 'a.musicxml'),
      throwsA(isA<ImportException>()),
    );
    expect(
      () => registry.read(Uint8List.fromList(utf8.encode('MThd garbage')), 'a.mid'),
      throwsA(isA<ImportException>()),
    );
  });

  test('a custom importer list is honoured', () {
    final only = ImportRegistry([AbcImporter(tune: 0)]);
    expect(() => only.read(fixture('golden.musicxml'), 'golden.musicxml'), throwsA(isA<ImportException>()));
  });
}
