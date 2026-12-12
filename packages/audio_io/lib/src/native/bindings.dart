@DefaultAsset('package:audio_io/src/native/bindings.dart')
library;

import 'dart:ffi';

const evNoteOn = 1;
const evNoteOff = 2;
const evCc = 3;
const evAllOff = 4;
const evClick = 5;
const evPreset = 6;
const evPitchBend = 7;
const evCancelAfter = 8;

const flagOffline = 1;
const flagNullBackend = 2;

const latencyNone = 0;
const latencyAAudio = 1;
const latencyApple = 2;
const latencyBuffer = 3;
const latencyExact = 4;

final class AiClock extends Struct {
  @Double()
  external double anchorFrame;
  @Int64()
  external int anchorNs;
  @Int64()
  external int callbackFrame;
  @Int64()
  external int callbackNs;
  @Int64()
  external int outputLatencyNs;
  @Int64()
  external int callbacks;
  @Int64()
  external int gaps;
  @Int32()
  external int sampleRate;
  @Int32()
  external int latencySource;
}

final class AiMicInfo extends Struct {
  @Int64()
  external int captured;
  @Int64()
  external int dropped;
  @Int64()
  external int inputLatencyNs;
  @Double()
  external double timelineOffset;
  @Int32()
  external int latencySource;
  @Int32()
  external int running;
}

final class AiEngine extends Opaque {}

@Native<Int64 Function()>(symbol: 'ai_monotonic_ns', isLeaf: true)
external int aiMonotonicNs();

@Native<Pointer<AiEngine> Function(Int32, Int32, Int32)>(symbol: 'ai_engine_create')
external Pointer<AiEngine> aiEngineCreate(int sampleRate, int periodFrames, int flags);

@Native<Int32 Function(Pointer<AiEngine>)>(symbol: 'ai_engine_start')
external int aiEngineStart(Pointer<AiEngine> e);

@Native<Void Function(Pointer<AiEngine>)>(symbol: 'ai_engine_destroy')
external void aiEngineDestroy(Pointer<AiEngine> e);

@Native<Int32 Function(Pointer<AiEngine>, Pointer<Uint8>, Int32)>(symbol: 'ai_engine_backend', isLeaf: true)
external int aiEngineBackend(Pointer<AiEngine> e, Pointer<Uint8> out, int cap);

@Native<Void Function(Pointer<AiEngine>, Pointer<AiClock>)>(symbol: 'ai_engine_clock', isLeaf: true)
external void aiEngineClock(Pointer<AiEngine> e, Pointer<AiClock> out);

@Native<Void Function(Pointer<AiEngine>)>(symbol: 'ai_engine_refresh_latency')
external void aiEngineRefreshLatency(Pointer<AiEngine> e);

@Native<Int32 Function(Pointer<AiEngine>)>(symbol: 'ai_engine_xruns', isLeaf: true)
external int aiEngineXruns(Pointer<AiEngine> e);

@Native<Int32 Function(Pointer<AiEngine>, Int32, Int32, Int32, Int32, Int64)>(symbol: 'ai_engine_post', isLeaf: true)
external int aiEnginePost(Pointer<AiEngine> e, int type, int channel, int a, int b, int frame);

@Native<Int32 Function(Pointer<AiEngine>, Pointer<Float>, Int32)>(symbol: 'ai_engine_render')
external int aiEngineRender(Pointer<AiEngine> e, Pointer<Float> out, int frames);

@Native<Int32 Function(Pointer<AiEngine>, Pointer<Void>)>(symbol: 'ai_engine_set_font')
external int aiEngineSetFont(Pointer<AiEngine> e, Pointer<Void> font);

@Native<Void Function(Pointer<AiEngine>)>(symbol: 'ai_engine_collect')
external void aiEngineCollect(Pointer<AiEngine> e);

@Native<Void Function(Pointer<AiEngine>, Float)>(symbol: 'ai_engine_set_gain', isLeaf: true)
external void aiEngineSetGain(Pointer<AiEngine> e, double gain);

