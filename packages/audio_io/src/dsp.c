#include "audio_io.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>

#define AI_PI 3.14159265358979323846

typedef struct cfft {
  int n;
  int* rev;
  float* cs;
  float* sn;
} cfft;

static void cfft_free(cfft* p) {
  if (p == NULL) return;
  free(p->rev);
  free(p->cs);
  free(p->sn);
  free(p);
}

static cfft* cfft_new(int n) {
  cfft* p = (cfft*)calloc(1, sizeof(cfft));
  if (p == NULL) return NULL;
  p->n = n;
  p->rev = (int*)malloc(sizeof(int) * (size_t)n);
  p->cs = (float*)malloc(sizeof(float) * (size_t)(n / 2 + 1));
  p->sn = (float*)malloc(sizeof(float) * (size_t)(n / 2 + 1));
  if (!p->rev || !p->cs || !p->sn) {
    cfft_free(p);
    return NULL;
  }
  int bits = 0;
  while ((1 << bits) < n) bits++;
  for (int i = 0; i < n; i++) {
    int r = 0;
    for (int b = 0; b < bits; b++)
      if ((i >> b) & 1) r |= 1 << (bits - 1 - b);
    p->rev[i] = r;
  }
  for (int k = 0; k <= n / 2; k++) {
    p->cs[k] = (float)cos(2.0 * AI_PI * k / n);
    p->sn[k] = (float)sin(2.0 * AI_PI * k / n);
  }
  return p;
}

static void cfft_run(const cfft* p, float* re, float* im, int inverse) {
  int n = p->n;
  for (int i = 0; i < n; i++) {
    int j = p->rev[i];
    if (j > i) {
      float t = re[i];
      re[i] = re[j];
      re[j] = t;
      t = im[i];
      im[i] = im[j];
      im[j] = t;
    }
  }
  for (int len = 2; len <= n; len <<= 1) {
    int half = len / 2, step = n / len;
    for (int i = 0; i < n; i += len) {
      for (int j = 0; j < half; j++) {
        float wr = p->cs[j * step];
        float wi = inverse ? p->sn[j * step] : -p->sn[j * step];
        int a = i + j, b = a + half;
        float xr = re[b] * wr - im[b] * wi;
        float xi = re[b] * wi + im[b] * wr;
        re[b] = re[a] - xr;
        im[b] = im[a] - xi;
        re[a] += xr;
        im[a] += xi;
      }
    }
  }
}

typedef struct rfft {
  int n;
  cfft* half;
  float* re;
  float* im;
  float* wc;
  float* ws;
} rfft;

static void rfft_free(rfft* p) {
  if (p == NULL) return;
  cfft_free(p->half);
  free(p->re);
  free(p->im);
  free(p->wc);
  free(p->ws);
  free(p);
}

static rfft* rfft_new(int n) {
  rfft* p = (rfft*)calloc(1, sizeof(rfft));
  if (p == NULL) return NULL;
  p->n = n;
  p->half = cfft_new(n / 2);
  p->re = (float*)malloc(sizeof(float) * (size_t)(n / 2));
  p->im = (float*)malloc(sizeof(float) * (size_t)(n / 2));
  p->wc = (float*)malloc(sizeof(float) * (size_t)(n / 2 + 1));
  p->ws = (float*)malloc(sizeof(float) * (size_t)(n / 2 + 1));
  if (!p->half || !p->re || !p->im || !p->wc || !p->ws) {
    rfft_free(p);
    return NULL;
  }
  for (int k = 0; k <= n / 2; k++) {
    p->wc[k] = (float)cos(2.0 * AI_PI * k / n);
    p->ws[k] = (float)sin(2.0 * AI_PI * k / n);
  }
  return p;
}

/* Magnitudes of bins 0..n/2 of a real signal, through a half-size complex FFT. */
static void rfft_mag(rfft* p, const float* x, float* mag) {
  int h = p->n / 2;
  for (int k = 0; k < h; k++) {
    p->re[k] = x[2 * k];
    p->im[k] = x[2 * k + 1];
  }
  cfft_run(p->half, p->re, p->im, 0);
  for (int k = 0; k <= h; k++) {
    int a = k % h, b = (h - k) % h;
    float zr = p->re[a], zi = p->im[a];
    float cr = p->re[b], ci = -p->im[b];
    float er = (zr + cr) * 0.5f, ei = (zi + ci) * 0.5f;
    float orr = (zi - ci) * 0.5f, oi = -(zr - cr) * 0.5f;
    float wr = p->wc[k], wi = -p->ws[k];
    float xr = er + wr * orr - wi * oi;
    float xi = ei + wr * oi + wi * orr;
    mag[k] = sqrtf(xr * xr + xi * xi);
  }
}

static float* hann(int n, float* scale) {
  float* w = (float*)malloc(sizeof(float) * (size_t)n);
  if (w == NULL) return NULL;
  double sum = 0;
  for (int i = 0; i < n; i++) {
    w[i] = (float)(0.5 - 0.5 * cos(2.0 * AI_PI * i / n));
    sum += w[i];
  }
  *scale = (float)(2.0 / sum);
  return w;
}

/* Low-delay window: a sin^2 rise and a fall over the last m samples, so the
   newest samples weigh most. m of half the window is Hann. */
static float* rise_fall(int n, int m, float* scale) {
  if (m >= n / 2) return hann(n, scale);
  float* w = (float*)malloc(sizeof(float) * (size_t)n);
  if (w == NULL) return NULL;
  int up = n - m;
  double sum = 0;
  for (int i = 0; i < n; i++) {
    double v = i < up ? sin(AI_PI * 0.5 * i / up) : cos(AI_PI * 0.5 * (i - up) / m);
    w[i] = (float)(v * v);
    sum += w[i];
  }
  *scale = (float)(2.0 / sum);
  return w;
}

static void sort_floats(float* v, int n) {
  for (int i = 1; i < n; i++) {
    float x = v[i];
    int j = i - 1;
    while (j >= 0 && v[j] > x) {
      v[j + 1] = v[j];
      j--;
    }
    v[j + 1] = x;
  }
}

static float median(float* v, int n) {
  if (n <= 0) return -1.0f;
  sort_floats(v, n);
  return (n & 1) ? v[n / 2] : 0.5f * (v[n / 2 - 1] + v[n / 2]);
}

/* ------------------------------------------------------------------------- */
/* Salience: multi-resolution spectrum and harmonic comb per pitch.          */
/* Measure changes with the benchmark in docs/mic_dataset.md.                */

#define SAL_RES 3
#define SAL_HIST 64
#define SAL_MAXH 48

typedef struct sal_harm {
  int16_t n;
  int16_t res;
  int lo, hi;
  float w;
} sal_harm;

/* The app's own output, analysed alongside the mic so its share of every
   mic frame can be taken out before the comb. */
#define SAL_BANDS 64
typedef struct sal_ref {
  float* buf;
  float* own[SAL_RES];
  float* env[SAL_RES];
  float* mag;
  float gain[SAL_RES][SAL_BANDS];
  float mic_held[SAL_RES][SAL_BANDS];
  float ref_held[SAL_RES][SAL_BANDS];
  int quiet[SAL_RES][SAL_BANDS];
  int16_t* band[SAL_RES];
  float decay;
  int used;
} sal_ref;

static void sal_ref_free(sal_ref* f) {
  if (f == NULL) return;
  free(f->buf);
  free(f->mag);
  for (int r = 0; r < SAL_RES; r++) {
    free(f->own[r]);
    free(f->env[r]);
    free(f->band[r]);
  }
  free(f);
}

