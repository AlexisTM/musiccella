/* CPU backend: the JIT-MPE streaming step in plain C, NEON on arm64 (fp32, and fp16 where the core has it),
   AVX2 + FMA on x64 when the CPU has them. */
#include "mpe.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>

#if defined(_MSC_VER) && !defined(__clang__)
#define restrict __restrict
#endif

#if defined(__aarch64__) || defined(_M_ARM64)
#include <arm_neon.h>
#define MPE_NEON 1
#if defined(__ARM_FEATURE_FP16_VECTOR_ARITHMETIC)
#define MPE_FP16 1
#define MPE_F16
#elif defined(__clang__) && !defined(__apple_build_version__) && __clang_major__ >= 17
/* Clang 17+ declares the fp16 intrinsics per function target, so they build without -march and run after a
   runtime check. */
#define MPE_FP16 1
#define MPE_F16 __attribute__((target("fullfp16")))
#elif defined(__GNUC__) && !defined(__clang__) && __GNUC__ >= 10
#define MPE_FP16 1
#define MPE_F16 __attribute__((target("+fp16")))
#endif
#endif

#if MPE_FP16 && !defined(__ARM_FEATURE_FP16_VECTOR_ARITHMETIC)
#if defined(__APPLE__)
#include <sys/sysctl.h>
#elif defined(__linux__) || defined(__ANDROID__)
#include <sys/auxv.h>
#endif
#endif

#if (defined(__x86_64__) || defined(__i386__)) && (defined(__GNUC__) || defined(__clang__))
#define MPE_AVX2 1
#include <immintrin.h>
#endif

typedef struct mpe_w {
  float mean[MPE_IN], std[MPE_IN];
  float c0w[MPE_C * 2 * 21], c0b[MPE_C];
  float dww[7][MPE_C * 21], dwb[7][MPE_C], pww[7][MPE_C * MPE_C], pwb[7][MPE_C];
  float g[MPE_HARMONICS * MPE_C * MPE_D];
  float gb[MPE_NOTES * MPE_D];
  float iw[MPE_OFFSETS * MPE_D * MPE_R], ib[MPE_R], io[MPE_R * MPE_D], iob[MPE_D];
  float nw[MPE_D], nb[MPE_D];
  float wt[MPE_D * 3 * MPE_H], rt[MPE_H * 3 * MPE_H], wb[3 * MPE_H], rb[3 * MPE_H];
  float pw[MPE_HEADS * MPE_H], pb[MPE_NOTES * MPE_HEADS];
} mpe_w;

#if MPE_FP16
typedef struct mpe_w16 {
  float16_t pww[7][MPE_C * MPE_C];
  float16_t g[MPE_HARMONICS * MPE_C * MPE_D];
  float16_t iw[MPE_OFFSETS * MPE_D * MPE_R];
  float16_t wt[MPE_D * 3 * MPE_H], rt[MPE_H * 3 * MPE_H];
} mpe_w16;
#endif

typedef struct mpe_cpu mpe_cpu;

typedef struct mpe_kernels {
  void (*dw)(float* restrict out, const float* const* r, const float* w, float b, int d);
  void (*pw)(const mpe_cpu* t, int layer, const float* y, const float* res, size_t rs, float* dst, size_t ds);
  void (*gather)(mpe_cpu* t);
  void (*interval)(mpe_cpu* t);
  void (*gru)(const mpe_cpu* t, const float* u, const float* h, float* gi, float* gh);
} mpe_kernels;

struct mpe_cpu {
  mpe_w* w;
#if MPE_FP16
  mpe_w16* w16;
#endif
  const mpe_kernels* k;
  float* slot[MPE_LAYERS]; /* layer input frames [cin][3][pad + bands + pad] */
  int cin[MPE_LAYERS], pad[MPE_LAYERS], len[MPE_LAYERS];
  int pos;
  int harm[MPE_HARMONICS], offs[MPE_OFFSETS];
  float y[MPE_C * MPE_BANDS];
  float a[MPE_C * MPE_BANDS];
  float at[MPE_BANDS * MPE_C];
  float v[MPE_NOTES * MPE_D], u[MPE_NOTES * MPE_D], m[MPE_NOTES * MPE_R];
  float h[MPE_NOTES * MPE_H], hn[MPE_NOTES * MPE_H];
};

static const int mpe_dil[MPE_LAYERS] = {1, 1, 2, 4, 8, 16, 32, 64};
static const int mpe_offsets[MPE_OFFSETS] = {0, 1, -1, 2, -2, 5, -5, 7, -7, 12, -12, 19, -19, 24, -24};

