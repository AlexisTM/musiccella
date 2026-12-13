#ifndef AUDIO_IO_H
#define AUDIO_IO_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#if defined(_WIN32)
#define AI_API __declspec(dllexport)
#else
#define AI_API __attribute__((visibility("default")))
#endif

enum {
  AI_EV_NOTE_ON = 1,
  AI_EV_NOTE_OFF = 2,
  AI_EV_CC = 3,
  AI_EV_ALL_OFF = 4,
  AI_EV_CLICK = 5,
  AI_EV_PRESET = 6,
  AI_EV_PITCH_BEND = 7,
  AI_EV_CANCEL_AFTER = 8
};

enum {
  AI_VOICE_SOUNDFONT = 0,
  AI_VOICE_GUITAR_STEEL = 1,
  AI_VOICE_GUITAR_NYLON = 2,
  AI_VOICE_GUITAR_ELECTRIC = 3,
  AI_VOICE_RECORDER_WOOD = 4,
  AI_VOICE_RECORDER_PLASTIC = 5,
  AI_VOICE_PIANO_ELECTRIC = 6,
  AI_VOICE_PIANO_FELT = 7,
  AI_VOICE_PIANO_BRIGHT = 8
};

enum {
  AI_FLAG_OFFLINE = 1,
  AI_FLAG_NULL_BACKEND = 2
};

enum {
  AI_LAT_NONE = 0,
  AI_LAT_AAUDIO = 1,
  AI_LAT_APPLE = 2,
  AI_LAT_BUFFER = 3,
  AI_LAT_EXACT = 4
};

typedef struct ai_clock {
  double anchor_frame;
  int64_t anchor_ns;
  int64_t callback_frame;
  int64_t callback_ns;
  int64_t output_latency_ns;
  int64_t callbacks;
  int64_t gaps;
  int32_t sample_rate;
  int32_t latency_source;
} ai_clock;

typedef struct ai_mic_info {
  int64_t captured;
  int64_t dropped;
  int64_t input_latency_ns;
  double timeline_offset;
  int32_t latency_source;
  int32_t running;
} ai_mic_info;

typedef struct ai_engine ai_engine;

AI_API int64_t ai_monotonic_ns(void);

AI_API ai_engine* ai_engine_create(int32_t sample_rate, int32_t period_frames, int32_t flags);
AI_API int32_t ai_engine_start(ai_engine* e);
AI_API void ai_engine_destroy(ai_engine* e);
AI_API int32_t ai_engine_backend(ai_engine* e, char* out, int32_t cap);
AI_API int32_t ai_engine_sample_rate(ai_engine* e);
AI_API void ai_engine_clock(ai_engine* e, ai_clock* out);
AI_API void ai_engine_refresh_latency(ai_engine* e);
// Output underruns the platform counted since start; -1 where it does not tell (all but AAudio).
AI_API int32_t ai_engine_xruns(ai_engine* e);
AI_API int32_t ai_engine_post(ai_engine* e, int32_t type, int32_t channel, int32_t a, int32_t b, int64_t frame);
AI_API int32_t ai_engine_render(ai_engine* e, float* out, int32_t frames);
AI_API int32_t ai_engine_set_font(ai_engine* e, void* font);
AI_API void ai_engine_collect(ai_engine* e);
AI_API void ai_engine_set_gain(ai_engine* e, float gain);
// Wet level of the room reverb on the synth; 0 (the default) bypasses it.
AI_API void ai_engine_set_reverb(ai_engine* e, float wet);
// Metronome click level, 1 by default; 0 silences it.
AI_API void ai_engine_set_click_volume(ai_engine* e, float volume);
// Any voice but AI_VOICE_SOUNDFONT plays every channel but 9 on the built-in model.
AI_API void ai_engine_set_voice(ai_engine* e, int32_t voice);
AI_API void ai_engine_set_loopback(ai_engine* e, int32_t delay_frames, float gain);
AI_API int32_t ai_engine_mic_open(ai_engine* e);
AI_API void ai_engine_mic_close(ai_engine* e);
AI_API int32_t ai_engine_mic_read(ai_engine* e, float* dst, int32_t max, int64_t* first_index, double* first_timeline_frame);
AI_API void ai_engine_mic_info(ai_engine* e, ai_mic_info* out);
// Mono mix of what the engine rendered for frames [from, from + n); zeros where
// not rendered yet or already overwritten. Returns the count of real samples.
AI_API int32_t ai_engine_output_read(ai_engine* e, int64_t from, float* dst, int32_t n);