typedef struct ai_sal {
  int sr, hop, low, np, nres, maxh;
  float cycles;
  float stretch, inharm, fmin, fmax;
  int len[SAL_RES];
  int bins[SAL_RES];
  rfft* plan[SAL_RES];
  float* win[SAL_RES];
  int fall[SAL_RES];
  float* kern[SAL_RES];
  int span[SAL_RES];
  float scale[SAL_RES];
  float* buf;
  int buflen;
  int pending;
  int64_t frames;
  float* mags[SAL_RES];
  float* comb;
  float* tmp;
  float* work[SAL_RES];
  float* tpl[SAL_RES];
  float* resid[SAL_RES];
  float* resid_comb;
  sal_harm* harms;
  int* hoff;
  sal_ref* ref;
} ai_sal;

static double pitch_hz(double pitch, double stretch) {
  return 440.0 * pow(2.0, (pitch - 69.0) / 12.0 * (1200.0 + stretch) / 1200.0);
}

/* Piano string inharmonicity B by pitch, fitted to the partials of a recorded
   upright: lowest around the bass break, rising into the treble. */
static double inharmonicity_model(double pitch) {
  static const double px[5] = {21, 44, 60, 84, 108};
  static const double py[5] = {-3.6, -4.25, -3.5, -2.75, -2.0};
  if (pitch <= px[0]) return pow(10.0, py[0]);
  for (int i = 1; i < 5; i++) {
    if (pitch <= px[i]) {
      double t = (pitch - px[i - 1]) / (px[i] - px[i - 1]);
      return pow(10.0, py[i - 1] + t * (py[i] - py[i - 1]));
    }
  }
  return pow(10.0, py[4]);
}

static double partial_hz(double f0, int n, double b) { return n * f0 * sqrt((1.0 + b * n * n) / (1.0 + b)); }

#define KERN_BINS 8
#define KERN_STEP 16

/* Magnitude response of a window by distance in bins, peak 1: what a partial
   leaks into its neighbours. */
static float* window_kernel(const float* w, int n) {
  int count = KERN_BINS * KERN_STEP + 1;
  float* out = (float*)malloc(sizeof(float) * (size_t)count);
  if (out == NULL) return NULL;
  int stride = n / 512;
  double sum = 0;
  for (int i = 0; i < n; i += stride) sum += w[i];
  for (int j = 0; j < count; j++) {
    double a = 2.0 * AI_PI * j / KERN_STEP / n, re = 0, im = 0;
    for (int i = 0; i < n; i += stride) {
      re += w[i] * cos(a * i);
      im += w[i] * sin(a * i);
    }
    out[j] = (float)(sqrt(re * re + im * im) / sum);
  }
  return out;
}

static float hann_kernel(double d);

static float sal_kernel(const ai_sal* s, int r, double d) {
  if (s->kern[r] == NULL) return hann_kernel(d);
  double x = fabs(d) * KERN_STEP;
  int j = (int)x;
  if (j >= KERN_BINS * KERN_STEP) return 0;
  return (float)(s->kern[r][j] + (x - j) * (s->kern[r][j + 1] - s->kern[r][j]));
}

static int sal_res_for(const ai_sal* s, double f) {
  double need = s->cycles * s->sr / f;
  for (int r = 0; r < s->nres; r++)
    if (s->len[r] >= need) return r;
  return s->nres - 1;
}

AI_API void ai_sal_destroy(void* h) {
  ai_sal* s = (ai_sal*)h;
  if (s == NULL) return;
  for (int r = 0; r < s->nres; r++) {
    rfft_free(s->plan[r]);
    free(s->win[r]);
    free(s->kern[r]);
    free(s->mags[r]);
    free(s->work[r]);
    free(s->tpl[r]);
    free(s->resid[r]);
  }
  free(s->resid_comb);
  free(s->buf);
  free(s->comb);
  free(s->tmp);
  free(s->harms);
  free(s->hoff);
  sal_ref_free(s->ref);
  free(s);
}

AI_API void* ai_sal_create(int32_t sample_rate, int32_t hop, int32_t low_pitch, int32_t high_pitch,
                           float stretch_cents, float inharmonicity, float fmin, float fmax, int32_t resolutions,
                           int32_t harmonics, float cycles, float tail, float tail_ms) {
  if (sample_rate <= 0 || hop <= 0 || high_pitch < low_pitch) return NULL;
  ai_sal* s = (ai_sal*)calloc(1, sizeof(ai_sal));
  if (s == NULL) return NULL;
  s->nres = resolutions < 1 ? 1 : (resolutions > SAL_RES ? SAL_RES : resolutions);
  s->maxh = harmonics < 1 ? 1 : (harmonics > SAL_MAXH ? SAL_MAXH : harmonics);
  // Periods of a partial its window must hold; about 34 resolve a semitone under a Hann window.
  s->cycles = cycles > 1 ? cycles : 66.7f;
  s->sr = sample_rate;
  s->hop = hop;
  s->low = low_pitch;
  s->np = high_pitch - low_pitch + 1;
  s->stretch = stretch_cents;
  s->inharm = inharmonicity;
  s->fmin = fmin;
  s->fmax = fmax < 0.45f * sample_rate ? fmax : 0.45f * sample_rate;
  int base = sample_rate > 50000 ? 4096 : 2048;
  for (int r = 0; r < s->nres; r++) {
    s->len[r] = base << r;
    s->bins[r] = s->len[r] / 2 + 1;
    s->plan[r] = rfft_new(s->len[r]);
    int fall = tail_ms > 0 ? (int)lround(tail_ms * 1e-3 * sample_rate) : (int)((double)tail * s->len[r]);
    s->fall[r] = fall < 2 ? 2 : (fall > s->len[r] / 2 ? s->len[r] / 2 : fall);
    s->win[r] = rise_fall(s->len[r], s->fall[r], &s->scale[r]);
    s->span[r] = 2;
    if (s->win[r] && s->fall[r] < s->len[r] / 2) {
      s->kern[r] = window_kernel(s->win[r], s->len[r]);
      if (s->kern[r] == NULL) {
        ai_sal_destroy(s);
        return NULL;
      }
      for (int j = 2 * KERN_STEP; j <= 6 * KERN_STEP; j++)
        if (s->kern[r][j] >= 0.05f) s->span[r] = (j + KERN_STEP - 1) / KERN_STEP;
    }
    s->mags[r] = (float*)calloc((size_t)SAL_HIST * (size_t)s->bins[r], sizeof(float));
    s->work[r] = (float*)calloc((size_t)s->bins[r], sizeof(float));
    s->tpl[r] = (float*)calloc((size_t)s->bins[r], sizeof(float));
    s->resid[r] = (float*)calloc((size_t)s->bins[r], sizeof(float));
    if (!s->plan[r] || !s->win[r] || !s->mags[r] || !s->work[r] || !s->tpl[r] || !s->resid[r]) {
      ai_sal_destroy(s);
      return NULL;
    }
  }
  s->buflen = s->len[s->nres - 1];
  if (hop > s->buflen) {
    ai_sal_destroy(s);
    return NULL;
  }
  s->buf = (float*)calloc((size_t)s->buflen, sizeof(float));
  s->tmp = (float*)calloc((size_t)s->buflen, sizeof(float));
  s->comb = (float*)calloc((size_t)SAL_HIST * (size_t)s->np, sizeof(float));
  s->harms = (sal_harm*)calloc((size_t)s->np * SAL_MAXH, sizeof(sal_harm));
  s->hoff = (int*)calloc((size_t)s->np + 1, sizeof(int));
  s->resid_comb = (float*)calloc((size_t)s->np, sizeof(float));
  if (!s->buf || !s->tmp || !s->comb || !s->harms || !s->hoff || !s->resid_comb) {
    ai_sal_destroy(s);
    return NULL;
  }
  int count = 0;
  for (int i = 0; i < s->np; i++) {
    s->hoff[i] = count;
    double p = s->low + i;
    double f0 = pitch_hz(p, s->stretch);
    double b = s->inharm * inharmonicity_model(p);
    for (int n = 1; n <= s->maxh; n++) {
      double fn = partial_hz(f0, n, b);
      if (fn > s->fmax) break;
      if (fn < s->fmin) continue;
      int r = sal_res_for(s, fn);
      double bw = (double)s->sr / s->len[r];
      double stretch_cents = 1200.0 * log2(sqrt((1.0 + b * n * n) / (1.0 + b)));
      double tol = 25.0 + 0.5 * stretch_cents;
      if (tol > 45.0) tol = 45.0;
      int c = (int)lround(fn / bw);
      int lo = (int)floor(fn * pow(2.0, -tol / 1200.0) / bw);
      int hi = (int)ceil(fn * pow(2.0, tol / 1200.0) / bw);
      if (lo > c) lo = c;
      if (hi < c) hi = c;
      if (lo < 0) lo = 0;
      if (hi > s->bins[r] - 1) hi = s->bins[r] - 1;
      // Partials closer than a main lobe to their semitone neighbours count less.
      double resolution = fn * 0.0595 / (2.0 * bw);
      if (resolution > 1.0) resolution = 1.0;
      sal_harm* hm = &s->harms[count++];
      hm->n = (int16_t)n;
      hm->res = (int16_t)r;
      hm->lo = lo;
      hm->hi = hi;
      hm->w = (float)((f0 + 27.0) / (n * f0 + 320.0) * resolution);
    }
  }
  s->hoff[s->np] = count;
  return s;
}