@Native<Void Function(Pointer<AiEngine>, Float)>(symbol: 'ai_engine_set_reverb', isLeaf: true)
external void aiEngineSetReverb(Pointer<AiEngine> e, double wet);

@Native<Void Function(Pointer<AiEngine>, Int32)>(symbol: 'ai_engine_set_voice', isLeaf: true)
external void aiEngineSetVoice(Pointer<AiEngine> e, int voice);

@Native<Void Function(Pointer<AiEngine>, Float)>(symbol: 'ai_engine_set_click_volume', isLeaf: true)
external void aiEngineSetClickVolume(Pointer<AiEngine> e, double volume);

@Native<Void Function(Pointer<AiEngine>, Int32, Float)>(symbol: 'ai_engine_set_loopback', isLeaf: true)
external void aiEngineSetLoopback(Pointer<AiEngine> e, int delayFrames, double gain);

@Native<Int32 Function(Pointer<AiEngine>)>(symbol: 'ai_engine_mic_open')
external int aiEngineMicOpen(Pointer<AiEngine> e);

@Native<Void Function(Pointer<AiEngine>)>(symbol: 'ai_engine_mic_close')
external void aiEngineMicClose(Pointer<AiEngine> e);

@Native<Int32 Function(Pointer<AiEngine>, Pointer<Float>, Int32, Pointer<Int64>, Pointer<Double>)>(
  symbol: 'ai_engine_mic_read',
  isLeaf: true,
)
external int aiEngineMicRead(
  Pointer<AiEngine> e,
  Pointer<Float> dst,
  int max,
  Pointer<Int64> firstIndex,
  Pointer<Double> firstTimeline,
);

@Native<Int32 Function(Pointer<AiEngine>, Int64, Pointer<Float>, Int32)>(symbol: 'ai_engine_output_read', isLeaf: true)
external int aiEngineOutputRead(Pointer<AiEngine> e, int from, Pointer<Float> dst, int n);

@Native<Void Function(Pointer<AiEngine>, Pointer<AiMicInfo>)>(symbol: 'ai_engine_mic_info', isLeaf: true)
external void aiEngineMicInfo(Pointer<AiEngine> e, Pointer<AiMicInfo> out);

@Native<Pointer<Void> Function(Pointer<Uint8>, Int32, Int32)>(symbol: 'ai_font_load_memory')
external Pointer<Void> aiFontLoadMemory(Pointer<Uint8> data, int size, int sampleRate);

@Native<Pointer<Void> Function(Pointer<Uint8>, Int32)>(symbol: 'ai_font_load_file')
external Pointer<Void> aiFontLoadFile(Pointer<Uint8> path, int sampleRate);

@Native<Void Function(Pointer<Void>)>(symbol: 'ai_font_free')
external void aiFontFree(Pointer<Void> font);

@Native<Int32 Function(Pointer<Void>)>(symbol: 'ai_font_preset_count', isLeaf: true)
external int aiFontPresetCount(Pointer<Void> font);

@Native<Int32 Function(Pointer<Void>, Int32, Pointer<Int32>, Pointer<Int32>, Pointer<Uint8>, Int32)>(
  symbol: 'ai_font_preset',
  isLeaf: true,
)
external int aiFontPreset(
  Pointer<Void> font,
  int index,
  Pointer<Int32> bank,
  Pointer<Int32> program,
  Pointer<Uint8> name,
  int cap,
);

@Native<
  Pointer<Void> Function(
    Int32,
    Int32,
    Int32,
    Int32,
    Float,
    Float,
    Float,
    Float,
    Int32,
    Int32,
    Float,
    Float,
    Float,
    Int32,
  )
>(symbol: 'ai_sal_create')
external Pointer<Void> aiSalCreate(
  int sampleRate,
  int hop,
  int low,
  int high,
  double stretch,
  double inharmonicity,
  double fmin,
  double fmax,
  int resolutions,
  int harmonics,
  double cycles,
  double tail,
  double tailMs,
  int windowKind,
);

@Native<Void Function(Pointer<Void>, Int32)>(symbol: 'ai_sal_set_mode', isLeaf: true)
external void aiSalSetMode(Pointer<Void> h, int mode);

