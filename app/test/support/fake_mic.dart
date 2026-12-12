import 'dart:async';

import 'package:audio_io/audio_io.dart' show InputGain, MicStream;
import 'package:score_model/score_model.dart';
import 'package:sonivella/state/services.dart';

class FakeMicStream implements MicStream {
  final input = StreamController<NoteInput>.broadcast();
  @override
  Stream<NoteInput> get notes => input.stream;
  @override
  Stream<double> get level => const Stream.empty();
  @override
  bool get isClosed => false;
  @override
  final inputGain = InputGain(sampleRate: 48000);
  @override
  void setInputGain(double? db) => inputGain.manualDb = db;
  @override
  void setExpected(Set<int> pitches) {}
  @override
  void setInstrument(PitchRange range, {required bool polyphonic, double stretchCentsPerOctave = 0}) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A mic that is always allowed and never touches audio; counts opens and closes.
class FakeMic extends MicService {
  FakeMic(super.ref);
  final stream = FakeMicStream();
  var opens = 0, closes = 0;
  @override
  Future<bool> available() async => true;
  @override
  Future<MicAccess> requestAccess() async => MicAccess.granted;
  @override
  Future<MicStream?> open() async {
    opens++;
    return stream;
  }

  @override
  Future<void> close() async => closes++;

  void hear(int pitch, Timestamp at, {bool on = true}) =>
      stream.input.add(NoteInput(pitch: pitch, at: at, on: on, source: 'mic'));
}