static void mpe_norm(const mpe_w* w, const float* u, float* out) {
  float mu = 0, var = 0;
  for (int d = 0; d < MPE_D; d++) mu += u[d];
  mu /= MPE_D;
  for (int d = 0; d < MPE_D; d++) var += (u[d] - mu) * (u[d] - mu);
  float inv = 1.0f / sqrtf(var / MPE_D + 1e-5f);
  for (int d = 0; d < MPE_D; d++) out[d] = (u[d] - mu) * inv * w->nw[d] + w->nb[d];
}

#define MPE_SFX c
#define MPE_TGT
#include "mpe_cpu_generic.h"
#undef MPE_SFX
#undef MPE_TGT

static const mpe_kernels mpe_k_c = {k_dw_c, k_pw_c, k_gather_c, k_interval_c, k_gru_c};

#if MPE_AVX2
#define MPE_SFX avx2
#define MPE_TGT __attribute__((target("avx2,fma"), unused))
#include "mpe_cpu_generic.h"
#undef MPE_SFX
#undef MPE_TGT

/* Eight-lane versions of the kernels with short sums, accumulators held in registers. */
typedef float v8f __attribute__((vector_size(32), aligned(4)));
#define AVX __attribute__((target("avx2,fma")))

AVX static inline v8f v8_ld(const float* p) { return *(const v8f*)p; }
AVX static inline void v8_st(float* p, v8f v) { *(v8f*)p = v; }
AVX static inline v8f v8_relu(v8f v) { return (v8f)_mm256_max_ps((__m256)v, _mm256_setzero_ps()); }

AVX static void k_gather_v8(mpe_cpu* t) {
  const mpe_w* w = t->w;
  for (int p = 0; p < MPE_NOTES; p++) {
    v8f acc[8];
    for (int i = 0; i < 8; i++) acc[i] = v8_ld(w->gb + p * MPE_D + 8 * i);
    for (int k = 0; k < MPE_HARMONICS; k++) {
      int band = t->harm[k] + 3 * p;
      if (band < 0 || band >= MPE_BANDS) continue;
      const float* a = t->at + band * MPE_C;
      const float* g = w->g + k * MPE_C * MPE_D;
      for (int c = 0; c < MPE_C; c++, g += MPE_D)
        for (int i = 0; i < 8; i++) acc[i] += a[c] * v8_ld(g + 8 * i);
    }
    for (int i = 0; i < 8; i++) v8_st(t->v + p * MPE_D + 8 * i, v8_relu(acc[i]));
  }
}

AVX static void k_interval_v8(mpe_cpu* t) {
  const mpe_w* w = t->w;
  for (int p = 0; p < MPE_NOTES; p++) {
    v8f m0 = v8_ld(w->ib), m1 = v8_ld(w->ib + 8);
    for (int k = 0; k < MPE_OFFSETS; k++) {
      int q = p + t->offs[k];
      if (q < 0 || q >= MPE_NOTES) continue;
      const float* vq = t->v + q * MPE_D;
      const float* W = w->iw + k * MPE_D * MPE_R;
      for (int d = 0; d < MPE_D; d++, W += MPE_R) {
        m0 += vq[d] * v8_ld(W);
        m1 += vq[d] * v8_ld(W + 8);
      }
    }
    float mr[MPE_R];
    v8_st(mr, v8_relu(m0));
    v8_st(mr + 8, v8_relu(m1));
    v8f u[8];
    for (int i = 0; i < 8; i++) u[i] = v8_ld(t->v + p * MPE_D + 8 * i) + v8_ld(w->iob + 8 * i);
    for (int r = 0; r < MPE_R; r++)
      for (int i = 0; i < 8; i++) u[i] += mr[r] * v8_ld(w->io + r * MPE_D + 8 * i);
    float uu[MPE_D];
    for (int i = 0; i < 8; i++) v8_st(uu + 8 * i, u[i]);
    mpe_norm(w, uu, t->u + p * MPE_D);
  }
}

AVX static void k_gru_v8(const mpe_cpu* t, const float* u, const float* h, float* gi, float* gh) {
  const mpe_w* w = t->w;
  for (int g = 0; g < 3; g++) {
    v8f ai[8], ah[8];
    for (int i = 0; i < 8; i++) {
      ai[i] = v8_ld(w->wb + g * MPE_H + 8 * i);
      ah[i] = v8_ld(w->rb + g * MPE_H + 8 * i);
    }
    for (int c = 0; c < MPE_D; c++) {
      const float* row = w->wt + c * 3 * MPE_H + g * MPE_H;
      for (int i = 0; i < 8; i++) ai[i] += u[c] * v8_ld(row + 8 * i);
    }
    for (int c = 0; c < MPE_H; c++) {
      const float* row = w->rt + c * 3 * MPE_H + g * MPE_H;
      for (int i = 0; i < 8; i++) ah[i] += h[c] * v8_ld(row + 8 * i);
    }
    for (int i = 0; i < 8; i++) {
      v8_st(gi + g * MPE_H + 8 * i, ai[i]);
      v8_st(gh + g * MPE_H + 8 * i, ah[i]);
    }
  }
}
#undef AVX

