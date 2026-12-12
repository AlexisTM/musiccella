#include "audio_io.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>

#include "pffft.h"

#define SP_PI 3.14159265358979323846

/* Double precision real FFT plan: a half-size complex radix-2 FFT plus the
   split that turns it into the spectrum of a real signal. */
typedef struct ai_spec {
  int n;
  int h;
  int* rev;
  double* cs;
  double* sn;
  double* wc;
  double* ws;
  double* re;
  double* im;
  /* Float PFFFT (SIMD) when it takes the size; the double radix-2 above otherwise. */
  PFFFT_Setup* fast;
  float *fin, *fout, *fwork;
} ai_spec;

AI_API void ai_spec_destroy(void* p) {
  ai_spec* s = (ai_spec*)p;
  if (s == NULL) return;
  free(s->rev);
  free(s->cs);
  free(s->sn);
  free(s->wc);
  free(s->ws);
  free(s->re);
  free(s->im);
  if (s->fast) pffft_destroy_setup(s->fast);
  pffft_aligned_free(s->fin);
  pffft_aligned_free(s->fout);
  pffft_aligned_free(s->fwork);
  free(s);
}

AI_API void* ai_spec_create(int32_t nfft) {
  if (nfft < 4 || (nfft & (nfft - 1)) != 0) return NULL;
  ai_spec* s = (ai_spec*)calloc(1, sizeof(ai_spec));
  if (s == NULL) return NULL;
  s->n = nfft;
  s->h = nfft / 2;
  if (pffft_is_valid_size(nfft, PFFFT_REAL)) {
    s->fast = pffft_new_setup(nfft, PFFFT_REAL);
    s->fin = (float*)pffft_aligned_malloc(sizeof(float) * (size_t)nfft);
    s->fout = (float*)pffft_aligned_malloc(sizeof(float) * (size_t)nfft);
    s->fwork = (float*)pffft_aligned_malloc(sizeof(float) * (size_t)nfft);
    if (s->fast && s->fin && s->fout && s->fwork) return s;
    if (s->fast) pffft_destroy_setup(s->fast);
    pffft_aligned_free(s->fin);
    pffft_aligned_free(s->fout);
    pffft_aligned_free(s->fwork);
    s->fast = NULL;
    s->fin = s->fout = s->fwork = NULL;
  }
  int h = s->h;
  s->rev = (int*)malloc(sizeof(int) * (size_t)h);
  s->cs = (double*)malloc(sizeof(double) * (size_t)(h / 2 + 1));
  s->sn = (double*)malloc(sizeof(double) * (size_t)(h / 2 + 1));
  s->wc = (double*)malloc(sizeof(double) * (size_t)(h + 1));
  s->ws = (double*)malloc(sizeof(double) * (size_t)(h + 1));
  s->re = (double*)malloc(sizeof(double) * (size_t)h);
  s->im = (double*)malloc(sizeof(double) * (size_t)h);
  if (!s->rev || !s->cs || !s->sn || !s->wc || !s->ws || !s->re || !s->im) {
    ai_spec_destroy(s);
    return NULL;
  }
  int bits = 0;
  while ((1 << bits) < h) bits++;
  for (int i = 0; i < h; i++) {
    int r = 0;
    for (int b = 0; b < bits; b++) r |= ((i >> b) & 1) << (bits - 1 - b);
    s->rev[i] = r;
  }
  for (int k = 0; k <= h / 2; k++) {
    s->cs[k] = cos(2.0 * SP_PI * k / h);
    s->sn[k] = sin(2.0 * SP_PI * k / h);
  }
  for (int k = 0; k <= h; k++) {
    s->wc[k] = cos(2.0 * SP_PI * k / nfft);
    s->ws[k] = sin(2.0 * SP_PI * k / nfft);
  }
  return s;
}

static void spec_cfft(const ai_spec* s, double* re, double* im) {
  int h = s->h;
  for (int i = 0; i < h; i++) {
    int j = s->rev[i];
    if (j > i) {
      double t = re[i];
      re[i] = re[j];
      re[j] = t;
      t = im[i];
      im[i] = im[j];
      im[j] = t;
    }
  }
  for (int len = 2; len <= h; len <<= 1) {
    int half = len >> 1, step = h / len;
    for (int i = 0; i < h; i += len) {
      for (int k = 0; k < half; k++) {
        double wr = s->cs[k * step], wi = -s->sn[k * step];
        int a = i + k, b = a + half;
        double xr = re[b] * wr - im[b] * wi;
        double xi = re[b] * wi + im[b] * wr;
        re[b] = re[a] - xr;
        im[b] = im[a] - xi;
        re[a] += xr;
        im[a] += xi;
      }
    }
  }
}

