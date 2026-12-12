/* Plain C kernels of the CPU step, written for the auto-vectoriser. mpe_cpu.c includes this once per target
   with MPE_SFX naming the variant and MPE_TGT its function attribute. */

#define MPE_CAT2(a, b) a##_##b
#define MPE_CAT(a, b) MPE_CAT2(a, b)
#define MPE_FN(name) MPE_CAT(name, MPE_SFX)

/* out[f] = b + sum over the three frames and seven taps, frames r[0] oldest; rows padded by 3 d on each side. */
MPE_TGT static void MPE_FN(k_dw)(float* restrict out, const float* const* r, const float* w, float b, int d) {
  for (int f = 0; f < MPE_BANDS; f++) out[f] = b;
  for (int t = 0; t < 3; t++)
    for (int k = 0; k < 7; k++) {
      const float wk = w[t * 7 + k];
      const float* restrict s = r[t] + (k - 3) * d;
      for (int f = 0; f < MPE_BANDS; f++) out[f] += wk * s[f];
    }
}

/* dst[o] = res[o] + relu(b[o] + W[o] . y) with the pointwise weights of layer + 1, rows MPE_BANDS long, res and dst rows rs and ds apart. */
MPE_TGT static void MPE_FN(k_pw)(const mpe_cpu* t, int layer, const float* y, const float* res, size_t rs, float* dst,
                                  size_t ds) {
  const float *W = t->w->pww[layer], *b = t->w->pwb[layer];
  float acc[MPE_BANDS];
  for (int o = 0; o < MPE_C; o++) {
    for (int f = 0; f < MPE_BANDS; f++) acc[f] = b[o];
    for (int c = 0; c < MPE_C; c++) {
      const float wv = W[o * MPE_C + c];
      const float* restrict yc = y + c * MPE_BANDS;
      for (int f = 0; f < MPE_BANDS; f++) acc[f] += wv * yc[f];
    }
    const float* restrict ro = res + o * rs;
    float* restrict d = dst + o * ds;
    for (int f = 0; f < MPE_BANDS; f++) d[f] = ro[f] + (acc[f] > 0 ? acc[f] : 0);
  }
}

MPE_TGT static void MPE_FN(k_gather)(mpe_cpu* t) {
  const mpe_w* w = t->w;
  for (int p = 0; p < MPE_NOTES; p++) {
    float acc[MPE_D];
    for (int d = 0; d < MPE_D; d++) acc[d] = w->gb[p * MPE_D + d];
    for (int k = 0; k < MPE_HARMONICS; k++) {
      int band = t->harm[k] + 3 * p;
      if (band < 0 || band >= MPE_BANDS) continue;
      const float* a = t->at + band * MPE_C;
      const float* g = w->g + k * MPE_C * MPE_D;
      for (int c = 0; c < MPE_C; c++) {
        const float s = a[c];
        for (int d = 0; d < MPE_D; d++) acc[d] += s * g[c * MPE_D + d];
      }
    }
    for (int d = 0; d < MPE_D; d++) t->v[p * MPE_D + d] = acc[d] > 0 ? acc[d] : 0;
  }
}

/* Interval aggregation and LayerNorm: v -> u. Notes innermost but one, so no sum waits on the previous. */
MPE_TGT static void MPE_FN(k_interval)(mpe_cpu* t) {
  const mpe_w* w = t->w;
  float* restrict M = t->m;
  for (int p = 0; p < MPE_NOTES; p++)
    for (int r = 0; r < MPE_R; r++) M[p * MPE_R + r] = w->ib[r];
  for (int k = 0; k < MPE_OFFSETS; k++) {
    const int o = t->offs[k], lo = o < 0 ? -o : 0, hi = o > 0 ? MPE_NOTES - o : MPE_NOTES;
    for (int d = 0; d < MPE_D; d++) {
      const float* restrict W = w->iw + (k * MPE_D + d) * MPE_R;
      for (int p = lo; p < hi; p++) {
        const float s = t->v[(p + o) * MPE_D + d];
        for (int r = 0; r < MPE_R; r++) M[p * MPE_R + r] += s * W[r];
      }
    }
  }
  for (int p = 0; p < MPE_NOTES; p++) {
    float u[MPE_D];
    for (int d = 0; d < MPE_D; d++) u[d] = t->v[p * MPE_D + d] + w->iob[d];
    for (int r = 0; r < MPE_R; r++) {
      const float s = M[p * MPE_R + r] > 0 ? M[p * MPE_R + r] : 0;
      for (int d = 0; d < MPE_D; d++) u[d] += s * w->io[r * MPE_D + d];
    }
    mpe_norm(w, u, t->u + p * MPE_D);
  }
}

/* gi = wb + WT' u, gh = rb + RT' h for one note. */
MPE_TGT static void MPE_FN(k_gru)(const mpe_cpu* t, const float* u, const float* h, float* gi, float* gh) {
  const mpe_w* w = t->w;
  for (int j = 0; j < 3 * MPE_H; j++) {
    gi[j] = w->wb[j];
    gh[j] = w->rb[j];
  }
  for (int c = 0; c < MPE_D; c++) {
    const float s = u[c];
    const float* restrict row = w->wt + c * 3 * MPE_H;
    for (int j = 0; j < 3 * MPE_H; j++) gi[j] += s * row[j];
  }
  for (int c = 0; c < MPE_H; c++) {
    const float s = h[c];
    const float* restrict row = w->rt + c * 3 * MPE_H;
    for (int j = 0; j < 3 * MPE_H; j++) gh[j] += s * row[j];
  }
}

#undef MPE_FN
#undef MPE_CAT
#undef MPE_CAT2