static const mpe_kernels mpe_k_avx2 = {k_dw_avx2, k_pw_avx2, k_gather_v8, k_interval_v8, k_gru_v8};
#endif

#if MPE_NEON
static void k_dw_neon(float* restrict out, const float* const* r, const float* w, float b, int d) {
  int f = 0;
  for (; f + 16 <= MPE_BANDS; f += 16) {
    float32x4_t a0 = vdupq_n_f32(b), a1 = a0, a2 = a0, a3 = a0;
    for (int t = 0; t < 3; t++)
      for (int k = 0; k < 7; k++) {
        const float* s = r[t] + (k - 3) * d + f;
        const float wk = w[t * 7 + k];
        a0 = vfmaq_n_f32(a0, vld1q_f32(s), wk);
        a1 = vfmaq_n_f32(a1, vld1q_f32(s + 4), wk);
        a2 = vfmaq_n_f32(a2, vld1q_f32(s + 8), wk);
        a3 = vfmaq_n_f32(a3, vld1q_f32(s + 12), wk);
      }
    vst1q_f32(out + f, a0);
    vst1q_f32(out + f + 4, a1);
    vst1q_f32(out + f + 8, a2);
    vst1q_f32(out + f + 12, a3);
  }
  for (; f < MPE_BANDS; f += 4) {
    float32x4_t a0 = vdupq_n_f32(b);
    for (int t = 0; t < 3; t++)
      for (int k = 0; k < 7; k++) a0 = vfmaq_n_f32(a0, vld1q_f32(r[t] + (k - 3) * d + f), w[t * 7 + k]);
    vst1q_f32(out + f, a0);
  }
}

/* Four outputs by sixteen bands per block, the weights of a block held in registers. */
static void k_pw_neon(const mpe_cpu* t, int layer, const float* y, const float* res, size_t rs, float* dst, size_t ds) {
  const float *W = t->w->pww[layer], *b = t->w->pwb[layer];
  const float32x4_t zero = vdupq_n_f32(0);
  for (int o = 0; o < MPE_C; o += 4) {
    for (int f = 0; f < MPE_BANDS; f += 4) {
      float32x4_t acc[4];
      for (int i = 0; i < 4; i++) acc[i] = vdupq_n_f32(b[o + i]);
      for (int c = 0; c < MPE_C; c++) {
        float32x4_t yc = vld1q_f32(y + c * MPE_BANDS + f);
        for (int i = 0; i < 4; i++) acc[i] = vfmaq_n_f32(acc[i], yc, W[(o + i) * MPE_C + c]);
      }
      for (int i = 0; i < 4; i++)
        vst1q_f32(dst + (o + i) * ds + f, vaddq_f32(vld1q_f32(res + (o + i) * rs + f), vmaxq_f32(acc[i], zero)));
    }
  }
}

static void k_gather_neon(mpe_cpu* t) {
  const mpe_w* w = t->w;
  const float32x4_t zero = vdupq_n_f32(0);
  for (int p = 0; p < MPE_NOTES; p++) {
    float32x4_t acc[16];
    for (int i = 0; i < 16; i++) acc[i] = vld1q_f32(w->gb + p * MPE_D + 4 * i);
    for (int k = 0; k < MPE_HARMONICS; k++) {
      int band = t->harm[k] + 3 * p;
      if (band < 0 || band >= MPE_BANDS) continue;
      const float* a = t->at + band * MPE_C;
      const float* g = w->g + k * MPE_C * MPE_D;
      for (int c = 0; c < MPE_C; c++, g += MPE_D) {
        const float s = a[c];
        for (int i = 0; i < 16; i++) acc[i] = vfmaq_n_f32(acc[i], vld1q_f32(g + 4 * i), s);
      }
    }
    for (int i = 0; i < 16; i++) vst1q_f32(t->v + p * MPE_D + 4 * i, vmaxq_f32(acc[i], zero));
  }
}

