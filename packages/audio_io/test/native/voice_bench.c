/* Cost of the built-in voices with ten notes sounding: a ten-note chord struck again every half second, rendered
   in 256-frame blocks. Prints the share of one core each voice needs to keep up, next to the guitar's.
     cc -O3 -fno-math-errno -Isrc test/native/voice_bench.c src/pluck.c src/piano.c -lm -o voice_bench
     ./voice_bench [seconds]
   tool/voice_bench.sh does that for this machine and, over adb, for an Android device. */
#define _GNU_SOURCE
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include "piano.h"
#include "pluck.h"

#define RATE 48000
#define BLOCK 256

static double now_us(void) {
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return ts.tv_sec * 1e6 + ts.tv_nsec / 1e3;
}

static const int chord[10] = {36, 43, 48, 52, 55, 60, 64, 67, 72, 76};

static void run(const char* name, int piano, int style, int seconds) {
  ai_pluck* pl = ai_pluck_create(RATE);
  ai_piano* pn = ai_piano_create(RATE);
  float out[2 * BLOCK];
  double sum = 0, worst = 0, energy = 0;
  int blocks = seconds * RATE / BLOCK, every = RATE / 2 / BLOCK;
  for (int b = 0; b < blocks; b++) {
    if (b % every == 0) {
      for (int i = 0; i < 10; i++) {
        if (piano) {
          ai_piano_note_off(pn, 0, chord[i]);
          ai_piano_note_on(pn, 0, chord[i], 100, style);
        } else {
          ai_pluck_note_off(pl, 0, chord[i]);
          ai_pluck_note_on(pl, 0, chord[i], 100, style);
        }
      }
    }
    memset(out, 0, sizeof(out));
    double t0 = now_us();
    if (piano) {
      ai_piano_render(pn, out, BLOCK);
    } else {
      ai_pluck_render(pl, out, BLOCK);
    }
    double us = now_us() - t0;
    sum += us;
    if (us > worst) worst = us;
    for (int i = 0; i < 2 * BLOCK; i++) energy += out[i] * out[i];
  }
  double block_us = 1e6 * BLOCK / RATE;
  printf("%-16s %6.2f%% of a core, worst block %6.2f%%, rms %.4f\n", name, 100.0 * sum / blocks / block_us,
         100.0 * worst / block_us, sqrt(energy / (2.0 * BLOCK * blocks)));
  ai_pluck_destroy(pl);
  ai_piano_destroy(pn);
}

int main(int argc, char** argv) {
  int seconds = argc > 1 ? atoi(argv[1]) : 20;
  if (seconds < 1) seconds = 1;
  run("guitar steel", 0, 0, seconds);
  run("guitar nylon", 0, 1, seconds);
  run("guitar electric", 0, 2, seconds);
  run("piano electric", 1, 0, seconds);
  run("piano felt", 1, 1, seconds);
  run("piano bright", 1, 2, seconds);
  return 0;
}
