import 'package:flutter/services.dart';
import 'package:practice_engine/practice_engine.dart';
import 'package:yaml/yaml.dart';

enum StepKind { intro, discover, drill, song, rhythm, ear }

class Course {
  Course(this.id, this.title, this.lanes, this.stages, {this.summary = '', this.instruments = const {'piano'}});
  final String id;
  final String title;
  final String summary;

  /// Instrument ids the course is written for; it is offered only to them.
  final Set<String> instruments;
  final List<Lane> lanes;
  final List<Stage> stages;

  /// Every lane lesson and check-up, with its place on the path.
  late final List<PathNode> nodes = _layout();
  late final Map<String, PathNode> _byId = {for (final n in nodes) n.id: n};

  /// Lane lessons in path order: column by column, top lane first.
  Iterable<String> get lessonIds => nodes.where((n) => !n.isCheckup).map((n) => n.id);
  Iterable<String> get checkupIds => nodes.where((n) => n.isCheckup).map((n) => n.id);
  int get columns => nodes.isEmpty ? 0 : nodes.last.column + 1;

  PathNode? node(String id) => _byId[id];

  /// Lane lessons of [lane] from left to right.
  List<PathNode> laneNodes(int lane) => [
    for (final n in nodes)
      if (n.lane == lane) n,
  ];

  List<PathNode> _layout() {
    final out = <PathNode>[];
    var start = 0;
    for (final (si, stage) in stages.indexed) {
      for (var c = 0; c < stage.width; c++) {
        for (final (li, lane) in lanes.indexed) {
          final ids = stage.lessons[lane.id] ?? const [];
          if (c < ids.length) out.add(PathNode(ids[c], start + c, si, lane: li));
        }
      }
      start += stage.width;
      if (stage.checkup case final id?) out.add(PathNode(id, start++, si));
    }
    return out;
  }
}

/// A track trained on its own, such as reading or one hand.
class Lane {
  const Lane(this.id, this.title);
  final String id;
  final String title;
}

/// Lessons laid out per lane, closed by an optional check-up that spans every lane.
class Stage {
  const Stage(this.lessons, {this.checkup});
  final Map<String, List<String>> lessons;
  final String? checkup;

  int get width => lessons.values.fold(0, (w, l) => l.length > w ? l.length : w);
}

class PathNode {
  const PathNode(this.id, this.column, this.stage, {this.lane});
  final String id;
  final int column;
  final int stage;

  /// Index into [Course.lanes]; null for a check-up.
  final int? lane;

  bool get isCheckup => lane == null;
}

class Lesson {
  const Lesson({
    required this.id,
    required this.title,
    required this.summary,
    required this.config,
    required this.steps,
  });

  final String id;
  final String title;
  final String summary;
  final Map<String, Object?> config;
  final List<LessonStep> steps;
}

class LessonStep {
  const LessonStep({
    required this.kind,
    required this.title,
    this.text = '',
    this.abc,
    this.play = const ['rh'],
    this.accompany = const [],
    this.staffRoles,
    this.skills = const [],
    this.stars = const [0.6, 0.8, 0.95],
    this.countInBars = 1,
    this.judgeOrnaments = false,
    this.tempoScale = 1.0,
    this.config = const {},
  });

  final StepKind kind;
  final String title;
  final String text;
  final String? abc;
  final List<String> play;
  final List<String> accompany;
  final List<String>? staffRoles;
  final List<String> skills;
  final List<double> stars;
  final int countInBars;
  final bool judgeOrnaments;
  final double tempoScale;
  final Map<String, Object?> config;

  /// Mode of the step, or of its second phase for ear steps (9.3).
  Mode get mode => switch (kind) {
    StepKind.intro => Mode.listen,
    StepKind.discover || StepKind.ear => Mode.wait,
    StepKind.drill || StepKind.song || StepKind.rhythm => Mode.tempo,
  };

  StepOptions get options => StepOptions(
    anyPitch: kind == StepKind.rhythm,
    hideNotes: kind == StepKind.ear,
    forceJudgeOrnaments: judgeOrnaments,
    stars: StarThresholds(one: stars[0], two: stars[1], three: stars[2]),
    countInBars: countInBars,
  );
}

/// Loads the courses listed in `assets/curriculum/courses.yaml` and their lessons.
class CurriculumLoader {
  CurriculumLoader([AssetBundle? bundle]) : _bundle = bundle ?? rootBundle;
  final AssetBundle _bundle;

  Future<List<String>> courseIds() async {
    final y = loadYaml(await _bundle.loadString('assets/curriculum/courses.yaml')) as YamlMap;
    return [for (final id in y['courses'] as YamlList) id as String];
  }

  Future<Course> course(String id) async => parseCourse(await _bundle.loadString('assets/curriculum/courses/$id.yaml'));

  Future<List<Course>> courses() async => Future.wait([for (final id in await courseIds()) course(id)]);

