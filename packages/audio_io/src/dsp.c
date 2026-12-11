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

#define SAL_RES 3
#define SAL_HIST 64
#define SAL_MAXH 20

typedef struct sal_harm {
  int16_t n;
  int16_t res;
  int lo, hi;
  float w;
} sal_harm;

typedef struct ai_sal {
  int sr, hop, low, np;
  float stretch, inharm, fmin, fmax;
  int len[SAL_RES];
  int bins[SAL_RES];
  rfft* plan[SAL_RES];
  float* win[SAL_RES];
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

static int sal_res_for(const ai_sal* s, double f) {
  double need = 66.7 * s->sr / f;
  for (int r = 0; r < SAL_RES; r++)
    if (s->len[r] >= need) return r;
  return SAL_RES - 1;
}

AI_API void ai_sal_destroy(void* h) {
  ai_sal* s = (ai_sal*)h;
  if (s == NULL) return;
  for (int r = 0; r < SAL_RES; r++) {
    rfft_free(s->plan[r]);
    free(s->win[r]);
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
  free(s);
}

AI_API void* ai_sal_create(int32_t sample_rate, int32_t hop, int32_t low_pitch, int32_t high_pitch,
                           float stretch_cents, float inharmonicity, float fmin, float fmax) {
  if (sample_rate <= 0 || hop <= 0 || high_pitch < low_pitch) return NULL;
  ai_sal* s = (ai_sal*)calloc(1, sizeof(ai_sal));
  if (s == NULL) return NULL;
  s->sr = sample_rate;
  s->hop = hop;
  s->low = low_pitch;
  s->np = high_pitch - low_pitch + 1;
  s->stretch = stretch_cents;
  s->inharm = inharmonicity;
  s->fmin = fmin;
  s->fmax = fmax < 0.45f * sample_rate ? fmax : 0.45f * sample_rate;
  int base = sample_rate > 50000 ? 4096 : 2048;
  for (int r = 0; r < SAL_RES; r++) {
    s->len[r] = base << r;
    s->bins[r] = s->len[r] / 2 + 1;
    s->plan[r] = rfft_new(s->len[r]);
    s->win[r] = hann(s->len[r], &s->scale[r]);
    s->mags[r] = (float*)calloc((size_t)SAL_HIST * (size_t)s->bins[r], sizeof(float));
    s->work[r] = (float*)calloc((size_t)s->bins[r], sizeof(float));
    s->tpl[r] = (float*)calloc((size_t)s->bins[r], sizeof(float));
    s->resid[r] = (float*)calloc((size_t)s->bins[r], sizeof(float));
    if (!s->plan[r] || !s->win[r] || !s->mags[r] || !s->work[r] || !s->tpl[r] || !s->resid[r]) {
      ai_sal_destroy(s);
      return NULL;
    }
  }
  s->buflen = s->len[SAL_RES - 1];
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
    for (int n = 1; n <= SAL_MAXH; n++) {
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

static void sal_frame(ai_sal* s) {
  int slot = (int)(s->frames % SAL_HIST);
  float* spectra[SAL_RES];
  for (int r = 0; r < SAL_RES; r++) {
    int n = s->len[r];
    const float* src = s->buf + s->buflen - n;
    for (int i = 0; i < n; i++) s->tmp[i] = src[i] * s->win[r][i];
    float* mag = s->mags[r] + (size_t)slot * (size_t)s->bins[r];
    rfft_mag(s->plan[r], s->tmp, mag);
    for (int k = 0; k < s->bins[r]; k++) mag[k] *= s->scale[r];
    spectra[r] = mag;
  }
  sal_comb(s, spectra, s->comb + (size_t)slot * (size_t)s->np);
  s->frames++;
}

AI_API int32_t ai_sal_push(void* h, const float* x, int32_t n) {
  ai_sal* s = (ai_sal*)h;
  if (s == NULL || x == NULL) return 0;
  int made = 0;
  while (n > 0) {
    int c = s->hop - s->pending;
    if (c > n) c = n;
    memmove(s->buf, s->buf + c, sizeof(float) * (size_t)(s->buflen - c));
    memcpy(s->buf + s->buflen - c, x, sizeof(float) * (size_t)c);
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

AI_API int64_t ai_sal_frames(void* h) { return h ? ((ai_sal*)h)->frames : 0; }

AI_API int32_t ai_sal_window(void* h) { return h ? ((ai_sal*)h)->buflen : 0; }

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
  for (int r = 0; r < SAL_RES; r++) {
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

static int partial_explained(const ai_sal* s, double f, const int32_t* exclude, int n_exclude) {
  for (int e = 0; e < n_exclude; e++) {
    double f0 = pitch_hz(exclude[e], s->stretch);
    double b = s->inharm * inharmonicity_model(exclude[e]);
    for (int n = 1; n <= SAL_MAXH; n++) {
      double fn = partial_hz(f0, n, b);
      if (fn > f * 1.03) break;
      if (fabs(1200.0 * log2(fn / f)) < 30.0) return 1;
    }
  }
  return 0;
}

AI_API int32_t ai_sal_rival(void* h, int32_t rival, int32_t divisor, const int32_t* exclude, int32_t n_exclude,
                            float* shared, float* between) {
  ai_sal* s = (ai_sal*)h;
  *shared = -1.0f;
  *between = -1.0f;
  if (s == NULL || divisor < 2) return 0;
  int i = rival - s->low;
  if (i < 0 || i >= s->np) return 0;
  double f0 = pitch_hz(rival, s->stretch);
  double b = s->inharm * inharmonicity_model(rival);
  float sh[SAL_MAXH], bt[SAL_MAXH];
  int ns = 0, nb = 0;
  for (int hh = s->hoff[i]; hh < s->hoff[i + 1]; hh++) {
    const sal_harm* hm = &s->harms[hh];
    float a = peak_in(s->work[hm->res], hm->lo, hm->hi);
    if (hm->n % divisor == 0) {
      sh[ns++] = a;
    } else if (!partial_explained(s, partial_hz(f0, hm->n, b), exclude, n_exclude)) {
      bt[nb++] = a;
    }
  }
  *shared = median(sh, ns);
  *between = median(bt, nb);
  return 1;
}

static float hann_kernel(double d);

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
  for (int r = 0; r < SAL_RES; r++) memcpy(s->resid[r], s->work[r], sizeof(float) * (size_t)s->bins[r]);

  if (tonality) {
    int r = SAL_RES - 1;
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
      for (int r = 0; r < SAL_RES; r++) {
        double centre = freq[c] * s->len[r] / s->sr;
        int k0 = (int)floor(centre) - 2, k1 = (int)ceil(centre) + 2;
        for (int k = k0; k <= k1; k++) {
          if (k < 0 || k >= s->bins[r]) continue;
          float v = s->resid[r][k] - a * hann_kernel(k - centre);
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
  for (int r = 0; r < SAL_RES; r++) {
    memset(s->tpl[r], 0, sizeof(float) * (size_t)s->bins[r]);
    spectra[r] = s->tpl[r];
  }
  double f0 = pitch_hz(pitch, s->stretch);
  double b = s->inharm * inharmonicity_model(pitch);
  for (int n = 1; n <= 4 * SAL_MAXH; n++) {
    double fn = partial_hz(f0, n, b);
    if (fn >= 0.45 * s->sr) break;
    float amp = 1.0f / (float)n;
    for (int r = 0; r < SAL_RES; r++) {
      double c = fn * s->len[r] / s->sr;
      int k0 = (int)floor(c) - 2, k1 = (int)ceil(c) + 2;
      for (int k = k0; k <= k1; k++) {
        if (k < 0 || k >= s->bins[r]) continue;
        float v = amp * hann_kernel(k - c);
        if (v > s->tpl[r][k]) s->tpl[r][k] = v;
      }
    }
  }
  sal_comb(s, spectra, out);
}

/* ------------------------------------------------------------------------- */
/* Onsets: broadband energy rise over log-spaced bands.                      */

#define ONS_BANDS 12
#define ONS_HIST 8
#define ONS_RAW 8192
#define ONS_SUB 32
#define ONS_QUEUE 64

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
} ai_onset;

AI_API void ai_onset_destroy(void* h) {
  ai_onset* o = (ai_onset*)h;
  if (o == NULL) return;
  rfft_free(o->plan);
  free(o->win);
  free(o->frame);
  free(o->mag);
  free(o->raw);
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
  for (int b = 0; b < o->nb; b++) {
    double e = 0;
    for (int k = o->blo[b]; k < o->bhi[b]; k++) {
      double m = o->mag[k] * o->scale;
      e += m * m;
    }
    total += e;
    o->bands[slot][b] = (float)(10.0 * log10(e + 1e-9));
  }
  float flux = 0;
  if (o->nframes >= 4) {
    for (int b = 0; b < o->nb; b++) {
      // Max, not mean: partials beating in a decay must not read as a rise.
      float ref = o->bands[(o->nframes - 4) % ONS_HIST][b];
      for (int k = 3; k >= 2; k--) {
        float v = o->bands[(o->nframes - k) % ONS_HIST][b];
        if (v > ref) ref = v;
      }
      float d = o->bands[slot][b] - ref;
      if (d > 0) flux += d;
    }
    flux /= (float)o->nb;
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

AI_API int32_t ai_onset_push(void* h, const float* x, int32_t n, int64_t* at, float* strength, float* level_db,
                             int32_t max_out) {
  ai_onset* o = (ai_onset*)h;
  if (o == NULL || x == NULL) return 0;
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