@Native<
  Int32 Function(
    Pointer<Void>,
    Int64,
    Int64,
    Int64,
    Pointer<Float>,
    Pointer<Float>,
    Pointer<Float>,
    Pointer<Float>,
    Pointer<Float>,
    Pointer<Float>,
  )
>(symbol: 'ai_sal_rise_since', isLeaf: true)
external int aiSalRiseSince(
  Pointer<Void> h,
  int after,
  int before,
  int onset,
  Pointer<Float> rise,
  Pointer<Float> even,
  Pointer<Float> odd,
  Pointer<Float> third,
  Pointer<Float> other,
  Pointer<Float> support,
);

@Native<Int32 Function(Pointer<Void>, Int32)>(symbol: 'ai_sal_res_window', isLeaf: true)
external int aiSalResWindow(Pointer<Void> h, int r);

@Native<Int32 Function(Pointer<Void>, Int32)>(symbol: 'ai_sal_res_delay', isLeaf: true)
external int aiSalResDelay(Pointer<Void> h, int r);

@Native<Void Function(Pointer<Void>)>(symbol: 'ai_sal_destroy')
external void aiSalDestroy(Pointer<Void> h);

@Native<Int32 Function(Pointer<Void>, Pointer<Float>, Int32)>(symbol: 'ai_sal_push', isLeaf: true)
external int aiSalPush(Pointer<Void> h, Pointer<Float> x, int n);

@Native<Int32 Function(Pointer<Void>, Pointer<Float>, Pointer<Float>, Int32)>(symbol: 'ai_sal_push_ref', isLeaf: true)
external int aiSalPushRef(Pointer<Void> h, Pointer<Float> x, Pointer<Float> ref, int n);

@Native<Int32 Function(Pointer<Void>, Int64, Int64, Pointer<Float>)>(symbol: 'ai_sal_own_rise', isLeaf: true)
external int aiSalOwnRise(Pointer<Void> h, int after, int before, Pointer<Float> out);

@Native<Int64 Function(Pointer<Void>)>(symbol: 'ai_sal_frames', isLeaf: true)
external int aiSalFrames(Pointer<Void> h);

@Native<Int32 Function(Pointer<Void>)>(symbol: 'ai_sal_window', isLeaf: true)
external int aiSalWindow(Pointer<Void> h);

@Native<Int32 Function(Pointer<Void>, Int64, Pointer<Float>)>(symbol: 'ai_sal_scores', isLeaf: true)
external int aiSalScores(Pointer<Void> h, int frame, Pointer<Float> out);

@Native<
  Int32 Function(
    Pointer<Void>,
    Int64,
    Int64,
    Pointer<Float>,
    Pointer<Float>,
    Pointer<Float>,
    Pointer<Float>,
    Pointer<Float>,
    Pointer<Float>,
  )
>(symbol: 'ai_sal_rise', isLeaf: true)
external int aiSalRise(
  Pointer<Void> h,
  int after,
  int before,
  Pointer<Float> rise,
  Pointer<Float> even,
  Pointer<Float> odd,
  Pointer<Float> third,
  Pointer<Float> other,
  Pointer<Float> support,
);

@Native<Int32 Function(Pointer<Void>, Int32, Int32, Pointer<Int32>, Int32, Pointer<Float>, Pointer<Float>)>(
  symbol: 'ai_sal_rival',
  isLeaf: true,
)
external int aiSalRival(
  Pointer<Void> h,
  int rival,
  int divisor,
  Pointer<Int32> exclude,
  int nExclude,
  Pointer<Float> shared,
  Pointer<Float> between,
);

@Native<Int32 Function(Pointer<Void>, Int32, Int32, Int32, Pointer<Int32>, Pointer<Float>, Pointer<Float>)>(
  symbol: 'ai_sal_estimate',
  isLeaf: true,
)
external int aiSalEstimate(
  Pointer<Void> h,
  int low,
  int high,
  int maxVoices,
  Pointer<Int32> pitches,
  Pointer<Float> saliences,
  Pointer<Float> tonality,
);