static float peak_in(const float* mag, int lo, int hi) {
  float m = 0;
  for (int k = lo; k <= hi; k++)
    if (mag[k] > m) m = mag[k];
  return m;
}

static void sal_comb(const ai_sal* s, float* const* spectra, float* out) {
  for (int i = 0; i < s->np; i++) {
    float sum = 0;
    for (int h = s->hoff[i]; h < s->hoff[i + 1]; h++) {
      const sal_harm* hm = &s->harms[h];
      sum += hm->w * peak_in(spectra[hm->res], hm->lo, hm->hi);
    }
    out[i] = sum;
  }
}

/* Speaker-to-mic gain per band and resolution, as a minimum follower of
   mic over reference: the player only ever adds to the mic, so the lowest
   ratios are the frames where the app's sound is all there is. */
static void sal_ref_frame(ai_sal* s, int r, int slot, float* mag) {
  sal_ref* f = s->ref;
  int bins = s->bins[r];
  float* own = f->own[r] + (size_t)slot * (size_t)bins;
  if (!f->used) {
    memset(own, 0, sizeof(float) * (size_t)bins);
    return;
  }
  int n = s->len[r];
  const float* src = f->buf + s->buflen - n;
  for (int i = 0; i < n; i++) s->tmp[i] = src[i] * s->win[r][i];
  rfft_mag(s->plan[r], s->tmp, f->mag);
  float* env = f->env[r];
  double m2[SAL_BANDS] = {0}, r2[SAL_BANDS] = {0};
  int cnt[SAL_BANDS] = {0};
  for (int k = 0; k < bins; k++) {
    float v = f->mag[k] * s->scale[r];
    float d = env[k] * f->decay;
    env[k] = v > d ? v : d;
    int b = f->band[r][k];
    if (b < 0) continue;
    m2[b] += (double)mag[k] * mag[k];
    r2[b] += (double)v * v;
    cnt[b]++;
  }
  double lsum = 0;
  int known = 0;
  float hold = f->decay * f->decay;
  for (int b = 0; b < SAL_BANDS; b++) {
    if (cnt[b] == 0) continue;
    // Both held the same way, so flight time and short transients cancel in the ratio.
    float* mh = &f->mic_held[r][b];
    float* rh = &f->ref_held[r][b];
    *mh = m2[b] > *mh * hold ? (float)m2[b] : *mh * hold;
    if (r2[b] > 2.0 * *rh * hold) f->quiet[r][b] = 0;
    else if (f->quiet[r][b] < 1000) f->quiet[r][b]++;
    *rh = r2[b] > *rh * hold ? (float)r2[b] : *rh * hold;
    // The frames right after an attack are left out for the sound to reach the mic.
    if (*rh < 1e-10f * cnt[b] || f->quiet[r][b] < 3) continue;
    float ratio = sqrtf(*mh / *rh);
    float* g = &f->gain[r][b];
    if (*g < 0) *g = ratio;
    else if (ratio < *g) *g *= ratio < 0.8f * *g ? 0.8f : ratio / *g;
    else *g *= ratio > 1.003f * *g ? 1.003f : ratio / *g;
  }
  for (int b = 0; b < SAL_BANDS; b++) {
    if (f->gain[r][b] > 0) {
      lsum += log(f->gain[r][b]);
      known++;
    }
  }
  float fallback = known > 0 ? (float)exp(lsum / known) : -1;
  for (int k = 0; k < bins; k++) {
    int b = f->band[r][k];
    float g = b < 0 ? -1 : f->gain[r][b];
    if (b >= 0 && g < 0) g = fallback;
    float o = g > 0 ? 1.3f * g * env[k] : 0;
    own[k] = o < mag[k] ? o : mag[k];
    mag[k] -= own[k];
  }
}

static void sal_frame(ai_sal* s) {
  int slot = (int)(s->frames % SAL_HIST);
  float* spectra[SAL_RES];
  for (int r = 0; r < s->nres; r++) {
    int n = s->len[r];
    const float* src = s->buf + s->buflen - n;
    for (int i = 0; i < n; i++) s->tmp[i] = src[i] * s->win[r][i];
    float* mag = s->mags[r] + (size_t)slot * (size_t)s->bins[r];
    rfft_mag(s->plan[r], s->tmp, mag);
    for (int k = 0; k < s->bins[r]; k++) mag[k] *= s->scale[r];
    if (s->ref) sal_ref_frame(s, r, slot, mag);
    spectra[r] = mag;
  }
  sal_comb(s, spectra, s->comb + (size_t)slot * (size_t)s->np);
  s->frames++;
}

static sal_ref* sal_ref_new(ai_sal* s) {
  sal_ref* f = (sal_ref*)calloc(1, sizeof(sal_ref));
  if (f == NULL) return NULL;
  f->buf = (float*)calloc((size_t)s->buflen, sizeof(float));
  f->mag = (float*)calloc((size_t)s->bins[s->nres - 1], sizeof(float));
  int ok = f->buf && f->mag;
  for (int r = 0; r < s->nres && ok; r++) {
    f->own[r] = (float*)calloc((size_t)SAL_HIST * (size_t)s->bins[r], sizeof(float));
    f->env[r] = (float*)calloc((size_t)s->bins[r], sizeof(float));
    f->band[r] = (int16_t*)malloc(sizeof(int16_t) * (size_t)s->bins[r]);
    ok = f->own[r] && f->env[r] && f->band[r];
    if (!ok) break;
    double bw = (double)s->sr / s->len[r];
    for (int k = 0; k < s->bins[r]; k++) {
      double hz = k * bw;
      int b = hz < 30.0 ? -1 : (int)floor(6.0 * log2(hz / 30.0));
      f->band[r][k] = (int16_t)(b >= SAL_BANDS ? SAL_BANDS - 1 : b);
    }
    for (int b = 0; b < SAL_BANDS; b++) f->gain[r][b] = -1;
  }
  if (!ok) {
    sal_ref_free(f);
    return NULL;
  }
  // Room tail the reference is held up by: 100 dB per second.
  f->decay = (float)pow(10.0, -100.0 * s->hop / s->sr / 20.0);
  return f;
}