/* Power of bins 0..nfft/2 of x[0..n) zero padded to nfft. */
AI_API int32_t ai_spec_power(void* p, const double* x, int32_t n, double* power) {
  ai_spec* s = (ai_spec*)p;
  if (s == NULL || n > s->n) return 0;
  int h = s->h;
  if (s->fast) {
    for (int i = 0; i < s->n; i++) s->fin[i] = i < n ? (float)x[i] : 0.0f;
    pffft_transform_ordered(s->fast, s->fin, s->fout, s->fwork, PFFFT_FORWARD);
    const float* o = s->fout;
    power[0] = (double)o[0] * o[0];
    power[h] = (double)o[1] * o[1];
    for (int k = 1; k < h; k++) power[k] = (double)o[2 * k] * o[2 * k] + (double)o[2 * k + 1] * o[2 * k + 1];
    return h + 1;
  }
  for (int k = 0; k < h; k++) {
    int i = 2 * k;
    s->re[k] = i < n ? x[i] : 0.0;
    s->im[k] = i + 1 < n ? x[i + 1] : 0.0;
  }
  spec_cfft(s, s->re, s->im);
  for (int k = 0; k <= h; k++) {
    int a = k % h, b = (h - k) % h;
    double zr = s->re[a], zi = s->im[a];
    double cr = s->re[b], ci = -s->im[b];
    double er = (zr + cr) * 0.5, ei = (zi + ci) * 0.5;
    double orr = (zi - ci) * 0.5, oi = -(zr - cr) * 0.5;
    double wr = s->wc[k], wi = -s->ws[k];
    double xr = er + wr * orr - wi * oi;
    double xi = ei + wr * oi + wi * orr;
    power[k] = xr * xr + xi * xi;
  }
  return h + 1;
}

/* Exact DTFT power of x[0..n) at k frequencies (Hz), four at a time so the
   Goertzel recurrences overlap. */
AI_API void ai_dtft_power(const double* x, int32_t n, const double* hz, int32_t k, double sample_rate, double* power) {
  int j = 0;
  for (; j + 4 <= k; j += 4) {
    double c0 = 2 * cos(2 * SP_PI * hz[j] / sample_rate), c1 = 2 * cos(2 * SP_PI * hz[j + 1] / sample_rate);
    double c2 = 2 * cos(2 * SP_PI * hz[j + 2] / sample_rate), c3 = 2 * cos(2 * SP_PI * hz[j + 3] / sample_rate);
    double a1 = 0, a2 = 0, b1 = 0, b2 = 0, d1 = 0, d2 = 0, e1 = 0, e2 = 0;
    for (int i = 0; i < n; i++) {
      double v = x[i];
      double a0 = v + c0 * a1 - a2, b0 = v + c1 * b1 - b2, d0 = v + c2 * d1 - d2, e0 = v + c3 * e1 - e2;
      a2 = a1;
      a1 = a0;
      b2 = b1;
      b1 = b0;
      d2 = d1;
      d1 = d0;
      e2 = e1;
      e1 = e0;
    }
    power[j] = a1 * a1 + a2 * a2 - c0 * a1 * a2;
    power[j + 1] = b1 * b1 + b2 * b2 - c1 * b1 * b2;
    power[j + 2] = d1 * d1 + d2 * d2 - c2 * d1 * d2;
    power[j + 3] = e1 * e1 + e2 * e2 - c3 * e1 * e2;
  }
  for (; j < k; j++) {
    double c = 2 * cos(2 * SP_PI * hz[j] / sample_rate);
    double s1 = 0, s2 = 0;
    for (int i = 0; i < n; i++) {
      double s0 = x[i] + c * s1 - s2;
      s2 = s1;
      s1 = s0;
    }
    power[j] = s1 * s1 + s2 * s2 - c * s1 * s2;
  }
}

/* Low-passes x[0..n) with a linear phase windowed sinc and keeps every
   factor-th sample, only where the filter fully overlaps the input. The
   passband reaches 0.4 of the new rate with no frequency shift; what would
   fold back onto it, from 0.6 up, is about 75 dB down. Returns the output
   length. */
AI_API int32_t ai_decimate(const double* x, int32_t n, int32_t factor, double* out) {
  if (factor <= 1) {
    memcpy(out, x, sizeof(double) * (size_t)n);
    return n;
  }
  int taps = 28 * factor + 1;
  double* h = (double*)malloc(sizeof(double) * (size_t)taps);
  if (h == NULL) return 0;
  double fc = 0.5 / factor;
  int mid = taps / 2;
  double sum = 0;
  for (int k = 0; k < taps; k++) {
    double t = k - mid;
    double sinc = t == 0 ? 2 * fc : sin(2 * SP_PI * fc * t) / (SP_PI * t);
    double w = 0.42 - 0.5 * cos(2 * SP_PI * k / (taps - 1)) + 0.08 * cos(4 * SP_PI * k / (taps - 1));
    h[k] = sinc * w;
    sum += h[k];
  }
  int m = 0;
  for (int j = (mid + factor - 1) / factor; j * factor + mid < n; j++) {
    const double* p = x + j * factor - mid;
    double acc = 0;
    for (int k = 0; k < taps; k++) acc += h[k] * p[k];
    out[m++] = acc / sum;
  }
  free(h);
  return m;
}