@Native<Void Function(Pointer<Void>, Int32, Pointer<Float>)>(symbol: 'ai_sal_template', isLeaf: true)
external void aiSalTemplate(Pointer<Void> h, int pitch, Pointer<Float> out);

@Native<Pointer<Void> Function(Int32, Float, Float, Float)>(symbol: 'ai_onset_create')
external Pointer<Void> aiOnsetCreate(int sampleRate, double thresholdDb, double gateDb, double refractoryMs);

@Native<Void Function(Pointer<Void>)>(symbol: 'ai_onset_destroy')
external void aiOnsetDestroy(Pointer<Void> h);

@Native<Int32 Function(Pointer<Void>, Pointer<Float>, Int32, Pointer<Int64>, Pointer<Float>, Pointer<Float>, Int32)>(
  symbol: 'ai_onset_push',
  isLeaf: true,
)
external int aiOnsetPush(
  Pointer<Void> h,
  Pointer<Float> x,
  int n,
  Pointer<Int64> at,
  Pointer<Float> strength,
  Pointer<Float> levelDb,
  int maxOut,
);

@Native<
  Int32 Function(
    Pointer<Void>,
    Pointer<Float>,
    Pointer<Float>,
    Int32,
    Pointer<Int64>,
    Pointer<Float>,
    Pointer<Float>,
    Int32,
  )
>(symbol: 'ai_onset_push_ref', isLeaf: true)
external int aiOnsetPushRef(
  Pointer<Void> h,
  Pointer<Float> x,
  Pointer<Float> ref,
  int n,
  Pointer<Int64> at,
  Pointer<Float> strength,
  Pointer<Float> levelDb,
  int maxOut,
);

@Native<Int32 Function(Pointer<Void>, Float)>(symbol: 'ai_onset_add_tier', isLeaf: true)
external int aiOnsetAddTier(Pointer<Void> h, double thresholdDb);

@Native<
  Int32 Function(
    Pointer<Void>,
    Pointer<Float>,
    Pointer<Float>,
    Int32,
    Pointer<Int64>,
    Pointer<Float>,
    Pointer<Float>,
    Pointer<Int32>,
    Int32,
  )
>(symbol: 'ai_onset_push_tiers', isLeaf: true)
external int aiOnsetPushTiers(
  Pointer<Void> h,
  Pointer<Float> x,
  Pointer<Float> ref,
  int n,
  Pointer<Int64> at,
  Pointer<Float> strength,
  Pointer<Float> levelDb,
  Pointer<Int32> tier,
  int maxOut,
);

@Native<Pointer<Void> Function(Int32, Int32, Float, Float, Int32, Float)>(symbol: 'ai_pitch_create')
external Pointer<Void> aiPitchCreate(
  int sampleRate,
  int maxFrame,
  double minHz,
  double maxHz,
  int algorithm,
  double threshold,
);

@Native<Void Function(Pointer<Void>)>(symbol: 'ai_pitch_destroy')
external void aiPitchDestroy(Pointer<Void> h);

@Native<Int32 Function(Pointer<Void>, Pointer<Float>, Int32, Pointer<Float>, Pointer<Float>)>(
  symbol: 'ai_pitch_estimate',
  isLeaf: true,
)
external int aiPitchEstimate(Pointer<Void> h, Pointer<Float> x, int n, Pointer<Float> hz, Pointer<Float> confidence);

@Native<Pointer<Void> Function(Int32)>(symbol: 'ai_spec_create')
external Pointer<Void> aiSpecCreate(int nfft);

@Native<Void Function(Pointer<Void>)>(symbol: 'ai_spec_destroy')
external void aiSpecDestroy(Pointer<Void> p);

@Native<Int32 Function(Pointer<Void>, Pointer<Double>, Int32, Pointer<Double>)>(symbol: 'ai_spec_power', isLeaf: true)
external int aiSpecPower(Pointer<Void> p, Pointer<Double> x, int n, Pointer<Double> power);

@Native<Void Function(Pointer<Double>, Int32, Pointer<Double>, Int32, Double, Pointer<Double>)>(
  symbol: 'ai_dtft_power',
  isLeaf: true,
)
external void aiDtftPower(
  Pointer<Double> x,
  int n,
  Pointer<Double> hz,
  int k,
  double sampleRate,
  Pointer<Double> power,
);