static int32_t sal_push(ai_sal* s, const float* x, const float* ref, int32_t n) {
  if (ref && s->ref == NULL) s->ref = sal_ref_new(s);
  int made = 0;
  while (n > 0) {
    int c = s->hop - s->pending;
    if (c > n) c = n;
    memmove(s->buf, s->buf + c, sizeof(float) * (size_t)(s->buflen - c));
    memcpy(s->buf + s->buflen - c, x, sizeof(float) * (size_t)c);
    if (s->ref) {
      sal_ref* f = s->ref;
      memmove(f->buf, f->buf + c, sizeof(float) * (size_t)(s->buflen - c));
      if (ref) {
        memcpy(f->buf + s->buflen - c, ref, sizeof(float) * (size_t)c);
        ref += c;
        f->used = 1;
      } else {
        memset(f->buf + s->buflen - c, 0, sizeof(float) * (size_t)c);
      }
    }
    x += c;
    n -= c;
    s->pending += c;
    if (s->pending == s->hop) {
      sal_frame(s);
      s->pending = 0;
      made++;
    }
  }
  return made;
}

AI_API int32_t ai_sal_push_ref(void* h, const float* x, const float* ref, int32_t n) {
  ai_sal* s = (ai_sal*)h;
  if (s == NULL || x == NULL) return 0;
  return sal_push(s, x, ref, n);
}

AI_API int32_t ai_sal_own_rise(void* h, int64_t after, int64_t before, float* out) {
  ai_sal* s = (ai_sal*)h;
  if (s == NULL || s->ref == NULL || !s->ref->used) return 0;
  if (!(after >= 0 && after < s->frames && after >= s->frames - SAL_HIST)) return 0;
  if (!(before >= 0 && before < s->frames && before >= s->frames - SAL_HIST)) return 0;
  float* spectra[SAL_RES];
  for (int r = 0; r < s->nres; r++) {
    const float* a = s->ref->own[r] + (size_t)(after % SAL_HIST) * (size_t)s->bins[r];
    const float* b = s->ref->own[r] + (size_t)(before % SAL_HIST) * (size_t)s->bins[r];
    for (int k = 0; k < s->bins[r]; k++) {
      float d = a[k] - b[k];
      s->tpl[r][k] = d > 0 ? d : 0;
    }
    spectra[r] = s->tpl[r];
  }
  sal_comb(s, spectra, out);
  return 1;
}

AI_API int32_t ai_sal_push(void* h, const float* x, int32_t n) {
  ai_sal* s = (ai_sal*)h;
  if (s == NULL || x == NULL) return 0;
  return sal_push(s, x, NULL, n);
}

AI_API int64_t ai_sal_frames(void* h) { return h ? ((ai_sal*)h)->frames : 0; }

AI_API int32_t ai_sal_window(void* h) { return h ? ((ai_sal*)h)->buflen : 0; }

AI_API int32_t ai_sal_res_window(void* h, int32_t r) {
  ai_sal* s = (ai_sal*)h;
  if (s == NULL || r < 0 || r >= s->nres) return 0;
  return s->len[r];
}

AI_API int32_t ai_sal_res_delay(void* h, int32_t r) {
  ai_sal* s = (ai_sal*)h;
  if (s == NULL || r < 0 || r >= s->nres) return 0;
  return s->fall[r];
}

static int sal_has(const ai_sal* s, int64_t frame) {
  return frame >= 0 && frame < s->frames && frame >= s->frames - SAL_HIST;
}

AI_API int32_t ai_sal_scores(void* h, int64_t frame, float* out) {
  ai_sal* s = (ai_sal*)h;
  if (s == NULL || !sal_has(s, frame)) return 0;
  memcpy(out, s->comb + (size_t)(frame % SAL_HIST) * (size_t)s->np, sizeof(float) * (size_t)s->np);
  return 1;
}

AI_API int32_t ai_sal_rise(void* h, int64_t after, int64_t before, float* rise, float* even, float* odd,
                           float* third, float* other, float* support) {
  ai_sal* s = (ai_sal*)h;
  if (s == NULL || !sal_has(s, after) || !sal_has(s, before)) return 0;
  float* spectra[SAL_RES];
  for (int r = 0; r < s->nres; r++) {
    const float* a = s->mags[r] + (size_t)(after % SAL_HIST) * (size_t)s->bins[r];
    const float* b = s->mags[r] + (size_t)(before % SAL_HIST) * (size_t)s->bins[r];
    for (int k = 0; k < s->bins[r]; k++) {
      float d = a[k] - b[k];
      s->work[r][k] = d > 0 ? d : 0;
    }
    spectra[r] = s->work[r];
  }
  float ev[SAL_MAXH], od[SAL_MAXH], th[SAL_MAXH], ot[SAL_MAXH], all[SAL_MAXH];
  for (int i = 0; i < s->np; i++) {
    int ne = 0, no = 0, nt = 0, nx = 0, na = 0;
    float sum = 0, wsum = 0;
    for (int hh = s->hoff[i]; hh < s->hoff[i + 1]; hh++) {
      const sal_harm* hm = &s->harms[hh];
      float a = peak_in(spectra[hm->res], hm->lo, hm->hi);
      sum += hm->w * a;
      wsum += hm->w;
      all[na++] = a;
      if (hm->n % 2 == 0) ev[ne++] = a;
      else od[no++] = a;
      if (hm->n % 3 == 0) th[nt++] = a;
      else ot[nx++] = a;
    }
    rise[i] = sum;
    if (even) even[i] = median(ev, ne);
    if (odd) odd[i] = median(od, no);
    if (third) third[i] = median(th, nt);
    if (other) other[i] = median(ot, nx);
    if (support) {
      float mean = wsum > 0 ? sum / wsum : 0;
      support[i] = mean > 0 ? median(all, na) / mean : 0;
    }
  }
  return 1;
}

/* Whether a partial of an excluded pitch leaks into the bins the comb reads
   for [hm]: anywhere in its search range widened by the Hann main lobe. */
static int partial_explained(const ai_sal* s, const sal_harm* hm, const int32_t* exclude, int n_exclude) {
  double bw = (double)s->sr / s->len[hm->res];
  double lo = (hm->lo - 2) * bw, hi = (hm->hi + 2) * bw;
  for (int e = 0; e < n_exclude; e++) {
    double f0 = pitch_hz(exclude[e], s->stretch);
    double b = s->inharm * inharmonicity_model(exclude[e]);
    for (int n = 1; n <= 4 * SAL_MAXH; n++) {
      double fn = partial_hz(f0, n, b);
      if (fn > hi) break;
      if (fn >= lo) return 1;
    }
  }
  return 0;
}

/* Peak in [lo, hi] above the median of the bins on either side: a partial
   standing out of the attack's broadband noise, not the noise itself. */
