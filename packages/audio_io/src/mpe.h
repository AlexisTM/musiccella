#ifndef AI_MPE_H
#define AI_MPE_H

#include <stddef.h>
#include <stdint.h>

/* The JIT-MPE streaming step (system S) and the backends that run it. Layouts follow tool/export_mpe.py. */

#define MPE_BANDS 300
#define MPE_NOTES 88
#define MPE_HEADS 5
#define MPE_C 24
#define MPE_D 64
#define MPE_R 16
#define MPE_H 64
#define MPE_LAYERS 8
#define MPE_HARMONICS 18
#define MPE_OFFSETS 15
#define MPE_IN (2 * MPE_BANDS)
#define MPE_OUT (MPE_NOTES * MPE_HEADS)
/* s0 [2][2][300], s1..s7 [24][2][300], s8 [88][64], back to back. */
#define MPE_STATE (2 * 2 * MPE_BANDS + 7 * MPE_C * 2 * MPE_BANDS + MPE_NOTES * MPE_H)
#define MPE_WEIGHTS_VERSION 1
#define MPE_RATE 44100
#define MPE_HOP 882
#define MPE_GAIN 1e4
#define MPE_SILENCE 2.511886431509582e-10

enum {
  MPE_CPU = 0,
  MPE_CPU_FP16 = 1,
  MPE_COREML = 2,
  MPE_LITERT_GPU = 3,
  MPE_LITERT_QNN = 4,
  MPE_GLES = 5,
  MPE_BACKENDS = 6
};

/* A backend carries its own state between steps. get_state and set_state move it in the layout above, so a
   session can hand over to another backend mid-stream. step returns 0 on failure and leaves the state as it
   was before the call. */
typedef struct mpe_backend {
  int kind;
  void* ctx;
  int (*step)(void* ctx, const float* x, float* logits);
  void (*get_state)(void* ctx, float* state);
  void (*set_state)(void* ctx, const float* state);
  void (*destroy)(void* ctx);
  /* Only a backend that runs the front-end too: one hop of MPE_HOP samples at 44.1 kHz in, logits and whether
     the short window is silent out. Then features gives the newest hop's features, and history the samples
     its windows keep between hops (the newest MPE_KEEP_SAMPLES, oldest first) for a handover. */
  int (*step_samples)(void* ctx, const float* hop, float* logits, int* silent);
  void (*features)(void* ctx, float* x);
  void (*history)(void* ctx, float* samples);
} mpe_backend;

/* One analysis window of the front-end as src/mpe.c builds it: its taps (unit sum), FFT size, and each band's
   first bin, bin count and offset of its weights. */
typedef struct mpe_window {
  int len, nfft;
  const double* w;
  const int *first, *count, *at;
  const double* weight;
} mpe_window;

#define MPE_SHORT_LEN 3763
#define MPE_LONG_LEN 15053
#define MPE_KEEP_SAMPLES (MPE_LONG_LEN - MPE_HOP)

/* Weights are the jit_mpe_s.weights file's bytes; model is the accelerator form (Core ML pack, TFLite). */
int mpe_cpu_open(mpe_backend* b, const void* weights, size_t size, int fp16);
int mpe_cpu_fp16_supported(void);
int mpe_coreml_supported(void);
int mpe_coreml_open(mpe_backend* b, const void* model, size_t size);
/* Per-position constants a backend may need to feed itself: the input standardisation and the per-note biases
   (gather and note, presence and its calibration), the way the CPU step folds them. */
typedef struct mpe_constants {
  float mean[MPE_IN], std[MPE_IN];
  float note_bias[MPE_NOTES * MPE_D];
  float presence_bias[MPE_NOTES * MPE_HEADS];
} mpe_constants;
int mpe_weights_constants(const void* weights, size_t size, mpe_constants* out);
int mpe_litert_supported(int kind);
int mpe_litert_open(mpe_backend* b, int kind, const void* model, size_t size, const void* weights, size_t wsize);
/* OpenGL ES 3.1 compute: the whole step, front-end included, resident on the GPU. win is the short then the
   long window; without it the backend takes features like the others. */
int mpe_gles_supported(void);
int mpe_gles_open(mpe_backend* b, const void* weights, size_t size, const mpe_window* win);

#endif