static void k_interval_neon(mpe_cpu* t) {
  const mpe_w* w = t->w;
  const float32x4_t zero = vdupq_n_f32(0);
  for (int p = 0; p < MPE_NOTES; p++) {
    float32x4_t m[4];
    for (int i = 0; i < 4; i++) m[i] = vld1q_f32(w->ib + 4 * i);
    for (int k = 0; k < MPE_OFFSETS; k++) {
      int q = p + t->offs[k];
      if (q < 0 || q >= MPE_NOTES) continue;
      const float* vq = t->v + q * MPE_D;
      const float* W = w->iw + k * MPE_D * MPE_R;
      for (int d = 0; d < MPE_D; d++, W += MPE_R) {
        const float s = vq[d];
        for (int i = 0; i < 4; i++) m[i] = vfmaq_n_f32(m[i], vld1q_f32(W + 4 * i), s);
      }
    }
    float mr[MPE_R];
    for (int i = 0; i < 4; i++) vst1q_f32(mr + 4 * i, vmaxq_f32(m[i], zero));
    float32x4_t u[16];
    for (int i = 0; i < 16; i++) u[i] = vaddq_f32(vld1q_f32(t->v + p * MPE_D + 4 * i), vld1q_f32(w->iob + 4 * i));
    for (int r = 0; r < MPE_R; r++)
      for (int i = 0; i < 16; i++) u[i] = vfmaq_n_f32(u[i], vld1q_f32(w->io + r * MPE_D + 4 * i), mr[r]);
    float uu[MPE_D];
    for (int i = 0; i < 16; i++) vst1q_f32(uu + 4 * i, u[i]);
    mpe_norm(w, uu, t->u + p * MPE_D);
  }
}

/* One gate (64 outputs) at a time keeps its accumulators in sixteen registers. */
static void k_gru_neon(const mpe_cpu* t, const float* u, const float* h, float* gi, float* gh) {
  const mpe_w* w = t->w;
  for (int g = 0; g < 3; g++) {
    float32x4_t ai[16], ah[16];
    for (int i = 0; i < 16; i++) {
      ai[i] = vld1q_f32(w->wb + g * MPE_H + 4 * i);
      ah[i] = vld1q_f32(w->rb + g * MPE_H + 4 * i);
    }
    for (int c = 0; c < MPE_D; c++) {
      const float* row = w->wt + c * 3 * MPE_H + g * MPE_H;
      for (int i = 0; i < 16; i++) ai[i] = vfmaq_n_f32(ai[i], vld1q_f32(row + 4 * i), u[c]);
    }
    for (int c = 0; c < MPE_H; c++) {
      const float* row = w->rt + c * 3 * MPE_H + g * MPE_H;
      for (int i = 0; i < 16; i++) ah[i] = vfmaq_n_f32(ah[i], vld1q_f32(row + 4 * i), h[c]);
    }
    for (int i = 0; i < 16; i++) {
      vst1q_f32(gi + g * MPE_H + 4 * i, ai[i]);
      vst1q_f32(gh + g * MPE_H + 4 * i, ah[i]);
    }
  }
}

static const mpe_kernels mpe_k_neon = {k_dw_neon, k_pw_neon, k_gather_neon, k_interval_neon, k_gru_neon};
#endif

#if MPE_FP16
/* fp16 products summed in fp16 over one short run (24 channels, 64 inputs), each run added in fp32. */
MPE_F16 static void k_pw_fp16(const mpe_cpu* t, int layer, const float* y, const float* res, size_t rs, float* dst,
                              size_t ds) {
  const float* b = t->w->pwb[layer];
  const float16_t* w16 = t->w16->pww[layer];
  const float32x4_t zero = vdupq_n_f32(0);
  for (int o = 0; o < MPE_C; o += 4) {
    for (int f = 0; f < MPE_BANDS; f += 4) {
      float16x4_t acc[4];
      for (int i = 0; i < 4; i++) acc[i] = vdup_n_f16(0);
      for (int c = 0; c < MPE_C; c++) {
        float16x4_t yc = vcvt_f16_f32(vld1q_f32(y + c * MPE_BANDS + f));
        for (int i = 0; i < 4; i++) acc[i] = vfma_n_f16(acc[i], yc, w16[(o + i) * MPE_C + c]);
      }
      for (int i = 0; i < 4; i++) {
        float32x4_t s = vaddq_f32(vcvt_f32_f16(acc[i]), vdupq_n_f32(b[o + i]));
        vst1q_f32(dst + (o + i) * ds + f, vaddq_f32(vld1q_f32(res + (o + i) * rs + f), vmaxq_f32(s, zero)));
      }
    }
  }
}