static float peak_above_floor(const float* mag, int bins, int lo, int hi) {
  float side[64];
  int w = 2 * (hi - lo + 1);
  if (w < 4) w = 4;
  if (w > 32) w = 32;
  int n = 0;
  for (int k = lo - 2 - w; k < lo - 2; k++)
    if (k >= 0) side[n++] = mag[k];
  for (int k = hi + 3; k <= hi + 2 + w; k++)
    if (k < bins) side[n++] = mag[k];
  float floor = n > 0 ? median(side, n) : 0;
  float p = peak_in(mag, lo, hi) - floor;
  return p > 0 ? p : 0;
}

AI_API int32_t ai_sal_rival(void* h, int32_t rival, int32_t divisor, const int32_t* exclude, int32_t n_exclude,
                            float* shared, float* between) {
  ai_sal* s = (ai_sal*)h;
  *shared = -1.0f;
  *between = -1.0f;
  if (s == NULL || divisor < 2) return 0;
  int i = rival - s->low;
  if (i < 0 || i >= s->np) return 0;
  float sh[SAL_MAXH], bt[SAL_MAXH];
  int ns = 0, nb = 0;
  for (int hh = s->hoff[i]; hh < s->hoff[i + 1]; hh++) {
    const sal_harm* hm = &s->harms[hh];
    float a = peak_above_floor(s->work[hm->res], s->bins[hm->res], hm->lo, hm->hi);
    if (hm->n % divisor == 0) {
      sh[ns++] = a;
    } else if (!partial_explained(s, hm, exclude, n_exclude)) {
      bt[nb++] = a;
    }
  }
  *shared = median(sh, ns);
  *between = median(bt, nb);
  return 1;
}

static int peak_bin(const float* mag, int lo, int hi) {
  int best = lo;
  for (int k = lo + 1; k <= hi; k++)
    if (mag[k] > mag[best]) best = k;
  return best;
}

/* Iterative estimation and cancellation (after Klapuri 2006) on the spectra of
   the last ai_sal_rise call: take the strongest comb, remove its partials with
   spectrally smoothed amplitudes, repeat. Returns the number of pitches found,
   strongest first, and the tonality of the rise (1 for pure partials, near 0
   for noise). */
AI_API int32_t ai_sal_estimate(void* h, int32_t low, int32_t high, int32_t max_voices, int32_t* pitches,
                               float* saliences, float* tonality) {
  ai_sal* s = (ai_sal*)h;
  if (s == NULL) return 0;
  for (int r = 0; r < s->nres; r++) memcpy(s->resid[r], s->work[r], sizeof(float) * (size_t)s->bins[r]);

  if (tonality) {
    int r = s->nres - 1;
    double bw = (double)s->sr / s->len[r];
    int k0 = (int)(60.0 / bw), k1 = (int)(5000.0 / bw);
    if (k1 > s->bins[r] - 1) k1 = s->bins[r] - 1;
    double lsum = 0, sum = 0;
    int n = 0;
    float top = 0;
    for (int k = k0; k <= k1; k++)
      if (s->work[r][k] > top) top = s->work[r][k];
    for (int k = k0; k <= k1; k++) {
      double v = s->work[r][k];
      if (v <= top * 1e-3) continue;
      lsum += log(v);
      sum += v;
      n++;
    }
    *tonality = (n > 0 && sum > 0) ? (float)(1.0 - exp(lsum / n) / (sum / n)) : 0.0f;
  }

  int lo = low - s->low, hi = high - s->low;
  if (lo < 0) lo = 0;
  if (hi > s->np - 1) hi = s->np - 1;
  int found = 0;
  float first = 0;
  double score_prev = 0;
  for (int it = 0; it < max_voices; it++) {
    sal_comb(s, s->resid, s->resid_comb);
    int best = -1;
    for (int i = lo; i <= hi; i++) {
      int taken = 0;
      for (int j = 0; j < found; j++)
        if (pitches[j] == s->low + i) taken = 1;
      if (!taken && (best < 0 || s->resid_comb[i] > s->resid_comb[best])) best = i;
    }
    if (best < 0) break;
    float sal = s->resid_comb[best];
    if (it == 0) first = sal;
    if (sal <= 0 || sal < 0.1f * first) break;
    double score = 0;
    for (int j = 0; j < found; j++) score += saliences[j];
    score = (score + sal) / pow((double)(found + 1), 0.7);
    if (found > 0 && score < score_prev) break;
    score_prev = score;
    pitches[found] = s->low + best;
    saliences[found] = sal;
    found++;

    float amp[SAL_MAXH + 2];
    double freq[SAL_MAXH + 2];
    int count = 0;
    for (int hh = s->hoff[best]; hh < s->hoff[best + 1]; hh++) {
      const sal_harm* hm = &s->harms[hh];
      int k = peak_bin(s->resid[hm->res], hm->lo, hm->hi);
      amp[count] = s->resid[hm->res][k];
      freq[count] = (double)k * s->sr / s->len[hm->res];
      count++;
    }
    for (int c = 0; c < count; c++) {
      double avg = amp[c];
      int m = 1;
      if (c > 0) {
        avg += amp[c - 1];
        m++;
      }
      if (c + 1 < count) {
        avg += amp[c + 1];
        m++;
      }
      float smooth = (float)(avg / m);
      float a = amp[c] < smooth ? amp[c] : smooth;
      for (int r = 0; r < s->nres; r++) {
        double centre = freq[c] * s->len[r] / s->sr;
        int k0 = (int)floor(centre) - s->span[r], k1 = (int)ceil(centre) + s->span[r];
        for (int k = k0; k <= k1; k++) {
          if (k < 0 || k >= s->bins[r]) continue;
          float v = s->resid[r][k] - a * sal_kernel(s, r, k - centre);
          s->resid[r][k] = v > 0 ? v : 0;
        }
      }
    }
  }
  return found;
}

static float hann_kernel(double d) {
  double ad = fabs(d);
  if (ad < 1e-9) return 1.0f;
  if (fabs(1.0 - ad * ad) < 1e-6) return 0.5f;
  double sinc = sin(AI_PI * d) / (AI_PI * d);
  return (float)fabs(sinc / (1.0 - d * d));
}

AI_API void ai_sal_template(void* h, int32_t pitch, float* out) {
  ai_sal* s = (ai_sal*)h;
  if (s == NULL || out == NULL) return;
  float* spectra[SAL_RES];
  for (int r = 0; r < s->nres; r++) {
    memset(s->tpl[r], 0, sizeof(float) * (size_t)s->bins[r]);
    spectra[r] = s->tpl[r];
  }
  double f0 = pitch_hz(pitch, s->stretch);
  double b = s->inharm * inharmonicity_model(pitch);
  for (int n = 1; n <= 4 * SAL_MAXH; n++) {
    double fn = partial_hz(f0, n, b);
    if (fn >= 0.45 * s->sr) break;
    float amp = 1.0f / (float)n;
    for (int r = 0; r < s->nres; r++) {
      double c = fn * s->len[r] / s->sr;
      int k0 = (int)floor(c) - s->span[r], k1 = (int)ceil(c) + s->span[r];
      for (int k = k0; k <= k1; k++) {
        if (k < 0 || k >= s->bins[r]) continue;
        float v = amp * sal_kernel(s, r, k - c);
        if (v > s->tpl[r][k]) s->tpl[r][k] = v;
      }
    }
  }
  sal_comb(s, spectra, out);
}

/* ------------------------------------------------------------------------- */
/* Onsets: broadband energy rise over log-spaced bands.                      */
/* Measure changes with the benchmark in docs/mic_dataset.md.                */

#define ONS_BANDS 24
#define ONS_HIST 8
#define ONS_RAW 8192
#define ONS_SUB 32
#define ONS_QUEUE 64
#define ONS_REF_HIST 32

