import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:instrument_kit/instrument_kit.dart';
import 'package:musiccella/curriculum/course.dart';
import 'package:score_io/score_io.dart';
import 'package:yaml/yaml.dart';

void main() {
  final root = Directory('assets/curriculum');
  final courseIds = [
    for (final id in (loadYaml(File('${root.path}/courses.yaml').readAsStringSync()) as YamlMap)['courses'] as YamlList)
      id as String,
  ];
  final courses = [
    for (final id in courseIds) CurriculumLoader.parseCourse(File('${root.path}/courses/$id.yaml').readAsStringSync()),
  ];
  final course = courses.first;
  final lessonIds = [
    for (final c in courses) ...[...c.lessonIds, ...c.checkupIds],
  ];

  test('courses start with Basics and each has a title and summary', () {
    expect(courseIds.first, 'basics');
    expect(courses.length, greaterThanOrEqualTo(5));
    for (final c in courses) {
      expect(c.title, isNotEmpty);
      expect(c.summary, isNotEmpty, reason: c.id);
      expect(c.lessonIds, isNotEmpty, reason: c.id);
    }
  });

  test('course has six lanes, three check-ups and every lesson file', () {
    expect([for (final l in course.lanes) l.id], ['notes', 'rh', 'lh', 'both', 'rhythm', 'chords']);
    expect(course.checkupIds, hasLength(3));
    expect(course.lessonIds, hasLength(36));
    expect(lessonIds.toSet(), hasLength(lessonIds.length), reason: 'no lesson appears twice, in any course');
    expect(course.lessonIds.first, 'geo-middle-c', reason: 'Continue starts here on a fresh install');
    final onDisk = root.listSync(recursive: true).whereType<File>().where((f) => f.path.contains('/lessons/'));
    expect({for (final f in onDisk) f.uri.pathSegments.last.replaceAll('.yaml', '')}, lessonIds.toSet());
  });

  test('hands together material sits after the single hand lanes', () {
    final firstTogether = course.node('tog-long-bass')!.column;
    for (final id in ['rh-g', 'lh-g', 'alt-taking-turns']) {
      expect(course.node(id)!.column, lessThan(firstTogether), reason: id);
    }
    final firstCheckup = course.node('checkup-c-position')!.column;
    expect(course.node('alt-taking-turns')!.column, greaterThan(firstCheckup));
  });

  test('check-ups have three to five steps', () {
    for (final id in course.checkupIds) {
      final lesson = CurriculumLoader.parseLesson(File('${root.path}/lessons/$id.yaml').readAsStringSync());
      expect(lesson.steps.length, inInclusiveRange(3, 5), reason: id);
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