MPE_F16 static void k_gather_fp16(mpe_cpu* t) {
  const mpe_w* w = t->w;
  const float32x4_t zero = vdupq_n_f32(0);
  for (int p = 0; p < MPE_NOTES; p++) {
    float32x4_t acc[16];
    for (int i = 0; i < 16; i++) acc[i] = vld1q_f32(w->gb + p * MPE_D + 4 * i);
    for (int k = 0; k < MPE_HARMONICS; k++) {
      int band = t->harm[k] + 3 * p;
      if (band < 0 || band >= MPE_BANDS) continue;
      const float* a = t->at + band * MPE_C;
      const float16_t* g = t->w16->g + k * MPE_C * MPE_D;
      float16x8_t run[8];
      for (int i = 0; i < 8; i++) run[i] = vdupq_n_f16(0);
      for (int c = 0; c < MPE_C; c++, g += MPE_D) {
        const float16_t s = (float16_t)a[c];
        for (int i = 0; i < 8; i++) run[i] = vfmaq_n_f16(run[i], vld1q_f16(g + 8 * i), s);
      }
      for (int i = 0; i < 8; i++) {
        acc[2 * i] = vaddq_f32(acc[2 * i], vcvt_f32_f16(vget_low_f16(run[i])));
        acc[2 * i + 1] = vaddq_f32(acc[2 * i + 1], vcvt_high_f32_f16(run[i]));
      }
    }
    for (int i = 0; i < 16; i++) vst1q_f32(t->v + p * MPE_D + 4 * i, vmaxq_f32(acc[i], zero));
  }
}

MPE_F16 static void k_interval_fp16(mpe_cpu* t) {
  const mpe_w* w = t->w;
  const float32x4_t zero = vdupq_n_f32(0);
  for (int p = 0; p < MPE_NOTES; p++) {
    float32x4_t m[4];
    for (int i = 0; i < 4; i++) m[i] = vld1q_f32(w->ib + 4 * i);
    for (int k = 0; k < MPE_OFFSETS; k++) {
      int q = p + t->offs[k];
      if (q < 0 || q >= MPE_NOTES) continue;
      const float* vq = t->v + q * MPE_D;
      const float16_t* W = t->w16->iw + k * MPE_D * MPE_R;
      float16x8_t run0 = vdupq_n_f16(0), run1 = run0;
      for (int d = 0; d < MPE_D; d++, W += MPE_R) {
        const float16_t s = (float16_t)vq[d];
        run0 = vfmaq_n_f16(run0, vld1q_f16(W), s);
        run1 = vfmaq_n_f16(run1, vld1q_f16(W + 8), s);
      }
      m[0] = vaddq_f32(m[0], vcvt_f32_f16(vget_low_f16(run0)));
      m[1] = vaddq_f32(m[1], vcvt_high_f32_f16(run0));
      m[2] = vaddq_f32(m[2], vcvt_f32_f16(vget_low_f16(run1)));
      m[3] = vaddq_f32(m[3], vcvt_high_f32_f16(run1));
    }
    float mr[MPE_R];
    for (int i = 0; i < 4; i++) vst1q_f32(mr + 4 * i, vmaxq_f32(m[i], zero));
    float32x4_t u[16];
    for (int i = 0; i < 16; i++) u[i] = vaddq_f32(vld1q_f32(t->v + p * MPE_D + 4 * i), vld1q_f32(w->iob + 4 * i));
    for (int r = 0; r < MPE_R; r++)
      for (int i = 0; i < 16; i++) u[i] = vfmaq_n_f32(u[i], vld1q_f32(w->io + r * MPE_D + 4 * i), mr[r]);
    float uu[MPE_D];
    for (int i = 0; i < 16; i++) vst1q_f32(uu + 4 * i, u[i]);
    mpe_norm(w, uu, t->u + p * MPE_D);
  }
}

MPE_F16 static void k_gru_fp16(const mpe_cpu* t, const float* u, const float* h, float* gi, float* gh) {
  const mpe_w* w = t->w;
  float16_t u16[MPE_D], h16[MPE_H];
  for (int c = 0; c < MPE_D; c += 4) vst1_f16(u16 + c, vcvt_f16_f32(vld1q_f32(u + c)));
  for (int c = 0; c < MPE_H; c += 4) vst1_f16(h16 + c, vcvt_f16_f32(vld1q_f32(h + c)));
  for (int g = 0; g < 3; g++) {
    float16x8_t ai[8], ah[8];
    for (int i = 0; i < 8; i++) ai[i] = ah[i] = vdupq_n_f16(0);
    for (int c = 0; c < MPE_D; c++) {
      const float16_t* row = t->w16->wt + c * 3 * MPE_H + g * MPE_H;
      for (int i = 0; i < 8; i++) ai[i] = vfmaq_n_f16(ai[i], vld1q_f16(row + 8 * i), u16[c]);
    }
    for (int c = 0; c < MPE_H; c++) {
      const float16_t* row = t->w16->rt + c * 3 * MPE_H + g * MPE_H;
      for (int i = 0; i < 8; i++) ah[i] = vfmaq_n_f16(ah[i], vld1q_f16(row + 8 * i), h16[c]);
    }
    for (int i = 0; i < 8; i++) {
      const int j = g * MPE_H + 8 * i;
      vst1q_f32(gi + j, vaddq_f32(vld1q_f32(w->wb + j), vcvt_f32_f16(vget_low_f16(ai[i]))));
      vst1q_f32(gi + j + 4, vaddq_f32(vld1q_f32(w->wb + j + 4), vcvt_high_f32_f16(ai[i])));
      vst1q_f32(gh + j, vaddq_f32(vld1q_f32(w->rb + j), vcvt_f32_f16(vget_low_f16(ah[i]))));
      vst1q_f32(gh + j + 4, vaddq_f32(vld1q_f32(w->rb + j + 4), vcvt_high_f32_f16(ah[i])));
    }
  }
}