typedef struct ai_onset {
  int sr, hop, n;
  rfft* plan;
  float* win;
  float scale;
  float* frame;
  float* mag;
  int blo[ONS_BANDS], bhi[ONS_BANDS], nb;
  float bands[ONS_HIST][ONS_BANDS];
  int64_t nframes;
  float* raw;
  int64_t total;
  int since_hop;
  float flux[3];
  float level[3];
  int64_t start[3];
  float threshold, gate;
  int64_t refractory;
  int64_t last_onset;
  int64_t q_at[ONS_QUEUE];
  float q_strength[ONS_QUEUE], q_level[ONS_QUEUE];
  int qn;
  /* The app's own output, as in the salience: its learned share of each band
     is taken out, down to the band's noise floor. */
  float* ref;
  int ref_used;
  float ref_env[ONS_BANDS], mic_env[ONS_BANDS], ref_gain[ONS_BANDS];
  int ref_quiet[ONS_BANDS];
  float ref_hist[ONS_REF_HIST][ONS_BANDS];
  float ref_decay;
} ai_onset;

AI_API void ai_onset_destroy(void* h) {
  ai_onset* o = (ai_onset*)h;
  if (o == NULL) return;
  rfft_free(o->plan);
  free(o->win);
  free(o->frame);
  free(o->mag);
  free(o->raw);
  free(o->ref);
  free(o);
}

AI_API void* ai_onset_create(int32_t sample_rate, float threshold_db, float gate_db, float refractory_ms) {
  ai_onset* o = (ai_onset*)calloc(1, sizeof(ai_onset));
  if (o == NULL) return NULL;
  o->sr = sample_rate;
  o->hop = 128;
  o->n = 256;
  o->plan = rfft_new(o->n);
  o->win = hann(o->n, &o->scale);
  o->frame = (float*)calloc((size_t)o->n, sizeof(float));
  o->mag = (float*)calloc((size_t)o->n / 2 + 1, sizeof(float));
  o->raw = (float*)calloc(ONS_RAW, sizeof(float));
  if (!o->plan || !o->win || !o->frame || !o->mag || !o->raw) {
    ai_onset_destroy(o);
    return NULL;
  }
  o->threshold = threshold_db;
  o->gate = gate_db;
  o->refractory = (int64_t)(refractory_ms * 0.001 * sample_rate);
  o->last_onset = INT64_MIN / 2;
  double bw = (double)sample_rate / o->n;
  double f1 = 80.0, f2 = sample_rate * 0.45 < 12000.0 ? sample_rate * 0.45 : 12000.0;
  int prev = 1;
  o->nb = 0;
  for (int b = 1; b <= ONS_BANDS; b++) {
    double f = exp(log(f1) + (log(f2) - log(f1)) * b / ONS_BANDS);
    int edge = (int)lround(f / bw);
    if (edge <= prev) edge = prev + 1;
    if (edge > o->n / 2) edge = o->n / 2;
    if (edge <= prev) break;
    o->blo[o->nb] = prev;
    o->bhi[o->nb] = edge;
    o->nb++;
    prev = edge;
  }
  for (int i = 0; i < 3; i++) o->start[i] = -1;
  for (int b = 0; b < ONS_BANDS; b++) o->ref_gain[b] = -1;
  o->ref_decay = (float)pow(10.0, -100.0 * o->hop / sample_rate / 10.0);
  return o;
}

static float onset_raw(const ai_onset* o, int64_t idx) {
  if (idx < 0 || idx >= o->total || idx < o->total - ONS_RAW) return 0.0f;
  return o->raw[idx % ONS_RAW];
}

/* Envelope of 32-sample blocks over [from, from + subs * 32), on the raw signal
   or its first difference. */
static void onset_envelope(const ai_onset* o, int64_t from, int subs, int diff, float* env) {
  for (int j = 0; j < subs; j++) {
    double e = 0;
    for (int k = 0; k < ONS_SUB; k++) {
      int64_t at = from + (int64_t)j * ONS_SUB + k;
      float v = diff ? onset_raw(o, at) - onset_raw(o, at - 1) : onset_raw(o, at);
      e += v * v;
    }
    env[j] = (float)sqrt(e / ONS_SUB);
  }
}

/* Sample-accurate onset near a flux peak: where an envelope first climbs a
   quarter of the way from the level before to the peak after, taking the
   earlier of the raw signal and its first difference (sharper on attacks,
   blind to a low note's slow waveform). */
static int64_t onset_refine(const ai_onset* o, int64_t frame_start, float* level_db) {
  int64_t from = frame_start - 8 * o->hop;
  int64_t to = frame_start + o->n + o->hop;
  if (from < o->total - ONS_RAW + 1) from = o->total - ONS_RAW + 1;
  if (from < 1) from = 1;
  if (to > o->total) to = o->total;
  int subs = (int)((to - from) / ONS_SUB);
  if (subs > 64) subs = 64;
  int pre_subs = (int)((frame_start - 5 * o->hop - from) / ONS_SUB);
  if (subs < 4 || pre_subs < 1 || pre_subs > subs - 2) {
    *level_db = -120.0f;
    return frame_start;
  }
  float env[2][64];
  float pre[2] = {0, 0}, post[2] = {0, 0}, raw_peak = 0;
  for (int d = 0; d < 2; d++) {
    onset_envelope(o, from, subs, d, env[d]);
    for (int j = 0; j < pre_subs; j++)
      if (env[d][j] > pre[d]) pre[d] = env[d][j];
    for (int j = pre_subs; j < subs; j++)
      if (env[d][j] > post[d]) post[d] = env[d][j];
  }
  raw_peak = post[0];
  *level_db = 20.0f * log10f(raw_peak + 1e-9f);
  int64_t best = -1;
  for (int d = 0; d < 2; d++) {
    if (post[d] < pre[d] * 1.5f) continue;
    float thr = pre[d] + 0.25f * (post[d] - pre[d]);
    for (int j = pre_subs; j < subs; j++) {
      if (env[d][j] < thr) continue;
      int64_t base = from + (int64_t)j * ONS_SUB, at = base;
      for (int k = 0; k < ONS_SUB; k++) {
        float v = d ? onset_raw(o, base + k) - onset_raw(o, base + k - 1) : onset_raw(o, base + k);
        if (fabsf(v) >= thr) {
          at = base + k;
          break;
        }
      }
      if (best < 0 || at < best) best = at;
      break;
    }
  }
  return best >= 0 ? best : frame_start + o->n / 2;
}

