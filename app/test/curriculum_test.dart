import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:instrument_kit/instrument_kit.dart';
import 'package:piano/curriculum/course.dart';
import 'package:score_io/score_io.dart';
import 'package:yaml/yaml.dart';

void main() {
  final root = Directory('assets/curriculum');
  final course = loadYaml(File('${root.path}/course.yaml').readAsStringSync()) as YamlMap;
  final lessonIds = [
    for (final u in course['units'] as YamlList)
      for (final l in u['lessons'] as YamlList) l as String,
  ];

  test('course lists nine units and every lesson file exists', () {
    expect((course['units'] as YamlList).length, 9);
    for (final id in lessonIds) {
      expect(File('${root.path}/lessons/$id.yaml').existsSync(), isTrue, reason: id);
    }
  });

  for (final id in lessonIds) {
    test('lesson $id imports and assigns the roles it plays', () {
      final lesson = CurriculumLoader.parseLesson(File('${root.path}/lessons/$id.yaml').readAsStringSync());
      expect(lesson.steps.last.kind, StepKind.song, reason: 'every lesson ends with a song');
      for (final (i, step) in lesson.steps.indexed) {
        final abc = step.abc;
        expect(abc, isNotNull, reason: '$id step $i has no abc');
        final score = AbcImporter().read(Uint8List.fromList(utf8.encode(abc!)), name: 'step.abc');
        expect(score.parts, isNotEmpty);
        final part = score.parts.first;
        expect(part.notes, isNotEmpty, reason: '$id step $i has no notes');
        final assigned = const RoleAssigner().assign(
          score,
          Profiles.piano(),
          staffRoles: step.staffRoles == null ? null : {part.id: step.staffRoles!},
        );
        final roles = assigned.parts.first.notes.map((n) => n.role).toSet();
        for (final r in step.play) {
          expect(roles, contains(r), reason: '$id step $i plays $r but the tune has no $r notes');
        }
        expect(step.stars, hasLength(3));
      }
    });
  }

  test('library pieces all import', () {
    final index = loadYaml(File('assets/library/index.yaml').readAsStringSync());
    final list = index is YamlMap ? index['pieces'] as YamlList : index as YamlList;
    expect(list.length, greaterThanOrEqualTo(12));
    for (final e in list) {
      final bytes = File('assets/library/${e['file']}').readAsBytesSync();
      final score = ImportRegistry().read(bytes, e['file'] as String);
      expect(score.parts.expand((p) => p.notes), isNotEmpty, reason: e['file'] as String);
    }
  });
}