static const mpe_kernels mpe_k_fp16 = {k_dw_neon, k_pw_fp16, k_gather_fp16, k_interval_fp16, k_gru_fp16};
#endif

int mpe_cpu_fp16_supported(void) {
#if !MPE_FP16
  return 0;
#elif defined(__ARM_FEATURE_FP16_VECTOR_ARITHMETIC)
  return 1;
#elif defined(__APPLE__)
  int v = 0;
  size_t n = sizeof(v);
  return sysctlbyname("hw.optional.arm.FEAT_FP16", &v, &n, NULL, 0) == 0 && v;
#elif defined(__linux__) || defined(__ANDROID__)
  return (getauxval(AT_HWCAP) & (1UL << 10)) != 0; /* HWCAP_ASIMDHP */
#else
  return 0;
#endif
}

static float* mpe_row(mpe_cpu* t, int layer, int c, int s) {
  return t->slot[layer] + ((size_t)c * 3 + (size_t)s) * (size_t)t->len[layer] + (size_t)t->pad[layer];
}

static float mpe_sigmoid(float x) { return 1.0f / (1.0f + expf(-x)); }

static int cpu_step(void* ctx, const float* x, float* logits) {
  mpe_cpu* t = (mpe_cpu*)ctx;
  const mpe_w* w = t->w;
  const mpe_kernels* k = t->k;
  const int cur = t->pos, frames[3] = {(cur + 1) % 3, (cur + 2) % 3, cur};
  for (int c = 0; c < 2; c++) {
    float* r = mpe_row(t, 0, c, cur);
    for (int f = 0; f < MPE_BANDS; f++) r[f] = (x[c * MPE_BANDS + f] - w->mean[c * MPE_BANDS + f]) / w->std[c * MPE_BANDS + f];
  }
  for (int o = 0; o < MPE_C; o++) {
    float* out = t->y + o * MPE_BANDS;
    for (int i = 0; i < 2; i++) {
      const float* r[3] = {mpe_row(t, 0, i, frames[0]), mpe_row(t, 0, i, frames[1]), mpe_row(t, 0, i, frames[2])};
      k->dw(i == 0 ? out : t->a, r, w->c0w + (o * 2 + i) * 21, i == 0 ? w->c0b[o] : 0, 1);
    }
    float* dst = mpe_row(t, 1, o, cur);
    for (int f = 0; f < MPE_BANDS; f++) {
      float s = out[f] + t->a[f];
      dst[f] = s > 0 ? s : 0;
    }
  }
  for (int l = 1; l < MPE_LAYERS; l++) {
    for (int c = 0; c < MPE_C; c++) {
      const float* r[3] = {mpe_row(t, l, c, frames[0]), mpe_row(t, l, c, frames[1]), mpe_row(t, l, c, frames[2])};
      k->dw(t->y + c * MPE_BANDS, r, w->dww[l - 1] + c * 21, w->dwb[l - 1][c], mpe_dil[l]);
    }
    const float* res = mpe_row(t, l, 0, cur);
    size_t rs = 3 * (size_t)t->len[l];
    if (l + 1 < MPE_LAYERS)
      k->pw(t, l - 1, t->y, res, rs, mpe_row(t, l + 1, 0, cur), 3 * (size_t)t->len[l + 1]);
    else
      k->pw(t, l - 1, t->y, res, rs, t->a, MPE_BANDS);
  }
  for (int c = 0; c < MPE_C; c++)
    for (int f = 0; f < MPE_BANDS; f++) t->at[f * MPE_C + c] = t->a[c * MPE_BANDS + f];
  k->gather(t);
  k->interval(t);
  for (int p = 0; p < MPE_NOTES; p++) {
    float gi[3 * MPE_H], gh[3 * MPE_H];
    const float* h = t->h + p * MPE_H;
    float* hn = t->hn + p * MPE_H;
    k->gru(t, t->u + p * MPE_D, h, gi, gh);
    for (int j = 0; j < MPE_H; j++) {
      float z = mpe_sigmoid(gi[j] + gh[j]);
      float r = mpe_sigmoid(gi[MPE_H + j] + gh[MPE_H + j]);
      float n = tanhf(gi[2 * MPE_H + j] + r * gh[2 * MPE_H + j]);
      hn[j] = n + z * (h[j] - n);
    }
    for (int j = 0; j < MPE_HEADS; j++) {
      float s = w->pb[p * MPE_HEADS + j];
      for (int c = 0; c < MPE_H; c++) s += w->pw[j * MPE_H + c] * hn[c];
      logits[p * MPE_HEADS + j] = s;
    }
  }
  memcpy(t->h, t->hn, sizeof(t->h));
  t->pos = (cur + 1) % 3;
  return 1;
}