static int onset_frame(ai_onset* o, int64_t* at, float* strength, float* level_db) {
  int64_t frame_start = o->total - o->n;
  for (int i = 0; i < o->n; i++) o->frame[i] = onset_raw(o, frame_start + i) * o->win[i];
  rfft_mag(o->plan, o->frame, o->mag);
  int slot = (int)(o->nframes % ONS_HIST);
  double total = 0;
  double energy[ONS_BANDS];
  for (int b = 0; b < o->nb; b++) {
    double e = 0;
    for (int k = o->blo[b]; k < o->bhi[b]; k++) {
      double m = o->mag[k] * o->scale;
      e += m * m;
    }
    total += e;
    energy[b] = e;
  }
  // Energy the app's own sound added to each band since before the flux baseline.
  float own_add[ONS_BANDS] = {0};
  if (o->ref_used) {
    for (int i = 0; i < o->n; i++) {
      int64_t at = frame_start + i;
      o->frame[i] = (at >= 0 && at >= o->total - ONS_RAW) ? o->ref[at % ONS_RAW] * o->win[i] : 0.0f;
    }
    rfft_mag(o->plan, o->frame, o->mag);
    for (int b = 0; b < o->nb; b++) {
      double re = 0;
      for (int k = o->blo[b]; k < o->bhi[b]; k++) {
        double m = o->mag[k] * o->scale;
        re += m * m;
      }
      float d = o->ref_env[b] * o->ref_decay;
      o->ref_env[b] = re > d ? (float)re : d;
      float md = o->mic_env[b] * o->ref_decay;
      o->mic_env[b] = energy[b] > md ? (float)energy[b] : md;
      if (re > 2.0 * d) o->ref_quiet[b] = 0;
      else if (o->ref_quiet[b] < 1000) o->ref_quiet[b]++;
      // Both held the same way, so short transients cancel in the ratio; the
      // 32 ms after an attack are left out for the sound to reach the mic.
      if (o->ref_env[b] > 1e-12f && o->ref_quiet[b] >= 12) {
        float ratio = o->mic_env[b] / o->ref_env[b];
        float* g = &o->ref_gain[b];
        if (*g < 0) *g = ratio;
        else if (ratio < *g) *g *= ratio < 0.9f * *g ? 0.9f : ratio / *g;
        else *g *= ratio > 1.002f * *g ? 1.002f : ratio / *g;
      }
      o->ref_hist[o->nframes % ONS_REF_HIST][b] = (float)re;
    }
    double lsum = 0;
    int known = 0;
    for (int b = 0; b < o->nb; b++) {
      if (o->ref_gain[b] > 0) {
        lsum += log(o->ref_gain[b]);
        known++;
      }
    }
    float fallback = known > 0 ? (float)exp(lsum / known) : 1.0f;
    if (o->nframes >= ONS_REF_HIST) {
      for (int b = 0; b < o->nb; b++) {
        float g = o->ref_gain[b] > 0 ? o->ref_gain[b] : fallback;
        // App energy reaching the mic now (flight time and early reflections: up to 12 hops late)
        // against before the flux baseline frames.
        float now = 0, then = 0;
        for (int k = 0; k <= 12; k++) {
          float v = o->ref_hist[(o->nframes - k) % ONS_REF_HIST][b];
          if (v > now) now = v;
        }
        for (int k = 16; k <= 20; k++) {
          float v = o->ref_hist[(o->nframes - k) % ONS_REF_HIST][b];
          if (v > then) then = v;
        }
        own_add[b] = now > then ? g * (now - then) : 0;
      }
    }
  }
  for (int b = 0; b < o->nb; b++) o->bands[slot][b] = (float)(10.0 * log10(energy[b] + 1e-9));
  float flux = 0;
  if (o->nframes >= 4) {
    float rises[ONS_BANDS];
    for (int b = 0; b < o->nb; b++) {
      // Max, not mean: partials beating in a decay must not read as a rise.
      float ref = o->bands[(o->nframes - 4) % ONS_HIST][b];
      for (int k = 3; k >= 2; k--) {
        float v = o->bands[(o->nframes - k) % ONS_HIST][b];
        if (v > ref) ref = v;
      }
      float d = o->bands[slot][b] - ref;
      if (own_add[b] > 0) {
        double base = pow(10.0, ref / 10.0);
        d -= (float)(10.0 * log10((base + 1.5 * own_add[b]) / base));
      }
      rises[b] = d > 0 ? d : 0;
    }
    // Strongest third: a note over a ringing sound lifts only the bands of its own partials.
    sort_floats(rises, o->nb);
    int top = o->nb / 3 > 0 ? o->nb / 3 : 1;
    for (int b = o->nb - top; b < o->nb; b++) flux += rises[b];
    flux /= (float)top;
  }
  o->nframes++;
  o->flux[0] = o->flux[1];
  o->flux[1] = o->flux[2];
  o->flux[2] = flux;
  o->level[0] = o->level[1];
  o->level[1] = o->level[2];
  o->level[2] = (float)(10.0 * log10(total + 1e-12));
  o->start[0] = o->start[1];
  o->start[1] = o->start[2];
  o->start[2] = frame_start;
  if (o->start[0] < 0) return 0;
  float f = o->flux[1];
  float lvl = o->level[1] > o->level[2] ? o->level[1] : o->level[2];
  if (f > o->threshold && f >= o->flux[0] && f > o->flux[2] && lvl > o->gate &&
      o->start[1] - o->last_onset > o->refractory) {
    int64_t t = onset_refine(o, o->start[1], level_db);
    if (t - o->last_onset <= o->refractory) return 0;
    o->last_onset = t;
    *at = t;
    *strength = f;
    return 1;
  }
  return 0;
}

static int32_t onset_push(ai_onset* o, const float* x, const float* ref, int32_t n, int64_t* at, float* strength,
                          float* level_db, int32_t max_out) {
  if (ref && o->ref == NULL) o->ref = (float*)calloc(ONS_RAW, sizeof(float));
  if (ref && o->ref) o->ref_used = 1;
  int found = 0;
  while (found < max_out && found < o->qn) {
    at[found] = o->q_at[found];
    strength[found] = o->q_strength[found];
    level_db[found] = o->q_level[found];
    found++;
  }
  o->qn -= found;
  memmove(o->q_at, o->q_at + found, sizeof(int64_t) * (size_t)o->qn);
  memmove(o->q_strength, o->q_strength + found, sizeof(float) * (size_t)o->qn);
  memmove(o->q_level, o->q_level + found, sizeof(float) * (size_t)o->qn);
  for (int i = 0; i < n; i++) {
    o->raw[o->total % ONS_RAW] = x[i];
    if (o->ref) o->ref[o->total % ONS_RAW] = ref ? ref[i] : 0.0f;
    o->total++;
    o->since_hop++;
    if (o->since_hop >= o->hop && o->total >= o->n) {
      o->since_hop = 0;
      int64_t t, prev = o->last_onset;
      float s, l;
      if (!onset_frame(o, &t, &s, &l)) continue;
      if (found < max_out) {
        at[found] = t;
        strength[found] = s;
        level_db[found] = l;
        found++;
      } else if (o->qn < ONS_QUEUE) {
        o->q_at[o->qn] = t;
        o->q_strength[o->qn] = s;
        o->q_level[o->qn] = l;
        o->qn++;
      } else {
        // Dropped, so it must not hold off the next real onset.
        o->last_onset = prev;
      }
    }
  }
  return found;
}

AI_API int32_t ai_onset_push(void* h, const float* x, int32_t n, int64_t* at, float* strength, float* level_db,
                             int32_t max_out) {
  ai_onset* o = (ai_onset*)h;
  if (o == NULL || x == NULL) return 0;
  return onset_push(o, x, NULL, n, at, strength, level_db, max_out);
}

AI_API int32_t ai_onset_push_ref(void* h, const float* x, const float* ref, int32_t n, int64_t* at, float* strength,
                                 float* level_db, int32_t max_out) {
  ai_onset* o = (ai_onset*)h;
  if (o == NULL || x == NULL) return 0;
  return onset_push(o, x, ref, n, at, strength, level_db, max_out);
}

/* ------------------------------------------------------------------------- */
/* Monophonic pitch: YIN or McLeod (MPM), both through FFT correlation.      */

typedef struct ai_pitch {
  int sr, max_frame, m;
  float min_hz, max_hz, threshold;
  int algorithm;
  cfft* plan;
  float *ar, *ai, *xr, *xi, *d, *prefix;
} ai_pitch;

