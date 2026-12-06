import 'package:score_model/score_model.dart';

import '../curriculum/course.dart';

sealed class PlayRequest {
  const PlayRequest();
  String get title;
}

class LessonStepRequest extends PlayRequest {
  const LessonStepRequest(this.lesson, this.stepIndex);
  final Lesson lesson;
  final int stepIndex;

  LessonStep get step => lesson.steps[stepIndex];
  bool get hasNext => stepIndex + 1 < lesson.steps.length;
  LessonStepRequest get next => LessonStepRequest(lesson, stepIndex + 1);

  @override
  String get title => step.title.isEmpty ? lesson.title : step.title;
}

class PieceRequest extends PlayRequest {
  const PieceRequest({required this.pieceId, required this.title});
  final String pieceId;
  @override
  final String title;
}

class DrillRequest extends PlayRequest {
  const DrillRequest({required this.score, required this.title, required this.skills, required this.role});
  final Score score;
  @override
  final String title;
  final List<String> skills;
  final RoleId role;
}
