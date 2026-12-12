/* Cost of the standard mic detector's native work on synthetic piano chords: the salience analysis every hop,
   the onset detector (strong and weak tiers) on every block, a rise at each strike. Build with the DSP sources, e.g.
     cc -O3 -Isrc test/native/std_bench.c src/dsp.c -lm -o std_bench && ./std_bench [seconds]
   With a second argument `ref`, the app's own sound is passed as the reference, as MicStream does while the app plays.
   The checksum covers every comb score and rise, so a change that keeps it kept the results bit for bit.
   tool/std_bench.sh does that for this machine and, over adb, for an Android device. */
#define _GNU_SOURCE
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include "audio_io.h"

#define RATE 48000
#define BLOCK 480
#define HOP 512

static double now_us(void) {
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return ts.tv_sec * 1e6 + ts.tv_nsec / 1e3;
}

/* A chord of 1 to 4 notes every half second, eight decaying partials each. */
static float* music(int n, int* strikes) {
  float* x = (float*)calloc((size_t)n, sizeof(float));
  uint32_t seed = 11;
  const int every = RATE / 2;
  int count = 0;
  for (int at = 0; at + every <= n; at += every, count++) {
    seed = seed * 1664525u + 1013904223u;
    int base = 40 + (int)(seed >> 8) % 30, notes = 1 + (int)(seed >> 20) % 4;
    static const int steps[4] = {0, 4, 7, 12};
    for (int i = 0; i < notes; i++) {
      double f0 = 440.0 * pow(2.0, (base + steps[i] - 69) / 12.0);
      for (int k = 1; k <= 8 && k * f0 < 0.45 * RATE; k++) {
        double w = 2.0 * M_PI * k * f0 / RATE, decay = exp(-(2.0 + k) / RATE), amp = 0.08 / k;
        for (int j = 0; j < every; j++) {
          x[at + j] += (float)(amp * sin(w * j) * fmin(1.0, j / 144.0));
          amp *= decay;
        }
      }
    }
  }
  *strikes = count;
  return x;
}

static uint64_t hash_floats(uint64_t h, const float* v, int n) {
  for (int i = 0; i < n; i++) {
    uint32_t b;
    memcpy(&b, &v[i], 4);
    h = (h ^ b) * 1099511628211ull;
  }
  return h;
}

int main(int argc, char** argv) {
  double seconds = argc > 1 ? atof(argv[1]) : 60;
  int n = (int)(seconds * RATE), strikes;
  float* x = music(n, &strikes);
  float* ref = NULL;
  if (argc > 2 && strcmp(argv[2], "ref") == 0) {
    ref = (float*)malloc(sizeof(float) * (size_t)n);
    for (int i = 0; i < n; i++) ref[i] = 0.7f * x[i];
  }
  void* sal = ai_sal_create(RATE, HOP, 2, 108, 0, 1, 40, 5000, 3, 20, 66.7f, 0.5f, 10, 0);
  ai_sal_set_mode(sal, 2);
  void* onsets = ai_onset_create(RATE, 9, -60, 50);
  ai_onset_add_tier(onsets, 4);
  int np = 108 - 2 + 1;
  float* out[6];
  for (int i = 0; i < 6; i++) out[i] = (float*)malloc(sizeof(float) * (size_t)np);
  int64_t at[16];
  float strength[16], level[16];
  int32_t tier[16];
  double t_sal = 0, t_onset = 0, t_rise = 0;
  int rises = 0, every = RATE / 2;
  int64_t frames_before = 0;
  uint64_t sum = 1469598103934665603ull;
  float* scores = (float*)malloc(sizeof(float) * (size_t)np);
  for (int s = 0; s + BLOCK <= n; s += BLOCK) {
    double t0 = now_us();
    int found = ai_onset_push_tiers(onsets, x + s, ref ? ref + s : NULL, BLOCK, at, strength, level, tier, 16);
    double t1 = now_us();
    if (ref) ai_sal_push_ref(sal, x + s, ref + s, BLOCK);
    else ai_sal_push(sal, x + s, BLOCK);
    double t2 = now_us();
    for (int i = 0; i < found; i++) sum = (sum ^ (uint64_t)at[i] ^ ((uint64_t)tier[i] << 40)) * 1099511628211ull;
    t_onset += t1 - t0;
    t_sal += t2 - t1;
    /* One look per strike, 90 ms after it, against the frame before it. */
    int64_t frames = ai_sal_frames(sal);
    if (frames != frames_before && (s + BLOCK) % every >= (int)(0.09 * RATE) && (s + BLOCK) % every < (int)(0.09 * RATE) + BLOCK) {
      int64_t strike = (int64_t)(s + BLOCK) / every * every;
      int64_t before = strike / HOP - 1;
      if (before >= 0 && before >= frames - 64) {
        double t3 = now_us();
        ai_sal_rise(sal, frames - 1, before, out[0], out[1], out[2], out[3], out[4], out[5]);
        t_rise += now_us() - t3;
        rises++;
        for (int i = 0; i < 6; i++) sum = hash_floats(sum, out[i], np);
      }
    }
    for (int64_t f = frames_before; f < frames; f++)
      if (ai_sal_scores(sal, f, scores)) sum = hash_floats(sum, scores, np);
    frames_before = frames;
  }
  int blocks = n / BLOCK;
  printf("audio %.0f s, %d blocks, %d strikes, %d rises\n", seconds, blocks, strikes, rises);
  printf("salience push  %8.1f us per 10 ms block\n", t_sal / blocks);
  printf("onsets (2 tiers)%7.1f us per 10 ms block\n", t_onset / blocks);
  printf("rise           %8.1f us per strike\n", rises ? t_rise / rises : 0);
  printf("total          %8.2f %% of one core\n", 100 * (t_sal + t_onset + t_rise) / (seconds * 1e6));
  printf("checksum       %016llx\n", (unsigned long long)sum);
  ai_sal_destroy(sal);
  ai_onset_destroy(onsets);
  free(x);
  free(ref);
  free(scores);
  return 0;
}
