/* A session handed from one backend to another mid-stream (the runtime fallback) goes on exactly as if it had
   stayed: mpe_handover <package dir> [backend of the first half]. */
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

#include "mpe.h"

int main(int argc, char** argv) {
  char path[1024];
  snprintf(path, sizeof(path), "%s/assets/mpe/jit_mpe_s.weights", argc > 1 ? argv[1] : ".");
  FILE* f = fopen(path, "rb");
  if (f == NULL) return 2;
  static unsigned char w[1 << 20];
  size_t n = fread(w, 1, sizeof(w), f);
  fclose(f);
  int first = argc > 2 ? atoi(argv[2]) : MPE_CPU;
  mpe_backend stay, a, b;
  int opened = first == MPE_GLES ? mpe_gles_open(&a, w, n, NULL) : mpe_cpu_open(&a, w, n, first == MPE_CPU_FP16);
  if (!mpe_cpu_open(&stay, w, n, 0) || !opened || !mpe_cpu_open(&b, w, n, 0)) return 3;
  enum { ROWS = 24, SWITCH = 11 }; /* SWITCH not a multiple of 3: the frame rings sit at different turns */
  static float x[MPE_IN], want[MPE_OUT], got[MPE_OUT], state[MPE_STATE];
  srand(5);
  double worst = 0;
  for (int r = 0; r < ROWS; r++) {
    for (int i = 0; i < MPE_IN; i++) x[i] = 6.0f * (float)rand() / (float)RAND_MAX;
    stay.step(stay.ctx, x, want);
    if (r < SWITCH) {
      a.step(a.ctx, x, got);
      if (r == SWITCH - 1) {
        a.get_state(a.ctx, state);
        b.set_state(b.ctx, state);
      }
      continue;
    }
    b.step(b.ctx, x, got);
    for (int i = 0; i < MPE_OUT; i++)
      if (fabs(got[i] - want[i]) > worst) worst = fabs(got[i] - want[i]);
  }
  stay.destroy(stay.ctx);
  a.destroy(a.ctx);
  b.destroy(b.ctx);
  printf("handover from backend %d: logits max abs diff %.2e after the switch\n", first, worst);
  return worst < (first == MPE_CPU ? 1e-6 : first == MPE_GLES ? 1e-3 : 5e-2) ? 0 : 1;
}
