/// Native synth with frame-stamped scheduling and an output-position master
/// clock, microphone capture on the same timeline, harmonic comb pitch
/// salience, an optional multi-pitch network (JIT-MPE), and loopback latency
/// measurement.
library;

export 'src/calibration.dart' show CalibrationException, LoopbackCalibrator, LoopbackResult;
export 'src/clock.dart' show AudioMasterClock, MonotonicMasterClock, monotonicNanos;
export 'src/dsp/multi_pitch.dart'
    show
        MultiPitchBackend,
        MultiPitchCalibration,
        MultiPitchEstimator,
        MultiPitchModel,
        MultiPitchPreference,
        MultiPitchTiming;
export 'src/dsp/onset.dart' show Onset, OnsetDetector;
export 'src/dsp/partials.dart' show Partial, PartialAnalyzer, PartialFit;
export 'src/dsp/pitch_tracker.dart' show PitchAlgorithm, PitchEstimate, PitchTracker;
export 'src/dsp/salience.dart' show RiseAnalysis, SalienceDetector;
export 'src/engine.dart' show AudioEngine, AudioException, AudioTestBackend;
export 'src/mic/input_gain.dart' show InputGain;
export 'src/mic/mic_stream.dart' show MicBlock, MicStream;
export 'src/mic/mono_tracker.dart' show MonophonicNoteTracker;
export 'src/mic/note_detector.dart'
    show DetectedNote, MicDetection, MicResponse, NoteDetector, NoteDetectorTuning, SalienceSettings;
export 'src/mic/tuner.dart' show Tuner, TunerReading;
export 'src/npno.dart' show NpnoFormatException, NpnoLibrary, NpnoStroke;
export 'src/own_sound.dart' show OwnNote, OwnSoundModel;
export 'src/sf2.dart' show Sf2FormatException, Sf2Info, Sf2Preset, Sf2Reader, Sf2Sample, Sf2Writer, Sf2Zone;
export 'src/sound_source.dart'
    show
        InvalidNpnoException,
        InvalidSoundFontException,
        SoundSource,
        SoundSourceException,
        SoundSourceImporter,
        SoundSourceKind,
        UnknownSoundFormatException;
export 'src/synth.dart' show NativeSynth, SoundFontLoadException, SoundFontPreset, Synth, SynthVoice;
