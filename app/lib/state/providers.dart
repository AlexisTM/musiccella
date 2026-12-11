import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:practice_engine/practice_engine.dart';

import '../curriculum/course.dart';
import '../curriculum/progress.dart';
import '../data/db.dart';
import '../data/library_repository.dart';
import '../data/repositories.dart';
import '../platform/device_info.dart';

final deviceInfoProvider = Provider<DeviceInfo>((ref) => DeviceInfo.desktop);
final databaseProvider = Provider<AppDatabase>((ref) => throw StateError('database not provided'));
final storageDirProvider = Provider<Directory>((ref) => throw StateError('storage not provided'));

final libraryRepoProvider = Provider<LibraryRepository>((ref) {
  final repo = LibraryRepository(ref.watch(databaseProvider), ref.watch(storageDirProvider));
  return repo;
});
final presetRepoProvider = Provider((ref) => PresetRepository(ref.watch(databaseProvider)));
final instrumentRepoProvider = Provider((ref) => InstrumentRepository(ref.watch(databaseProvider)));
final latencyRepoProvider = Provider((ref) => LatencyRepository(ref.watch(databaseProvider)));
final progressRepoProvider = Provider((ref) => ProgressRepository(ref.watch(databaseProvider)));

final coursesProvider = FutureProvider<List<Course>>((ref) => CurriculumLoader().courses());

/// A course by id; the first listed course when [id] is null or unknown.
final courseByIdProvider = FutureProvider.family<Course, String?>((ref, id) async {
  final all = await ref.watch(coursesProvider.future);
  return id == null ? all.first : all.firstWhere((c) => c.id == id, orElse: () => all.first);
});

/// The course a new learner starts with.
final courseProvider = FutureProvider<Course>((ref) => ref.watch(courseByIdProvider(null).future));
final lessonProvider = FutureProvider.family<Lesson, String>((ref, id) => CurriculumLoader().lesson(id));

/// The built-in library's index, by piece id as stored in the database.
final libraryIndexProvider = FutureProvider<Map<String, LibraryEntry>>(
  (ref) async => {for (final e in await loadLibraryIndex()) 'lib:${e.id}': e},
);

final piecesProvider = StreamProvider<List<Piece>>((ref) async* {
  final repo = ref.watch(libraryRepoProvider);
  await repo.seedBuiltIns();
  unawaited(repo.measureImports().catchError((Object e) => debugPrint('measureImports failed: $e')));
  yield* repo.watchPieces();
});

final lessonStarsProvider = StreamProvider<Map<String, int>>(
  (ref) => ref.watch(progressRepoProvider).watchLessonStars(),
);

/// Every lesson and check-up of one course (the first when null), by id.
final courseLessonsForProvider = FutureProvider.family<Map<String, Lesson>, String?>((ref, id) async {
  final course = await ref.watch(courseByIdProvider(id).future);
  final ids = [...course.lessonIds, ...course.checkupIds];
  final lessons = await Future.wait([for (final id in ids) ref.watch(lessonProvider(id).future)]);
  return {for (final l in lessons) l.id: l};
});

final courseLessonsProvider = FutureProvider<Map<String, Lesson>>(
  (ref) => ref.watch(courseLessonsForProvider(null).future),
);

/// Lessons of every course, by id, for showing titles anywhere.
final allLessonsProvider = FutureProvider<Map<String, Lesson>>((ref) async {
  final courses = await ref.watch(coursesProvider.future);
  final maps = await Future.wait([for (final c in courses) ref.watch(courseLessonsForProvider(c.id).future)]);
  return {for (final m in maps) ...m};
});

final courseProgressForProvider = FutureProvider.family<CourseProgress, String?>((ref, id) async {
  final course = await ref.watch(courseByIdProvider(id).future);
  final lessons = await ref.watch(courseLessonsForProvider(id).future);
  final stars = await ref.watch(lessonStarsProvider.future);
  return CourseProgress.of(course, stars, {for (final l in lessons.values) l.id: l.steps.length});
});

final courseProgressProvider = FutureProvider<CourseProgress>(
  (ref) => ref.watch(courseProgressForProvider(null).future),
);

final recentSessionsProvider = StreamProvider<List<Session>>((ref) => ref.watch(progressRepoProvider).watchRecent());

final masteryProvider = FutureProvider<Map<String, SkillMastery>>((ref) {
  ref.watch(recentSessionsProvider);
  return ref.watch(progressRepoProvider).mastery();
});

final presetsProvider = StreamProvider<List<(String, SessionConfig)>>(
  (ref) => ref.watch(presetRepoProvider).watchPresets(),
);