/* State layout s_l[c][0] the older frame, s_l[c][1] the newer. */
static void cpu_get_state(void* ctx, float* s) {
  mpe_cpu* t = (mpe_cpu*)ctx;
  const int older = (t->pos + 1) % 3, newer = (t->pos + 2) % 3;
  for (int l = 0; l < MPE_LAYERS; l++)
    for (int c = 0; c < t->cin[l]; c++) {
      memcpy(s, mpe_row(t, l, c, older), sizeof(float) * MPE_BANDS);
      memcpy(s + MPE_BANDS, mpe_row(t, l, c, newer), sizeof(float) * MPE_BANDS);
      s += 2 * MPE_BANDS;
    }
  memcpy(s, t->h, sizeof(t->h));
}

static void cpu_set_state(void* ctx, const float* s) {
  mpe_cpu* t = (mpe_cpu*)ctx;
  const int older = (t->pos + 1) % 3, newer = (t->pos + 2) % 3;
  for (int l = 0; l < MPE_LAYERS; l++)
    for (int c = 0; c < t->cin[l]; c++) {
      memcpy(mpe_row(t, l, c, older), s, sizeof(float) * MPE_BANDS);
      memcpy(mpe_row(t, l, c, newer), s + MPE_BANDS, sizeof(float) * MPE_BANDS);
      s += 2 * MPE_BANDS;
    }
  memcpy(t->h, s, sizeof(t->h));
}

static void cpu_destroy(void* ctx) {
  mpe_cpu* t = (mpe_cpu*)ctx;
  if (t == NULL) return;
  for (int l = 0; l < MPE_LAYERS; l++) free(t->slot[l]);
  free(t->w);
#if MPE_FP16
  free(t->w16);
#endif
  free(t);
}

/* Reads the file's tensors (LAYOUT in tool/export_mpe.py) into the kernels' layouts. */
static int mpe_load(mpe_w* w, const void* bytes, size_t size) {
  enum { COUNT = 85789 };
  const unsigned char* b = (const unsigned char*)bytes;
  uint32_t head[3];
  if (bytes == NULL || size < 16 || memcmp(b, "MPEW", 4) != 0) return 0;
  memcpy(head, b + 4, sizeof(head));
  if (head[0] != MPE_WEIGHTS_VERSION || head[1] != COUNT || size != 16 + (size_t)COUNT * 4) return 0;
  float* all = (float*)malloc(sizeof(float) * COUNT);
  if (all == NULL) return 0;
  memcpy(all, b + 16, sizeof(float) * COUNT);
  const float* s = all;
#define TAKE(dst, n)                    \
  do {                                  \
    memcpy((dst), s, sizeof(float) * (n)); \
    s += (n);                           \
  } while (0)
  TAKE(w->mean, MPE_IN);
  TAKE(w->std, MPE_IN);
  TAKE(w->c0w, MPE_C * 2 * 21);
  TAKE(w->c0b, MPE_C);
  for (int l = 0; l < 7; l++) {
    TAKE(w->dww[l], MPE_C * 21);
    TAKE(w->dwb[l], MPE_C);
    TAKE(w->pww[l], MPE_C * MPE_C);
    TAKE(w->pwb[l], MPE_C);
  }
  TAKE(w->g, MPE_HARMONICS * MPE_C * MPE_D);
  float gather_b[MPE_D];
  TAKE(gather_b, MPE_D);
  TAKE(w->gb, MPE_NOTES * MPE_D);
  for (int p = 0; p < MPE_NOTES; p++)
    for (int d = 0; d < MPE_D; d++) w->gb[p * MPE_D + d] += gather_b[d];
  TAKE(w->iw, MPE_OFFSETS * MPE_D * MPE_R);
  TAKE(w->ib, MPE_R);
  TAKE(w->io, MPE_R * MPE_D);
  TAKE(w->iob, MPE_D);
  TAKE(w->nw, MPE_D);
  TAKE(w->nb, MPE_D);
  for (int j = 0; j < 3 * MPE_H; j++)
    for (int c = 0; c < MPE_D; c++) w->wt[c * 3 * MPE_H + j] = s[j * MPE_D + c];
  s += 3 * MPE_H * MPE_D;
  for (int j = 0; j < 3 * MPE_H; j++)
    for (int c = 0; c < MPE_H; c++) w->rt[c * 3 * MPE_H + j] = s[j * MPE_H + c];
  s += 3 * MPE_H * MPE_H;
  TAKE(w->wb, 3 * MPE_H);
  TAKE(w->rb, 3 * MPE_H);
  TAKE(w->pw, MPE_HEADS * MPE_H);
  float presence_b[MPE_HEADS];
  TAKE(presence_b, MPE_HEADS);
  TAKE(w->pb, MPE_NOTES * MPE_HEADS);
  for (int p = 0; p < MPE_NOTES; p++)
    for (int j = 0; j < MPE_HEADS; j++) w->pb[p * MPE_HEADS + j] += presence_b[j];
#undef TAKE
  int ok = s == all + COUNT;
  free(all);
  return ok;
}

