import 'package:score_model/score_model.dart';

import 'profile.dart';

enum MidiCalibrationStep { lowest, highest, done }

/// "Press the lowest key", then "press the highest key".
class MidiRangeCalibration {
  MidiCalibrationStep step = MidiCalibrationStep.lowest;
  int? lowest;
  int? highest;
  String? error;

  void onNote(int pitch) {
    error = null;
    switch (step) {
      case MidiCalibrationStep.lowest:
        lowest = pitch;
        step = MidiCalibrationStep.highest;
      case MidiCalibrationStep.highest:
        if (pitch <= lowest! + 11) {
          error = 'That key is not high enough. Press the highest key.';
          return;
        }
        highest = pitch;
        step = MidiCalibrationStep.done;
      case MidiCalibrationStep.done:
        break;
    }
  }

  void restart() {
    step = MidiCalibrationStep.lowest;
    lowest = highest = null;
    error = null;
  }

  PitchRange? get result => step == MidiCalibrationStep.done ? PitchRange(lowest!, highest!) : null;
}

enum MicCalibrationStep { size, lowest, done }

/// Size first (gives the range without listening), then the lowest key as a
/// check, with semitone and octave nudges for what the mic got wrong.
class MicRangeCalibration {
  MicCalibrationStep step = MicCalibrationStep.size;
  int? keys;
  int? detectedLowest;

  void chooseSize(int keyCount) {
    keys = keyCount;
    detectedLowest = KeyboardSizes.rangeFor(keyCount).low;
    step = MicCalibrationStep.lowest;
  }

  /// Latest pitch heard while the user holds the lowest key.
  void onDetected(int pitch) {
    if (step == MicCalibrationStep.lowest) detectedLowest = pitch.clamp(0, 128 - (keys ?? 1));
  }

  void nudge(int semitones) {
    if (detectedLowest == null) return;
    detectedLowest = (detectedLowest! + semitones).clamp(0, 127 - (keys ?? 1) + 1);
  }

  void confirm() {
    if (step == MicCalibrationStep.lowest) step = MicCalibrationStep.done;
  }

  /// Skips the listening check and keeps the standard range for the size.
  void skipCheck() {
    if (keys == null) return;
    detectedLowest = KeyboardSizes.rangeFor(keys!).low;
    step = MicCalibrationStep.done;
  }

  PitchRange? get result {
    if (step != MicCalibrationStep.done || keys == null) return null;
    return PitchRange(detectedLowest!, detectedLowest! + keys! - 1);
  }
}