AI_API void* ai_font_load_memory(const void* data, int32_t size, int32_t sample_rate);
AI_API void* ai_font_load_file(const char* path, int32_t sample_rate);
AI_API void ai_font_free(void* font);
AI_API int32_t ai_font_preset_count(void* font);
AI_API int32_t ai_font_preset(void* font, int32_t index, int32_t* bank, int32_t* program, char* name, int32_t name_cap);

// resolutions: FFT sizes from 2048 (4096 above 50 kHz) doubling, 1 to 3; harmonics per comb, 1 to 48;
// cycles: periods of a partial the window it is read from must hold (66.7 by default);
// tail: share of each window spent falling, 0.5 for Hann, less to weigh the newest samples most;
// tail_ms: the fall as a time, the same for every window, instead of the share when above 0;
// window_kind: 0 sin^2 rise, 1 the rise with the most main-lobe energy for that fall.
AI_API void* ai_sal_create(int32_t sample_rate, int32_t hop, int32_t low_pitch, int32_t high_pitch,
                           float stretch_cents, float inharmonicity, float fmin, float fmax, int32_t resolutions,
                           int32_t harmonics, float cycles, float tail, float tail_ms, int32_t window_kind);
// Rise flags: 1 complex (the before frame carried forward in phase), 2 reassigned frequencies in the comb.
// Complex history starts at the call.
AI_API void ai_sal_set_mode(void* h, int32_t mode);
AI_API int32_t ai_sal_res_window(void* h, int32_t r);
// Samples from the peak of window r to its newest sample: how far behind the input a frame looks.
AI_API int32_t ai_sal_res_delay(void* h, int32_t r);
AI_API void ai_sal_destroy(void* h);
AI_API int32_t ai_sal_push(void* h, const float* x, int32_t n);
// Like ai_sal_push with what the app played over the same samples; its learned
// share of each mic frame is removed before the comb.
AI_API int32_t ai_sal_push_ref(void* h, const float* x, const float* ref, int32_t n);
// Comb rise of the removed own-sound share between two frames; 0 without a reference.
AI_API int32_t ai_sal_own_rise(void* h, int64_t after, int64_t before, float* out);
AI_API int64_t ai_sal_frames(void* h);
AI_API int32_t ai_sal_window(void* h);
AI_API int32_t ai_sal_scores(void* h, int64_t frame, float* out);
AI_API int32_t ai_sal_rise(void* h, int64_t after, int64_t before, float* rise, float* even, float* odd,
                           float* third, float* other, float* support);
// Like ai_sal_rise with the after spectra windowed over the samples from onset to the end of frame after only;
// with flag 1 the sound before the onset is carried on and taken out first. Falls back to ai_sal_rise when
// those samples are no longer buffered.
AI_API int32_t ai_sal_rise_since(void* h, int64_t after, int64_t before, int64_t onset, float* rise, float* even,
                                 float* odd, float* third, float* other, float* support);
AI_API int32_t ai_sal_rival(void* h, int32_t rival, int32_t divisor, const int32_t* exclude, int32_t n_exclude,
                            float* shared, float* between);
AI_API int32_t ai_sal_estimate(void* h, int32_t low, int32_t high, int32_t max_voices, int32_t* pitches,
                               float* saliences, float* tonality);
