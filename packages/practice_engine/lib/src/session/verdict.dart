import 'package:score_model/score_model.dart';

enum TransportState { stopped, countIn, running, waiting, paused, finished }

enum PitchVerdict { ok, wrongOctave, wrong, notJudged }

enum OnsetVerdict { perfect, early, late, missed }

enum HoldVerdict { ok, short, notJudged }

class NoteVerdict {
  const NoteVerdict({
    required this.note,
    required this.pitch,
    required this.onset,
    required this.hold,
    this.offset,
    this.playedPitch,
    this.holdPending = false,
  });

  final NoteEventId note;
  final PitchVerdict pitch;
  final OnsetVerdict onset;
  final HoldVerdict hold;

  /// Played minus expected time; negative is early.
  final Duration? offset;
  final int? playedPitch;

  /// The key is still down: [hold] will be judged later.
  final bool holdPending;

  NoteVerdict withHold(HoldVerdict h) =>
      NoteVerdict(note: note, pitch: pitch, onset: onset, hold: h, offset: offset, playedPitch: playedPitch);

  @override
  bool operator ==(Object other) =>
      other is NoteVerdict &&
      other.note == note &&
      other.pitch == pitch &&
      other.onset == onset &&
      other.hold == hold &&
      other.offset == offset &&
      other.playedPitch == playedPitch &&
      other.holdPending == holdPending;

  @override
  int get hashCode => Object.hash(note, pitch, onset, hold, offset, playedPitch, holdPending);

  @override
  String toString() =>
      'NoteVerdict(#$note ${pitch.name} ${onset.name} ${hold.name}'
      '${holdPending ? '?' : ''}${offset == null ? '' : ' ${offset!.inMilliseconds}ms'}'
      '${playedPitch == null ? '' : ' played $playedPitch'})';
}

/// One judged note as it was written, presented and played (10.1).
class RecordedNote {
  const RecordedNote({
    required this.note,
    required this.originalPitch,
    required this.presentedPitch,
    required this.playedPitch,
    required this.verdict,
  });

  final NoteEventId note;
  final int originalPitch;
  final int presentedPitch;
  final int? playedPitch;
  final NoteVerdict verdict;
}

class SessionResult {
  const SessionResult({
    required this.accuracy,
    required this.timingHistogram,
    required this.verdicts,
    required this.stars,
    required this.extras,
    required this.recording,
  });

  /// 0..1. Wait: groups satisfied first try. Tempo: correct / (expected + extra).
  final double accuracy;

  /// Onset offset bucket in ms (10 ms wide, centred) to count.
  final Map<int, int> timingHistogram;
  final List<NoteVerdict> verdicts;
  final int stars;
  final int extras;
  final List<RecordedNote> recording;
}

sealed class FeedbackEvent {
  const FeedbackEvent();
}

class NoteJudged extends FeedbackEvent {
  const NoteJudged(this.verdict);
  final NoteVerdict verdict;

  @override
  String toString() => 'NoteJudged($verdict)';
}

class WrongNote extends FeedbackEvent {
  const WrongNote(this.pitch, this.certainty, this.at);
  final int? pitch;
  final InputCertainty certainty;
  final Timestamp at;

  @override
  String toString() => 'WrongNote($pitch ${certainty.name})';
}

class GroupSatisfied extends FeedbackEvent {
  const GroupSatisfied(this.groupIndex, this.firstTry);
  final int groupIndex;
  final bool firstTry;

  @override
  String toString() => 'GroupSatisfied($groupIndex firstTry: $firstTry)';
}

class GroupRevealed extends FeedbackEvent {
  const GroupRevealed(this.groupIndex);
  final int groupIndex;

  @override
  String toString() => 'GroupRevealed($groupIndex)';
}

enum TempoChangeReason { user, trainer }

/// The tempo scale changed while the session was set up or running.
class TempoChanged extends FeedbackEvent {
  const TempoChanged(this.scale, this.reason);
  final double scale;
  final TempoChangeReason reason;

  @override
  String toString() => 'TempoChanged($scale ${reason.name})';
}

class Finished extends FeedbackEvent {
  const Finished(this.result);
  final SessionResult result;

  @override
  String toString() => 'Finished(${result.accuracy})';
}