  static Course parseCourse(String text) {
    final y = loadYaml(text) as YamlMap;
    final lanes = [for (final l in y['lanes'] as YamlList) Lane(l['id'] as String, l['title'] as String)];
    final laneIds = {for (final l in lanes) l.id};
    final stages = <Stage>[];
    for (final s in y['stages'] as YamlList) {
      final lessons = <String, List<String>>{};
      for (final MapEntry(:key, :value) in (s['lessons'] as YamlMap? ?? YamlMap()).entries) {
        if (!laneIds.contains(key)) throw FormatException('Unknown lane "$key" in ${y['id']}');
        lessons[key as String] = [for (final l in value as YamlList) l as String];
      }
      stages.add(Stage(lessons, checkup: s['checkup'] as String?));
    }
    final instruments = y['instruments'] as YamlList?;
    return Course(
      y['id'] as String,
      y['title'] as String,
      lanes,
      stages,
      summary: y['summary'] as String? ?? '',
      instruments: instruments == null ? const {'piano'} : {for (final i in instruments) i as String},
    );
  }

  Future<Lesson> lesson(String id) async => parseLesson(await _bundle.loadString('assets/curriculum/lessons/$id.yaml'));

  static Lesson parseLesson(String text) {
    final y = loadYaml(text) as YamlMap;
    return Lesson(
      id: y['id'] as String,
      title: y['title'] as String,
      summary: y['summary'] as String? ?? '',
      config: _plain(y['config']) as Map<String, Object?>? ?? const {},
      steps: [for (final s in y['steps'] as YamlList) _step(s as YamlMap)],
    );
  }

  static LessonStep _step(YamlMap s) {
    List<String> strings(Object? v, List<String> fallback) =>
        v == null ? fallback : [for (final e in v as YamlList) e.toString()];
    final stars = s['stars'] == null
        ? const [0.6, 0.8, 0.95]
        : [for (final e in s['stars'] as YamlList) (e as num).toDouble()];
    return LessonStep(
      kind: StepKind.values.byName(s['kind'] as String),
      title: s['title'] as String? ?? '',
      text: (s['text'] as String? ?? '').trim(),
      abc: s['abc'] as String?,
      play: strings(s['play'], const ['rh']),
      accompany: strings(s['accompany'], const []),
      staffRoles: s['staffRoles'] == null ? null : strings(s['staffRoles'], const []),
      skills: strings(s['skills'], const []),
      stars: stars,
      countInBars: s['countInBars'] as int? ?? 1,
      judgeOrnaments: s['judgeOrnaments'] as bool? ?? false,
      tempoScale: (s['tempoScale'] as num?)?.toDouble() ?? 1.0,
      config: _plain(s['config']) as Map<String, Object?>? ?? const {},
    );
  }

  static Object? _plain(Object? v) => switch (v) {
    final YamlMap m => {for (final e in m.entries) e.key.toString(): _plain(e.value)},
    final YamlList l => [for (final e in l) _plain(e)],
    _ => v,
  };
}

class LibraryEntry {
  const LibraryEntry({
    required this.id,
    required this.title,
    required this.composer,
    required this.file,
    required this.style,
    required this.bpm,
    required this.complexity,
    this.license = 'public domain',
    this.source = '',
    this.licenseUrl = '',
    this.sourceUrl = '',
    this.attribution = '',
    this.changes = '',
  });
  final String id;
  final String title;
  final String composer;
  final String file;
  final String style;

  /// Written tempo in quarter notes per minute, checked against the file by test/library_test.dart.
  final double bpm;

  /// 1 to 10, checked against the file by test/library_test.dart.
  final double complexity;
  final String license;

  /// Where the score comes from: composer, dates, edition.
  final String source;
  final String licenseUrl;

  /// The edition the notes came from, empty when written for Musiccella or from memory.
  final String sourceUrl;

  /// The credit the licence asks for, copyright line included.
  final String attribution;

  /// What Musiccella changed from the source.
  final String changes;

  /// Free of any condition: public domain or CC0.
  bool get unconditional {
    final l = license.toLowerCase();
    return l.contains('public domain') || l.startsWith('cc0');
  }
}

const libraryIndexAsset = 'assets/library/index.yaml';

Future<List<LibraryEntry>> loadLibraryIndex([AssetBundle? bundle]) async =>
    parseLibraryIndex(await (bundle ?? rootBundle).loadString(libraryIndexAsset));

List<LibraryEntry> parseLibraryIndex(String text) {
  final y = loadYaml(text);
  final list = y is YamlMap ? y['pieces'] as YamlList : y as YamlList;
  return [
    for (final e in list)
      LibraryEntry(
        id: e['id'] as String,
        title: e['title'] as String,
        composer: e['composer'] as String? ?? '',
        file: e['file'] as String,
        style: e['style'] as String,
        bpm: (e['bpm'] as num).toDouble(),
        complexity: (e['complexity'] as num).toDouble(),
        license: e['license'] as String? ?? 'public domain',
        source: e['source'] as String? ?? '',
        licenseUrl: e['license_url'] as String? ?? '',
        sourceUrl: e['source_url'] as String? ?? '',
        attribution: e['attribution'] as String? ?? '',
        changes: e['changes'] as String? ?? '',
      ),
  ];
}
