import 'dart:io';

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

final courseProvider = FutureProvider<Course>((ref) => CurriculumLoader().course());
final lessonProvider = FutureProvider.family<Lesson, String>((ref, id) => CurriculumLoader().lesson(id));

final piecesProvider = StreamProvider<List<Piece>>((ref) async* {
  final repo = ref.watch(libraryRepoProvider);
  await repo.seedBuiltIns();
  yield* repo.watchPieces();
});

final lessonStarsProvider = StreamProvider<Map<String, int>>(
  (ref) => ref.watch(progressRepoProvider).watchLessonStars(),
);

/// Every lesson and check-up on the course path, by id.
final courseLessonsProvider = FutureProvider<Map<String, Lesson>>((ref) async {
  final course = await ref.watch(courseProvider.future);
  final ids = [...course.lessonIds, ...course.checkupIds];
  final lessons = await Future.wait([for (final id in ids) ref.watch(lessonProvider(id).future)]);
  return {for (final l in lessons) l.id: l};
});

final courseProgressProvider = FutureProvider<CourseProgress>((ref) async {
  final course = await ref.watch(courseProvider.future);
  final lessons = await ref.watch(courseLessonsProvider.future);
  final stars = await ref.watch(lessonStarsProvider.future);
  return CourseProgress.of(course, stars, {for (final l in lessons.values) l.id: l.steps.length});
});

final recentSessionsProvider = StreamProvider<List<Session>>((ref) => ref.watch(progressRepoProvider).watchRecent());

final masteryProvider = FutureProvider<Map<String, SkillMastery>>((ref) {
  ref.watch(recentSessionsProvider);
  return ref.watch(progressRepoProvider).mastery();
});

final presetsProvider = StreamProvider<List<(String, SessionConfig)>>(
  (ref) => ref.watch(presetRepoProvider).watchPresets(),
);
