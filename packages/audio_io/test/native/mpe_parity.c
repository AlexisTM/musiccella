/* Front-end and network parity on test/fixtures/mpe without Dart, for cross builds run under qemu
   (tool/arm64_parity.sh): mpe_parity <package dir> [backend [model file]]. Exits 1 past the tolerances (logits
   1e-3, or MPE_TOLERANCE), 3 when the backend cannot run here. With MPE_BUDGET_US, checks instead that a
   backend over that budget hands the session to the CPU step. */
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include "audio_io.h"

#define HOP 882
#define EVERY 5
#define NOTES 88
#define HEADS 5
#define BANDS 300

static unsigned char* slurp(const char* dir, const char* name, size_t* size) {
  char path[1024];
  snprintf(path, sizeof(path), "%s/%s", dir, name);
  FILE* f = fopen(path, "rb");
  if (f == NULL) {
    fprintf(stderr, "cannot open %s\n", path);
    exit(2);
  }
  fseek(f, 0, SEEK_END);
  *size = (size_t)ftell(f);
  fseek(f, 0, SEEK_SET);
  unsigned char* b = (unsigned char*)malloc(*size);
  if (fread(b, 1, *size, f) != *size) exit(2);
  fclose(f);
  return b;
}

static unsigned rd16(const unsigned char* p) { return p[0] | p[1] << 8; }
static unsigned rd32(const unsigned char* p) { return p[0] | p[1] << 8 | p[2] << 16 | (unsigned)p[3] << 24; }

/* 16-bit PCM mono, as tool/export_mpe.py writes it. */
static float* wav(const unsigned char* b, size_t size, int* n, int* rate) {
  size_t pos = 12;
  while (pos + 8 <= size) {
    unsigned id = rd32(b + pos), len = rd32(b + pos + 4);
    if (memcmp(b + pos, "fmt ", 4) == 0) *rate = (int)rd32(b + pos + 12);
    if (memcmp(b + pos, "data", 4) == 0) {
      *n = (int)(len / 2);
      float* x = (float*)malloc(sizeof(float) * (size_t)*n);
      for (int i = 0; i < *n; i++) x[i] = (short)rd16(b + pos + 8 + 2 * (size_t)i) / 32768.0f;
      return x;
    }
    (void)id;
    pos += 8 + len + (len & 1);
  }
  exit(2);
}

static double now_ms(void) {
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return ts.tv_sec * 1e3 + ts.tv_nsec / 1e6;
}

int main(int argc, char** argv) {
  if (argc < 2) {
    fprintf(stderr, "usage: %s <package dir> [backend [model file]]\n", argv[0]);
    return 2;
  }
  const char* pkg = argv[1];
  int backend = argc > 2 ? atoi(argv[2]) : 0;
  char assets[1024], fixtures[1024];
  snprintf(assets, sizeof(assets), "%s/assets/mpe", pkg);
  snprintf(fixtures, sizeof(fixtures), "%s/test/fixtures/mpe", pkg);
  size_t wsize, asize, fsize, psize, msize = 0;
  unsigned char* weights = slurp(assets, "jit_mpe_s.weights", &wsize);
  unsigned char* audio = slurp(fixtures, "chord.wav", &asize);
  float* features = (float*)slurp(fixtures, "features.f32", &fsize);
  float* presence = (float*)slurp(fixtures, "presence.f32", &psize);
  unsigned char* model = argc > 3 ? slurp(".", argv[3], &msize) : NULL;
  int n = 0, rate = 0;
  float* x = wav(audio, asize, &n, &rate);
  void* h = ai_mpe_create(weights, (int)wsize, model, (int)msize, backend, rate);
  if (h == NULL) {
    fprintf(stderr, "ai_mpe_create failed\n");
    return 2;
  }
  const char* budget = getenv("MPE_BUDGET_US");
  if (budget) ai_mpe_set_budget(h, atoi(budget));
  if (ai_mpe_backend(h) != backend) {
    fprintf(stderr, "backend %d unavailable here, running %d\n", backend, ai_mpe_backend(h));
    return 3;
  }
  static const int delays[HEADS] = {0, 1, 2, 4, 8};
  int rows = n / HOP;
  double worst_feature = 0, worst_logit = 0, spent = 0;
  float feat[2 * BANDS], m[NOTES];
  for (int r = 0; r < rows; r++) {
    double t0 = now_ms();
    if (ai_mpe_push(h, x + (size_t)r * HOP, HOP) != 1) {
      fprintf(stderr, "row %d not completed\n", r);
      return 1;
    }
    spent += now_ms() - t0;
    if (r % EVERY) continue;
    int k = r / EVERY;
    ai_mpe_features(h, feat);
    for (int i = 0; i < 2 * BANDS; i++) {
      double d = fabs(feat[i] - features[(size_t)k * 2 * BANDS + i]);
      if (d > worst_feature) worst_feature = d;
    }
    for (int j = 0; j < HEADS; j++) {
      if (r - delays[j] < 0) continue;
      if (!ai_mpe_read_row(h, r - delays[j], delays[j], m)) return 1;
      for (int p = 0; p < NOTES; p++) {
        double d = fabs(m[p] - presence[((size_t)k * NOTES + p) * HEADS + j]);
        if (d > worst_logit) worst_logit = d;
      }
    }
  }
  int ended = ai_mpe_backend(h);
  ai_mpe_destroy(h);
  if (budget) {
    /* Every hop over budget: the session must have moved to the CPU step and kept going, as if it had stayed. */
    printf("backend %d over a %s us budget ended on backend %d after %d rows, features max abs diff %.2e, "
           "logits %.2e\n", backend, budget, ended, rows, worst_feature, worst_logit);
    const char* tol = getenv("MPE_TOLERANCE");
    return ended == 0 && worst_feature < 1e-4 && worst_logit < (tol ? atof(tol) : 1e-3) ? 0 : 1;
  }
  /* The network alone, from the fixture's features over and over. */
  enum { RUNS = 200 };
  int fixture_rows = (int)(fsize / (sizeof(float) * 2 * BANDS));
  float* xs = (float*)malloc(sizeof(float) * 2 * BANDS * RUNS);
  float* logits = (float*)malloc(sizeof(float) * NOTES * HEADS * RUNS);
  int64_t ns[RUNS];
  for (int r = 0; r < RUNS; r++) memcpy(xs + (size_t)r * 2 * BANDS, features + (size_t)(r % fixture_rows) * 2 * BANDS, sizeof(float) * 2 * BANDS);
  h = ai_mpe_create(weights, (int)wsize, model, (int)msize, backend, rate);
  int done = ai_mpe_run(h, xs, RUNS, logits, ns, 0, NULL);
  ai_mpe_destroy(h);
  for (int i = 1; i < done; i++)
    for (int j = i; j > 0 && ns[j - 1] > ns[j]; j--) {
      int64_t t = ns[j];
      ns[j] = ns[j - 1];
      ns[j - 1] = t;
    }
  printf("backend %d: %d rows, features max abs diff %.2e, logits %.2e; %.3f ms per hop with the front-end, "
         "network median %.3f ms, p95 %.3f ms\n",
         backend, rows, worst_feature, worst_logit, spent / rows, done ? ns[done / 2] / 1e6 : -1.0,
         done ? ns[done * 95 / 100] / 1e6 : -1.0);
  const char* tol = getenv("MPE_TOLERANCE");
  return worst_feature < 1e-4 && worst_logit < (tol ? atof(tol) : 1e-3) ? 0 : 1;
}