AI_API void ai_pitch_destroy(void* h) {
  ai_pitch* p = (ai_pitch*)h;
  if (p == NULL) return;
  cfft_free(p->plan);
  free(p->ar);
  free(p->ai);
  free(p->xr);
  free(p->xi);
  free(p->d);
  free(p->prefix);
  free(p);
}

AI_API void* ai_pitch_create(int32_t sample_rate, int32_t max_frame, float min_hz, float max_hz, int32_t algorithm,
                             float threshold) {
  if (sample_rate <= 0 || max_frame <= 8 || min_hz <= 0 || max_hz <= min_hz) return NULL;
  ai_pitch* p = (ai_pitch*)calloc(1, sizeof(ai_pitch));
  if (p == NULL) return NULL;
  p->sr = sample_rate;
  p->max_frame = max_frame;
  p->min_hz = min_hz;
  p->max_hz = max_hz;
  p->algorithm = algorithm;
  p->threshold = threshold;
  int m = 1;
  while (m < 2 * max_frame) m <<= 1;
  p->m = m;
  p->plan = cfft_new(m);
  p->ar = (float*)calloc((size_t)m, sizeof(float));
  p->ai = (float*)calloc((size_t)m, sizeof(float));
  p->xr = (float*)calloc((size_t)m, sizeof(float));
  p->xi = (float*)calloc((size_t)m, sizeof(float));
  p->d = (float*)calloc((size_t)max_frame + 1, sizeof(float));
  p->prefix = (float*)calloc((size_t)max_frame + 1, sizeof(float));
  if (!p->plan || !p->ar || !p->ai || !p->xr || !p->xi || !p->d || !p->prefix) {
    ai_pitch_destroy(p);
    return NULL;
  }
  return p;
}

/* corr[t] = sum_{j<w} x[j] x[j+t], for t < m - n. */
static void correlate(ai_pitch* p, const float* x, int n, int w) {
  int m = p->m;
  memset(p->ar, 0, sizeof(float) * (size_t)m);
  memset(p->ai, 0, sizeof(float) * (size_t)m);
  memset(p->xr, 0, sizeof(float) * (size_t)m);
  memset(p->xi, 0, sizeof(float) * (size_t)m);
  for (int j = 0; j < w; j++) p->ar[j] = x[j];
  for (int j = 0; j < n; j++) p->xr[j] = x[j];
  cfft_run(p->plan, p->ar, p->ai, 0);
  cfft_run(p->plan, p->xr, p->xi, 0);
  for (int k = 0; k < m; k++) {
    float re = p->ar[k] * p->xr[k] + p->ai[k] * p->xi[k];
    float im = p->ar[k] * p->xi[k] - p->ai[k] * p->xr[k];
    p->xr[k] = re;
    p->xi[k] = im;
  }
  cfft_run(p->plan, p->xr, p->xi, 1);
  for (int k = 0; k < m; k++) p->xr[k] /= (float)m;
}

static float parabolic(const float* v, int i, int lo, int hi, float* value) {
  if (i <= lo || i >= hi) {
    *value = v[i];
    return (float)i;
  }
  float a = v[i - 1], b = v[i], c = v[i + 1];
  float den = a - 2 * b + c;
  if (fabsf(den) < 1e-12f) {
    *value = b;
    return (float)i;
  }
  float off = 0.5f * (a - c) / den;
  *value = b - 0.25f * (a - c) * off;
  return (float)i + off;
}

static int pitch_yin(ai_pitch* p, const float* x, int n, float* hz, float* conf) {
  int tmax = (int)(p->sr / p->min_hz);
  int tmin = (int)(p->sr / p->max_hz);
  if (tmin < 2) tmin = 2;
  if (tmax > n / 2) tmax = n / 2;
  if (tmax <= tmin + 2) return 0;
  int w = n - tmax;
  correlate(p, x, n, w);
  p->prefix[0] = 0;
  double acc = 0;
  for (int j = 0; j < n && j < p->max_frame; j++) {
    acc += (double)x[j] * x[j];
    p->prefix[j + 1] = (float)acc;
  }
  float e1 = p->prefix[w];
  float* d = p->d;
  d[0] = 1.0f;
  double running = 0;
  for (int t = 1; t <= tmax; t++) {
    float e2 = p->prefix[t + w] - p->prefix[t];
    float diff = e1 + e2 - 2.0f * p->xr[t];
    if (diff < 0) diff = 0;
    running += diff;
    d[t] = running > 0 ? (float)(diff * t / running) : 1.0f;
  }
  int best = -1;
  for (int t = tmin; t <= tmax; t++) {
    if (d[t] < p->threshold) {
      while (t + 1 <= tmax && d[t + 1] < d[t]) t++;
      best = t;
      break;
    }
  }
  int found = best >= 0;
  if (!found) {
    best = tmin;
    for (int t = tmin; t <= tmax; t++)
      if (d[t] < d[best]) best = t;
  }
  float value;
  float tau = parabolic(d, best, tmin, tmax, &value);
  *hz = (float)p->sr / tau;
  *conf = 1.0f - (value < 0 ? 0 : (value > 1 ? 1 : value));
  return found;
}

static int pitch_mpm(ai_pitch* p, const float* x, int n, float* hz, float* conf) {
  int tmax = (int)(p->sr / p->min_hz);
  int tmin = (int)(p->sr / p->max_hz);
  if (tmin < 2) tmin = 2;
  if (tmax > n - 2) tmax = n - 2;
  if (tmax <= tmin + 2) return 0;
  correlate(p, x, n, n);
  float* nsdf = p->d;
  double msum = 0;
  for (int j = 0; j < n; j++) msum += 2.0 * x[j] * x[j];
  for (int t = 0; t <= tmax; t++) {
    if (t > 0) msum -= (double)x[t - 1] * x[t - 1] + (double)x[n - t] * x[n - t];
    nsdf[t] = msum > 1e-12 ? (float)(2.0 * p->xr[t] / msum) : 0.0f;
  }
  int keys[256];
  int nk = 0;
  int t = 1;
  while (t <= tmax && nsdf[t] > 0) t++;
  while (t <= tmax && nk < 256) {
    while (t <= tmax && nsdf[t] <= 0) t++;
    int best = -1;
    while (t <= tmax && nsdf[t] > 0) {
      if (best < 0 || nsdf[t] > nsdf[best]) best = t;
      t++;
    }
    if (best >= tmin) keys[nk++] = best;
  }
  if (nk == 0) return 0;
  float top = 0;
  for (int i = 0; i < nk; i++)
    if (nsdf[keys[i]] > top) top = nsdf[keys[i]];
  int chosen = keys[0];
  for (int i = 0; i < nk; i++) {
    if (nsdf[keys[i]] >= 0.9f * top) {
      chosen = keys[i];
      break;
    }
  }
  float value;
  float tau = parabolic(nsdf, chosen, tmin, tmax, &value);
  *hz = (float)p->sr / tau;
  *conf = value < 0 ? 0 : (value > 1 ? 1 : value);
  return *conf >= p->threshold;
}

AI_API int32_t ai_pitch_estimate(void* h, const float* x, int32_t n, float* hz, float* confidence) {
  ai_pitch* p = (ai_pitch*)h;
  *hz = 0;
  *confidence = 0;
  if (p == NULL || x == NULL || n <= 8) return 0;
  if (n > p->max_frame) n = p->max_frame;
  return p->algorithm == 1 ? pitch_mpm(p, x, n, hz, confidence) : pitch_yin(p, x, n, hz, confidence);
}