int mpe_weights_constants(const void* weights, size_t size, mpe_constants* out) {
  mpe_w* w = (mpe_w*)malloc(sizeof(mpe_w));
  int ok = w != NULL && mpe_load(w, weights, size);
  if (ok) {
    memcpy(out->mean, w->mean, sizeof(out->mean));
    memcpy(out->std, w->std, sizeof(out->std));
    memcpy(out->note_bias, w->gb, sizeof(out->note_bias));
    memcpy(out->presence_bias, w->pb, sizeof(out->presence_bias));
  }
  free(w);
  return ok;
}

int mpe_cpu_open(mpe_backend* b, const void* weights, size_t size, int fp16) {
  memset(b, 0, sizeof(*b));
  if (fp16 && !mpe_cpu_fp16_supported()) return 0;
  mpe_cpu* t = (mpe_cpu*)calloc(1, sizeof(mpe_cpu));
  if (t == NULL) return 0;
  t->w = (mpe_w*)malloc(sizeof(mpe_w));
  int ok = t->w != NULL && mpe_load(t->w, weights, size);
  for (int l = 0; ok && l < MPE_LAYERS; l++) {
    t->cin[l] = l == 0 ? 2 : MPE_C;
    t->pad[l] = 3 * mpe_dil[l];
    t->len[l] = MPE_BANDS + 2 * t->pad[l];
    t->slot[l] = (float*)calloc((size_t)t->cin[l] * 3 * (size_t)t->len[l], sizeof(float));
    ok = t->slot[l] != NULL;
  }
  for (int i = 0; i < MPE_HARMONICS; i++) {
    double h = i == 0 ? 0.5 : i == 1 ? 1 : i == 2 ? 1.5 : i - 1;
    t->harm[i] = 1 + (int)floor(36 * log2(h) + 0.5);
  }
  memcpy(t->offs, mpe_offsets, sizeof(mpe_offsets));
  t->k = &mpe_k_c;
#if MPE_AVX2
  __builtin_cpu_init();
  if (__builtin_cpu_supports("avx2") && __builtin_cpu_supports("fma")) t->k = &mpe_k_avx2;
#endif
#if MPE_NEON
  t->k = &mpe_k_neon;
#endif
#if MPE_FP16
  if (ok && fp16) {
    t->w16 = (mpe_w16*)malloc(sizeof(mpe_w16));
    ok = t->w16 != NULL;
    for (int l = 0; ok && l < 7; l++)
      for (int i = 0; i < MPE_C * MPE_C; i++) t->w16->pww[l][i] = (float16_t)t->w->pww[l][i];
    for (int i = 0; ok && i < MPE_HARMONICS * MPE_C * MPE_D; i++) t->w16->g[i] = (float16_t)t->w->g[i];
    for (int i = 0; ok && i < MPE_OFFSETS * MPE_D * MPE_R; i++) t->w16->iw[i] = (float16_t)t->w->iw[i];
    for (int i = 0; ok && i < MPE_D * 3 * MPE_H; i++) t->w16->wt[i] = (float16_t)t->w->wt[i];
    for (int i = 0; ok && i < MPE_H * 3 * MPE_H; i++) t->w16->rt[i] = (float16_t)t->w->rt[i];
    t->k = &mpe_k_fp16;
  }
#endif
  if (!ok) {
    cpu_destroy(t);
    return 0;
  }
  b->kind = fp16 ? MPE_CPU_FP16 : MPE_CPU;
  b->ctx = t;
  b->step = cpu_step;
  b->get_state = cpu_get_state;
  b->set_state = cpu_set_state;
  b->destroy = cpu_destroy;
  return 1;
}