AI_API void ai_sal_template(void* h, int32_t pitch, float* out);

AI_API void* ai_onset_create(int32_t sample_rate, float threshold_db, float gate_db, float refractory_ms);
AI_API void ai_onset_destroy(void* h);
AI_API int32_t ai_onset_push(void* h, const float* x, int32_t n, int64_t* at, float* strength, float* level_db,
                             int32_t max_out);
// Like ai_onset_push with what the app played over the same samples.
AI_API int32_t ai_onset_push_ref(void* h, const float* x, const float* ref, int32_t n, int64_t* at, float* strength,
                                 float* level_db, int32_t max_out);
// Another threshold judged on the same analysis, with its own refractory time; returns its tier (0 is the
// creation threshold) or -1 when full.
AI_API int32_t ai_onset_add_tier(void* h, float threshold_db);
// Like ai_onset_push_ref (ref may be NULL), with every tier's onsets in time order and the tier of each.
AI_API int32_t ai_onset_push_tiers(void* h, const float* x, const float* ref, int32_t n, int64_t* at, float* strength,
                                   float* level_db, int32_t* tier, int32_t max_out);

AI_API void* ai_spec_create(int32_t nfft);
AI_API void ai_spec_destroy(void* p);
AI_API int32_t ai_spec_power(void* p, const double* x, int32_t n, double* power);
AI_API void ai_dtft_power(const double* x, int32_t n, const double* hz, int32_t k, double sample_rate, double* power);
AI_API int32_t ai_decimate(const double* x, int32_t n, int32_t factor, double* out);

AI_API void* ai_pitch_create(int32_t sample_rate, int32_t max_frame, float min_hz, float max_hz, int32_t algorithm,
                             float threshold);
AI_API void ai_pitch_destroy(void* h);
AI_API int32_t ai_pitch_estimate(void* h, const float* x, int32_t n, float* hz, float* confidence);

// Multi-pitch estimator (JIT-MPE): 88 piano pitches every 20 ms from any sample rate. The network runs on a
// backend: 0 CPU, 1 CPU fp16, 2 Core ML, 3 LiteRT GPU, 4 LiteRT QNN (Hexagon); the CPU step is the fallback.
AI_API int32_t ai_mpe_available(void);
AI_API int32_t ai_mpe_backend_available(int32_t backend);
// weights: jit_mpe_s.weights; model: the backend's own form (Core ML pack, TFLite), NULL for the CPU. Not kept.
AI_API void* ai_mpe_create(const void* weights, int32_t wsize, const void* model, int32_t msize, int32_t backend,
                           int32_t sample_rate);
AI_API void ai_mpe_destroy(void* h);
AI_API int32_t ai_mpe_backend(void* h);
AI_API void ai_mpe_set_budget(void* h, int32_t us);
AI_API int32_t ai_mpe_run(void* h, const float* x, int32_t rows, float* logits, int64_t* ns, int32_t pace_us,
                          int64_t* cpu_ns);
AI_API int32_t ai_mpe_device(char* out, int32_t cap);
// bias[note * 5 + head], heads delayed 0, 1, 2, 4, 8 rows.
AI_API void ai_mpe_set_calibration(void* h, const float* bias);
AI_API void ai_mpe_set_heads(void* h, const int32_t* deadline_ms, const int32_t* delay, int32_t n);
AI_API int32_t ai_mpe_push(void* h, const float* x, int32_t n);
AI_API int64_t ai_mpe_rows(void* h);
AI_API int64_t ai_mpe_row_end(void* h, int64_t row);
// out[88]: logit plus bias per pitch from MIDI 21, sounding from 0 up.
AI_API int64_t ai_mpe_read(void* h, int32_t deadline_ms, float* out);
AI_API int32_t ai_mpe_read_row(void* h, int64_t row, int32_t delay, float* out);
AI_API int32_t ai_mpe_features(void* h, float* out);

#ifdef __cplusplus
}
#endif

#endif