@Native<Int32 Function(Pointer<Double>, Int32, Int32, Pointer<Double>)>(symbol: 'ai_decimate', isLeaf: true)
external int aiDecimate(Pointer<Double> x, int n, int factor, Pointer<Double> out);

@Native<Int32 Function()>(symbol: 'ai_mpe_available', isLeaf: true)
external int aiMpeAvailable();

@Native<Int32 Function(Int32)>(symbol: 'ai_mpe_backend_available')
external int aiMpeBackendAvailable(int backend);

@Native<Pointer<Void> Function(Pointer<Uint8>, Int32, Pointer<Uint8>, Int32, Int32, Int32)>(symbol: 'ai_mpe_create')
external Pointer<Void> aiMpeCreate(
  Pointer<Uint8> weights,
  int weightsSize,
  Pointer<Uint8> model,
  int modelSize,
  int backend,
  int sampleRate,
);

@Native<Int32 Function(Pointer<Void>)>(symbol: 'ai_mpe_backend', isLeaf: true)
external int aiMpeBackend(Pointer<Void> h);

@Native<Void Function(Pointer<Void>, Int32)>(symbol: 'ai_mpe_set_budget', isLeaf: true)
external void aiMpeSetBudget(Pointer<Void> h, int us);

@Native<Int32 Function(Pointer<Void>, Pointer<Float>, Int32, Pointer<Float>, Pointer<Int64>, Int32, Pointer<Int64>)>(
  symbol: 'ai_mpe_run',
)
external int aiMpeRun(
  Pointer<Void> h,
  Pointer<Float> x,
  int rows,
  Pointer<Float> logits,
  Pointer<Int64> ns,
  int paceUs,
  Pointer<Int64> cpuNs,
);

@Native<Int32 Function(Pointer<Char>, Int32)>(symbol: 'ai_mpe_device', isLeaf: true)
external int aiMpeDevice(Pointer<Char> out, int cap);

@Native<Void Function(Pointer<Void>)>(symbol: 'ai_mpe_destroy')
external void aiMpeDestroy(Pointer<Void> h);

@Native<Void Function(Pointer<Void>, Pointer<Float>)>(symbol: 'ai_mpe_set_calibration', isLeaf: true)
external void aiMpeSetCalibration(Pointer<Void> h, Pointer<Float> bias);

@Native<Void Function(Pointer<Void>, Pointer<Int32>, Pointer<Int32>, Int32)>(symbol: 'ai_mpe_set_heads', isLeaf: true)
external void aiMpeSetHeads(Pointer<Void> h, Pointer<Int32> deadlineMs, Pointer<Int32> delay, int n);

@Native<Int32 Function(Pointer<Void>, Pointer<Float>, Int32)>(symbol: 'ai_mpe_push')
external int aiMpePush(Pointer<Void> h, Pointer<Float> x, int n);

@Native<Int64 Function(Pointer<Void>)>(symbol: 'ai_mpe_rows', isLeaf: true)
external int aiMpeRows(Pointer<Void> h);

@Native<Int64 Function(Pointer<Void>, Int64)>(symbol: 'ai_mpe_row_end', isLeaf: true)
external int aiMpeRowEnd(Pointer<Void> h, int row);

@Native<Int64 Function(Pointer<Void>, Int32, Pointer<Float>)>(symbol: 'ai_mpe_read', isLeaf: true)
external int aiMpeRead(Pointer<Void> h, int deadlineMs, Pointer<Float> out);

@Native<Int32 Function(Pointer<Void>, Int64, Int32, Pointer<Float>)>(symbol: 'ai_mpe_read_row', isLeaf: true)
external int aiMpeReadRow(Pointer<Void> h, int row, int delay, Pointer<Float> out);

@Native<Int32 Function(Pointer<Void>, Pointer<Float>)>(symbol: 'ai_mpe_features', isLeaf: true)
external int aiMpeFeatures(Pointer<Void> h, Pointer<Float> out);
