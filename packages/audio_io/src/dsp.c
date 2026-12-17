#include "audio_io.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>

#include "pffft.h"

#define AI_PI 3.14159265358979323846

/* FFTs run on PFFFT (SIMD: NEON, SSE) where it takes the size; the radix-2 code below is the fallback. */
typedef struct simd_fft {
  PFFFT_Setup* setup;
  float* in;
  float* out;
  float* work;
} simd_fft;

static void simd_fft_free(simd_fft* f) {
  if (f->setup) pffft_destroy_setup(f->setup);
  pffft_aligned_free(f->in);
  pffft_aligned_free(f->out);
  pffft_aligned_free(f->work);
  memset(f, 0, sizeof(*f));
}

/* floats is n for a real transform, 2n for a complex one. */
static int simd_fft_init(simd_fft* f, int n, int floats, pffft_transform_t kind) {
  memset(f, 0, sizeof(*f));
  if (!pffft_is_valid_size(n, kind)) return 0;
  f->setup = pffft_new_setup(n, kind);
  f->in = (float*)pffft_aligned_malloc(sizeof(float) * (size_t)floats);
  f->out = (float*)pffft_aligned_malloc(sizeof(float) * (size_t)floats);
  f->work = (float*)pffft_aligned_malloc(sizeof(float) * (size_t)floats);
  if (f->setup && f->in && f->out && f->work) return 1;
  simd_fft_free(f);
  return 0;
}

typedef struct cfft {
  int n;
  simd_fft simd;
  int* rev;
  float* cs;
  float* sn;
} cfft;

static void cfft_free(cfft* p) {
  if (p == NULL) return;
  simd_fft_free(&p->simd);
  free(p->rev);
  free(p->cs);
  free(p->sn);
  free(p);
}

static cfft* cfft_new(int n) {
  cfft* p = (cfft*)calloc(1, sizeof(cfft));
  if (p == NULL) return NULL;
  p->n = n;
  simd_fft_init(&p->simd, n, 2 * n, PFFFT_COMPLEX);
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
  const simd_fft* f = &p->simd;
  if (f->setup) {
    for (int i = 0; i < n; i++) {
      f->in[2 * i] = re[i];
      f->in[2 * i + 1] = im[i];
    }
    pffft_transform_ordered(f->setup, f->in, f->out, f->work, inverse ? PFFFT_BACKWARD : PFFFT_FORWARD);
    for (int i = 0; i < n; i++) {
      re[i] = f->out[2 * i];
      im[i] = f->out[2 * i + 1];
    }
    return;
  }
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
  simd_fft simd;
  cfft* half;
  float* re;
  float* im;
  float* wc;
  float* ws;
} rfft;

static void rfft_free(rfft* p) {
  if (p == NULL) return;
  simd_fft_free(&p->simd);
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
  if (simd_fft_init(&p->simd, n, n, PFFFT_REAL)) return p;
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

/* PFFFT's ordered real output: bin 0, bin n/2, then bins 1..n/2-1 as (re, im). */
static const float* rfft_simd(rfft* p, const float* x) {
  const simd_fft* f = &p->simd;
  memcpy(f->in, x, sizeof(float) * (size_t)p->n);
  pffft_transform_ordered(f->setup, f->in, f->out, f->work, PFFFT_FORWARD);
  return f->out;
}

static void rfft_mag(rfft* p, const float* x, float* mag);

/* Scaled magnitudes of bins 0..kmax of a windowed real signal. */
static void rfft_mag_win(rfft* p, const float* x, const float* win, float scale, float* mag, int kmax, float* tmp) {
  if (p->simd.setup) {
    const simd_fft* f = &p->simd;
    for (int i = 0; i < p->n; i++) f->in[i] = x[i] * win[i];
    pffft_transform_ordered(f->setup, f->in, f->out, f->work, PFFFT_FORWARD);
    const float* o = f->out;
    int h = p->n / 2;
    mag[0] = fabsf(o[0]) * scale;
    for (int k = 1; k <= kmax && k < h; k++) mag[k] = sqrtf(o[2 * k] * o[2 * k] + o[2 * k + 1] * o[2 * k + 1]) * scale;
    if (kmax >= h) mag[h] = fabsf(o[1]) * scale;
    return;
  }
  for (int i = 0; i < p->n; i++) tmp[i] = x[i] * win[i];
  rfft_mag(p, tmp, mag);
  for (int k = 0; k <= kmax; k++) mag[k] *= scale;
  for (int k = kmax + 1; k <= p->n / 2; k++) mag[k] = 0;
}

/* Magnitudes of bins 0..n/2 of a real signal, through a half-size complex FFT. */
static void rfft_mag(rfft* p, const float* x, float* mag) {
  int h = p->n / 2;
  if (p->simd.setup) {
    const float* o = rfft_simd(p, x);
    mag[0] = fabsf(o[0]);
    mag[h] = fabsf(o[1]);
    for (int k = 1; k < h; k++) mag[k] = sqrtf(o[2 * k] * o[2 * k] + o[2 * k + 1] * o[2 * k + 1]);
    return;
  }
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

/* Bins 0..n/2 as complex values, X(k) = sum x[m] e^(-i 2 pi k m / n). */
static void rfft_cplx(rfft* p, const float* x, float* re, float* im) {
  int h = p->n / 2;
  if (p->simd.setup) {
    const float* o = rfft_simd(p, x);
    re[0] = o[0];
    im[0] = 0;
    re[h] = o[1];
    im[h] = 0;
    for (int k = 1; k < h; k++) {
      re[k] = o[2 * k];
      im[k] = o[2 * k + 1];
    }
    return;
  }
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
    re[k] = er + wr * orr - wi * oi;
    im[k] = ei + wr * oi + wi * orr;
  }
}

static double princarg(double x) { return x - 2.0 * AI_PI * floor(x / (2.0 * AI_PI) + 0.5); }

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

/* Symmetric eigen decomposition of a k x k matrix by cyclic Jacobi; vectors in columns of v. */
static void jacobi_eigen(double* a, double* v, int k) {
  for (int i = 0; i < k * k; i++) v[i] = (i / k == i % k) ? 1.0 : 0.0;
  for (int sweep = 0; sweep < 60; sweep++) {
    double off = 0;
    for (int p = 0; p < k; p++)
      for (int q = p + 1; q < k; q++) off += a[p * k + q] * a[p * k + q];
    if (off < 1e-24) break;
    for (int p = 0; p < k; p++) {
      for (int q = p + 1; q < k; q++) {
        double apq = a[p * k + q];
        if (fabs(apq) < 1e-300) continue;
        double theta = (a[q * k + q] - a[p * k + p]) / (2.0 * apq);
        double t = (theta >= 0 ? 1.0 : -1.0) / (fabs(theta) + sqrt(theta * theta + 1.0));
        double c = 1.0 / sqrt(t * t + 1.0), sn = t * c;
        for (int j = 0; j < k; j++) {
          double x = a[p * k + j], y = a[q * k + j];
          a[p * k + j] = c * x - sn * y;
          a[q * k + j] = sn * x + c * y;
        }
        for (int j = 0; j < k; j++) {
          double x = a[j * k + p], y = a[j * k + q];
          a[j * k + p] = c * x - sn * y;
          a[j * k + q] = sn * x + c * y;
        }
        for (int j = 0; j < k; j++) {
          double x = v[j * k + p], y = v[j * k + q];
          v[j * k + p] = c * x - sn * y;
          v[j * k + q] = sn * x + c * y;
        }
      }
    }
  }
}

#define OPT_BASIS 8
#define OPT_GRID 512

/* The window with the most energy inside +-2 bins for a fixed cos^2 fall over
   the last m samples: a concentration (Slepian) problem over a cosine basis
   for the rise, solved on a coarse grid. */
static float* optimal_window(int n, int m, float* scale) {
  if (m >= n / 2) return hann(n, scale);
  int up = n - m, stride = n / OPT_GRID > 0 ? n / OPT_GRID : 1, g = n / stride, k = OPT_BASIS;
  double* b = (double*)malloc(sizeof(double) * (size_t)g * k);
  double* ab = (double*)malloc(sizeof(double) * (size_t)g * k);
  float* w = (float*)malloc(sizeof(float) * (size_t)n);
  if (!b || !ab || !w) {
    free(b);
    free(ab);
    free(w);
    return NULL;
  }
  for (int i = 0; i < g; i++) {
    int x = i * stride;
    for (int j = 0; j < k; j++) {
      double at_up = cos(AI_PI * j);
      double f = x < up ? cos(AI_PI * j * (double)x / up) : at_up * pow(cos(AI_PI * 0.5 * (x - up) / m), 2);
      b[i * k + j] = f;
    }
  }
  double band = 2.0 / n;
  for (int i = 0; i < g; i++) {
    for (int j = 0; j < k; j++) {
      double sum = 0;
      for (int l = 0; l < g; l++) {
        int d = (i - l) * stride;
        double a = d == 0 ? 2.0 * band : sin(2.0 * AI_PI * band * d) / (AI_PI * d);
        sum += a * b[l * k + j];
      }
      ab[i * k + j] = sum;
    }
  }
  double pm[OPT_BASIS * OPT_BASIS], mm[OPT_BASIS * OPT_BASIS], lo[OPT_BASIS * OPT_BASIS] = {0};
  for (int p = 0; p < k; p++)
    for (int q = 0; q < k; q++) {
      double sp = 0, sm = 0;
      for (int i = 0; i < g; i++) {
        sp += b[i * k + p] * ab[i * k + q];
        sm += b[i * k + p] * b[i * k + q];
      }
      pm[p * k + q] = sp;
      mm[p * k + q] = sm + (p == q ? 1e-9 * g : 0);
    }
  for (int i = 0; i < k; i++) {
    for (int j = 0; j <= i; j++) {
      double sum = mm[i * k + j];
      for (int l = 0; l < j; l++) sum -= lo[i * k + l] * lo[j * k + l];
      lo[i * k + j] = i == j ? sqrt(sum > 1e-300 ? sum : 1e-300) : sum / lo[j * k + j];
    }
  }
  /* C = L^-1 P L^-T */
  double t[OPT_BASIS * OPT_BASIS], c[OPT_BASIS * OPT_BASIS], v[OPT_BASIS * OPT_BASIS];
  for (int col = 0; col < k; col++)
    for (int i = 0; i < k; i++) {
      double sum = pm[i * k + col];
      for (int l = 0; l < i; l++) sum -= lo[i * k + l] * t[l * k + col];
      t[i * k + col] = sum / lo[i * k + i];
    }
  for (int row = 0; row < k; row++)
    for (int i = 0; i < k; i++) {
      double sum = t[row * k + i];
      for (int l = 0; l < i; l++) sum -= lo[i * k + l] * c[row * k + l];
      c[row * k + i] = sum / lo[i * k + i];
    }
  jacobi_eigen(c, v, k);
  int best = 0;
  for (int i = 1; i < k; i++)
    if (c[i * k + i] > c[best * k + best]) best = i;
  double coef[OPT_BASIS];
  for (int i = k - 1; i >= 0; i--) {
    double sum = v[i * k + best];
    for (int l = i + 1; l < k; l++) sum -= lo[l * k + i] * coef[l];
    coef[i] = sum / lo[i * k + i];
  }
  double at_up = 0;
  for (int j = 0; j < k; j++) at_up += coef[j] * cos(AI_PI * j);
  double sign = at_up < 0 ? -1.0 : 1.0, sum = 0;
  for (int x = 0; x < n; x++) {
    double f = 0;
    if (x < up) {
      for (int j = 0; j < k; j++) f += coef[j] * cos(AI_PI * j * (double)x / up);
    } else {
      f = at_up * pow(cos(AI_PI * 0.5 * (x - up) / m), 2);
    }
    f *= sign;
    w[x] = (float)(f > 0 ? f : 0);
    sum += w[x];
  }
  free(b);
  free(ab);
  if (sum <= 0) {
    free(w);
    return rise_fall(n, m, scale);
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
  float hz, tol_hz, f0;
} sal_harm;

#define SAL_COMPLEX 1
#define SAL_REASSIGN 2
#define SAL_CHIST 40
#define SAL_BACK 4
#define SAL_GTAB 65
#define SAL_PEAKS 256

typedef struct sal_peak_t {
  float mag;
  int k;
} sal_peak_t;

/* The app's own output, analysed alongside the mic so its share of every
   mic frame can be taken out before the comb. */
#define SAL_BANDS 64
typedef struct sal_ref {
  /* The last buflen reference samples, in step with the mic's buf, inside store. */
  float* buf;
  float* store;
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
  free(f->store);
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
  /* Highest bin anything reads; magnitudes above it are never computed and stay 0. */
  int kmax[SAL_RES];
  rfft* plan[SAL_RES];
  float* win[SAL_RES];
  int fall[SAL_RES];
  float* kern[SAL_RES];
  int span[SAL_RES];
  float scale[SAL_RES];
  /* The last buflen samples, sliding through store (twice as long) so a push rarely moves them. */
  float* buf;
  float* store;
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
  int mode;
  /* Raw complex spectra of the last SAL_CHIST frames, kept from frame cfrom on. */
  float* cre[SAL_RES];
  float* cim[SAL_RES];
  int64_t cfrom;
  /* Instantaneous frequency in Hz of each bin of the last rise's spectra; NAN unknown. */
  float* ifreq[SAL_RES];
  /* Length of the window ifreq was read with: partials closer than two of its bins share a lobe. */
  int ilen[SAL_RES];
  float* wd[SAL_RES];
  float* xre;
  float* xim;
  float* dre;
  float* dim;
  float* seg;
  float* old;
  sal_peak_t* peaks;
  /* Window over the samples since an onset, by resolution, rebuilt when its length changes. */
  float* sw[SAL_RES];
  float* swd[SAL_RES];
  int swlen[SAL_RES];
  float swscale[SAL_RES];
  /* Response of the longest window to a tone d bins off a bin, d from -2 to 2 in 1/16 steps. */
  float gre[SAL_GTAB];
  float gim[SAL_GTAB];
  double wcentre;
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
    free(s->cre[r]);
    free(s->cim[r]);
    free(s->ifreq[r]);
    free(s->wd[r]);
    free(s->sw[r]);
    free(s->swd[r]);
  }
  free(s->xre);
  free(s->xim);
  free(s->dre);
  free(s->dim);
  free(s->seg);
  free(s->old);
  free(s->peaks);
  free(s->resid_comb);
  free(s->store);
  free(s->comb);
  free(s->tmp);
  free(s->harms);
  free(s->hoff);
  sal_ref_free(s->ref);
  free(s);
}

AI_API void* ai_sal_create(int32_t sample_rate, int32_t hop, int32_t low_pitch, int32_t high_pitch,
                           float stretch_cents, float inharmonicity, float fmin, float fmax, int32_t resolutions,
                           int32_t harmonics, float cycles, float tail, float tail_ms, int32_t window_kind) {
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
    s->win[r] = window_kind == 1 ? optimal_window(s->len[r], s->fall[r], &s->scale[r])
                                 : rise_fall(s->len[r], s->fall[r], &s->scale[r]);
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
    s->ifreq[r] = (float*)malloc(sizeof(float) * (size_t)s->bins[r]);
    s->wd[r] = (float*)malloc(sizeof(float) * (size_t)s->len[r]);
    if (!s->plan[r] || !s->win[r] || !s->mags[r] || !s->work[r] || !s->tpl[r] || !s->resid[r] || !s->ifreq[r] ||
        !s->wd[r]) {
      ai_sal_destroy(s);
      return NULL;
    }
  }
  s->buflen = s->len[s->nres - 1];
  if (hop > s->buflen) {
    ai_sal_destroy(s);
    return NULL;
  }
  for (int r = 0; r < s->nres; r++) {
    int n = s->len[r];
    const float* w = s->win[r];
    for (int i = 0; i < n; i++) {
      float a = w[i > 0 ? i - 1 : 0], b = w[i < n - 1 ? i + 1 : n - 1];
      s->wd[r][i] = (b - a) / (i > 0 && i < n - 1 ? 2.0f : 1.0f);
    }
    for (int k = 0; k < s->bins[r]; k++) s->ifreq[r][k] = NAN;
  }
  s->store = (float*)calloc(2 * (size_t)s->buflen, sizeof(float));
  s->buf = s->store;
  s->tmp = (float*)calloc((size_t)s->buflen, sizeof(float));
  int top = s->bins[s->nres - 1];
  s->xre = (float*)calloc((size_t)top, sizeof(float));
  s->xim = (float*)calloc((size_t)top, sizeof(float));
  s->dre = (float*)calloc((size_t)top, sizeof(float));
  s->dim = (float*)calloc((size_t)top, sizeof(float));
  s->seg = (float*)calloc((size_t)s->buflen, sizeof(float));
  s->old = (float*)calloc((size_t)s->buflen, sizeof(float));
  s->peaks = (sal_peak_t*)malloc(sizeof(sal_peak_t) * (size_t)top);
  if (!s->xre || !s->xim || !s->dre || !s->dim || !s->seg || !s->old || !s->peaks) {
    ai_sal_destroy(s);
    return NULL;
  }
  {
    int n = s->buflen;
    const float* w = s->win[s->nres - 1];
    double wsum = 0, tsum = 0;
    for (int i = 0; i < n; i++) {
      wsum += w[i];
      tsum += (double)i * w[i];
    }
    s->wcentre = wsum > 0 ? tsum / wsum : n / 2.0;
    for (int j = 0; j < SAL_GTAB; j++) {
      double d = (j - (SAL_GTAB - 1) / 2) / 16.0, re = 0, im = 0;
      for (int i = 0; i < n; i++) {
        double a = 2.0 * AI_PI * d * i / n;
        re += w[i] * cos(a);
        im += w[i] * sin(a);
      }
      s->gre[j] = (float)re;
      s->gim[j] = (float)im;
    }
  }
  s->comb = (float*)calloc((size_t)SAL_HIST * (size_t)s->np, sizeof(float));
  s->harms = (sal_harm*)calloc((size_t)s->np * SAL_MAXH, sizeof(sal_harm));
  s->hoff = (int*)calloc((size_t)s->np + 1, sizeof(int));
  s->resid_comb = (float*)calloc((size_t)s->np, sizeof(float));
  if (!s->store || !s->tmp || !s->comb || !s->harms || !s->hoff || !s->resid_comb) {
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
      hm->hz = (float)fn;
      hm->f0 = (float)f0;
      // Half a semitone: still tells neighbours apart, and wide enough for a reassigned estimate.
      hm->tol_hz = (float)(fn * (pow(2.0, 50.0 / 1200.0) - 1.0));
    }
  }
  s->hoff[s->np] = count;
  for (int r = 0; r < s->nres; r++) s->kmax[r] = 0;
  for (int h = 0; h < count; h++) {
    const sal_harm* hm = &s->harms[h];
    if (hm->hi > s->kmax[hm->res]) s->kmax[hm->res] = hm->hi;
  }
  {
    // The tonality of a rise reads the longest window up to 5 kHz.
    int r = s->nres - 1, k = (int)ceil(5000.0 * s->len[r] / s->sr);
    if (k > s->kmax[r]) s->kmax[r] = k;
  }
  for (int r = 0; r < s->nres; r++) {
    // Room for the rival test's side bins and the cancellation's main lobe.
    int k = s->kmax[r] + 40 + s->span[r];
    s->kmax[r] = k < s->bins[r] - 1 ? k : s->bins[r] - 1;
  }
  return s;
}

static float peak_in(const float* mag, int lo, int hi) {
  float m = 0;
  for (int k = lo; k <= hi; k++) m = fmaxf(m, mag[k]);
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
  int top = s->kmax[r];
  rfft_mag_win(s->plan[r], src, s->win[r], s->scale[r], f->mag, top, s->tmp);
  float* env = f->env[r];
  double m2[SAL_BANDS] = {0}, r2[SAL_BANDS] = {0};
  int cnt[SAL_BANDS] = {0};
  for (int k = 0; k <= top; k++) {
    float v = f->mag[k];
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
  for (int k = 0; k <= top; k++) {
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
    float* mag = s->mags[r] + (size_t)slot * (size_t)s->bins[r];
    if (s->cre[r]) {
      for (int i = 0; i < n; i++) s->tmp[i] = src[i] * s->win[r][i];
      size_t at = (size_t)(s->frames % SAL_CHIST) * (size_t)s->bins[r];
      float *re = s->cre[r] + at, *im = s->cim[r] + at;
      rfft_cplx(s->plan[r], s->tmp, re, im);
      for (int k = 0; k < s->bins[r]; k++) mag[k] = sqrtf(re[k] * re[k] + im[k] * im[k]);
      for (int k = 0; k < s->bins[r]; k++) mag[k] *= s->scale[r];
    } else {
      rfft_mag_win(s->plan[r], src, s->win[r], s->scale[r], mag, s->kmax[r], s->tmp);
    }
    if (s->ref) sal_ref_frame(s, r, slot, mag);
    spectra[r] = mag;
  }
  sal_comb(s, spectra, s->comb + (size_t)slot * (size_t)s->np);
  s->frames++;
}

static sal_ref* sal_ref_new(ai_sal* s) {
  sal_ref* f = (sal_ref*)calloc(1, sizeof(sal_ref));
  if (f == NULL) return NULL;
  f->store = (float*)calloc(2 * (size_t)s->buflen, sizeof(float));
  f->buf = f->store ? f->store + (s->buf - s->store) : NULL;
  f->mag = (float*)calloc((size_t)s->bins[s->nres - 1], sizeof(float));
  int ok = f->store && f->mag;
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
    if (s->buf + s->buflen + c > s->store + 2 * (size_t)s->buflen) {
      memmove(s->store, s->buf, sizeof(float) * (size_t)s->buflen);
      s->buf = s->store;
      if (s->ref) {
        memmove(s->ref->store, s->ref->buf, sizeof(float) * (size_t)s->buflen);
        s->ref->buf = s->ref->store;
      }
    }
    memcpy(s->buf + s->buflen, x, sizeof(float) * (size_t)c);
    s->buf += c;
    if (s->ref) {
      sal_ref* f = s->ref;
      f->buf += c;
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

/* Peak of a partial's bins; with reassignment only bins whose own frequency
   lies within the partial's tolerance count, so a neighbour's leakage does not. */
static float sal_peak(const ai_sal* s, const sal_harm* hm, const float* mag) {
  if (!(s->mode & SAL_REASSIGN) || hm->f0 * s->ilen[hm->res] < 2.0f * s->sr) return peak_in(mag, hm->lo, hm->hi);
  const float* f = s->ifreq[hm->res];
  float m = 0;
  for (int k = hm->lo; k <= hm->hi; k++) {
    if (mag[k] <= m) continue;
    if (isnan(f[k]) || fabsf(f[k] - hm->hz) <= hm->tol_hz) m = mag[k];
  }
  return m;
}

static void sal_rise_comb(const ai_sal* s, float* const* spectra, float* rise, float* even, float* odd, float* third,
                          float* other, float* support) {
  float ev[SAL_MAXH], od[SAL_MAXH], th[SAL_MAXH], ot[SAL_MAXH], all[SAL_MAXH];
  for (int i = 0; i < s->np; i++) {
    int ne = 0, no = 0, nt = 0, nx = 0, na = 0;
    float sum = 0, wsum = 0;
    for (int hh = s->hoff[i]; hh < s->hoff[i + 1]; hh++) {
      const sal_harm* hm = &s->harms[hh];
      float a = sal_peak(s, hm, spectra[hm->res]);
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
}

static int sal_cavail(const ai_sal* s, int64_t f) {
  return s->cre[0] && f >= s->cfrom && f >= 0 && f < s->frames && f >= s->frames - SAL_CHIST;
}

static void sal_cget(const ai_sal* s, int r, int64_t f, int k, double* re, double* im) {
  size_t at = (size_t)(f % SAL_CHIST) * (size_t)s->bins[r] + (size_t)k;
  *re = s->cre[r][at];
  *im = s->cim[r][at];
}

/* Phase advance per hop of bin k at frame b: from the last two hops, which
   must agree (a steady partial), refined over 4 and 8 hops. */
static int sal_advance(const ai_sal* s, int r, int k, int64_t b, double* adv) {
  if (!sal_cavail(s, b - 2) || !sal_cavail(s, b)) return 0;
  double r0, i0, r1, i1, r2, i2;
  sal_cget(s, r, b, k, &r0, &i0);
  sal_cget(s, r, b - 1, k, &r1, &i1);
  sal_cget(s, r, b - 2, k, &r2, &i2);
  if (r0 * r0 + i0 * i0 < 1e-30 || r1 * r1 + i1 * i1 < 1e-30 || r2 * r2 + i2 * i2 < 1e-30) return 0;
  double p0 = atan2(i0, r0), p1 = atan2(i1, r1), p2 = atan2(i2, r2);
  double d1 = princarg(p0 - p1), d2 = princarg(p1 - p2);
  if (fabs(princarg(d1 - d2)) > 0.3) return 0;
  double d = d1 + 0.5 * princarg(d2 - d1);
  for (int span = 4; span <= 8; span *= 2) {
    if (!sal_cavail(s, b - span)) break;
    double rs, is;
    sal_cget(s, r, b - span, k, &rs, &is);
    if (rs * rs + is * is < 1e-30) break;
    double pred = span * d;
    d = (pred + princarg(p0 - atan2(is, rs) - pred)) / span;
  }
  *adv = d;
  return 1;
}

/* How far off carrying bin k forward has been for this partial: frame b
   predicted from SAL_BACK hops earlier with the advance known then, scaled
   to dn hops. Beating unison strings and noise make it large. -1 unknown. */
static double sal_floor(const ai_sal* s, int r, int k, int64_t b, int64_t dn) {
  double adv;
  if (!sal_advance(s, r, k, b - SAL_BACK, &adv)) return -1;
  double xr, xi, pr, pi;
  sal_cget(s, r, b, k, &xr, &xi);
  sal_cget(s, r, b - SAL_BACK, k, &pr, &pi);
  double xm = sqrt(xr * xr + xi * xi), pm = sqrt(pr * pr + pi * pi);
  double g = pm > xm && pm > 0 ? xm / pm : 1.0;
  double c = cos(adv * SAL_BACK), sn = sin(adv * SAL_BACK);
  double dr = xr - g * (pr * c - pi * sn), di = xi - g * (pr * sn + pi * c);
  // Twice the backtest: the best F1 on MAPS, docs/mic_dataset.md.
  return 2.0 * sqrt(dr * dr + di * di) * s->scale[r] * (double)dn / SAL_BACK;
}

/* What the app's own sound added between the frames comes off the rise. */
static void sal_own_sub(const ai_sal* s, int r, int64_t after, int64_t before, float* out) {
  if (s->ref == NULL || !s->ref->used) return;
  const float* a = s->ref->own[r] + (size_t)(after % SAL_HIST) * (size_t)s->bins[r];
  const float* b = s->ref->own[r] + (size_t)(before % SAL_HIST) * (size_t)s->bins[r];
  for (int k = 0; k < s->bins[r]; k++) {
    float d = a[k] - b[k];
    if (d > 0) out[k] = out[k] > d ? out[k] - d : 0;
  }
}

/* Instantaneous frequency per bin from a window's and its derivative's spectra. */
static void sal_ifreq_fill(ai_sal* s, int r, int n) {
  for (int k = 0; k < s->bins[r]; k++) {
    double xr = s->xre[k], xi = s->xim[k], den = xr * xr + xi * xi;
    if (den < 1e-30) {
      s->ifreq[r][k] = NAN;
      continue;
    }
    double q = (s->dim[k] * xr - s->dre[k] * xi) / den;
    s->ifreq[r][k] = (float)((2.0 * AI_PI * k / n - q) * s->sr / (2.0 * AI_PI));
  }
}

static int64_t sal_pushed(const ai_sal* s) { return s->frames * s->hop + s->pending; }

/* Reassigned frequencies of the frame ending at end, while its samples are still buffered. */
static void sal_reassign_frame(ai_sal* s, int64_t end) {
  int64_t behind = sal_pushed(s) - end;
  for (int r = 0; r < s->nres; r++) {
    int n = s->len[r];
    for (int k = 0; k < s->bins[r]; k++) s->ifreq[r][k] = NAN;
    if (behind < 0 || behind + n > s->buflen) continue;
    const float* x = s->buf + s->buflen - behind - n;
    for (int i = 0; i < n; i++) s->tmp[i] = x[i] * s->win[r][i];
    rfft_cplx(s->plan[r], s->tmp, s->xre, s->xim);
    for (int i = 0; i < n; i++) s->tmp[i] = x[i] * s->wd[r][i];
    rfft_cplx(s->plan[r], s->tmp, s->dre, s->dim);
    sal_ifreq_fill(s, r, n);
    s->ilen[r] = n;
  }
}

static void sal_clear_ifreq(ai_sal* s) {
  for (int r = 0; r < s->nres; r++)
    for (int k = 0; k < s->bins[r]; k++) s->ifreq[r][k] = NAN;
}

/* Rise spectra of the complex difference between the after frame and the
   before frame carried forward by each bin's phase advance, scaled down to
   the after frame's level so a decaying note leaves nothing. */
static void sal_complex_rise(ai_sal* s, int64_t after, int64_t before) {
  int64_t dn = after - before;
  for (int r = 0; r < s->nres; r++) {
    double sc = s->scale[r];
    for (int k = 0; k < s->bins[r]; k++) {
      double ar, ai, br, bi, adv;
      sal_cget(s, r, after, k, &ar, &ai);
      sal_cget(s, r, before, k, &br, &bi);
      double am = sqrt(ar * ar + ai * ai) * sc, bm = sqrt(br * br + bi * bi) * sc;
      double v = am > bm ? am - bm : 0, floor;
      if (bm > 0 && sal_advance(s, r, k, before, &adv) && (floor = sal_floor(s, r, k, before, dn)) >= 0) {
        double c = cos(adv * dn), sn = sin(adv * dn);
        double g = bm > am ? am / bm : 1.0;
        double dr = ar * sc - g * (br * c - bi * sn) * sc, di = ai * sc - g * (br * sn + bi * c) * sc;
        double cv = sqrt(dr * dr + di * di) - floor;
        if (cv > v) v = cv;
      }
      s->work[r][k] = (float)v;
    }
    sal_own_sub(s, r, after, before, s->work[r]);
  }
}

AI_API int32_t ai_sal_rise(void* h, int64_t after, int64_t before, float* rise, float* even, float* odd,
                           float* third, float* other, float* support) {
  ai_sal* s = (ai_sal*)h;
  if (s == NULL || !sal_has(s, after) || !sal_has(s, before)) return 0;
  float* spectra[SAL_RES];
  if ((s->mode & SAL_COMPLEX) && sal_cavail(s, after) && sal_cavail(s, before)) {
    sal_complex_rise(s, after, before);
  } else {
    for (int r = 0; r < s->nres; r++) {
      const float* a = s->mags[r] + (size_t)(after % SAL_HIST) * (size_t)s->bins[r];
      const float* b = s->mags[r] + (size_t)(before % SAL_HIST) * (size_t)s->bins[r];
      for (int k = 0; k < s->bins[r]; k++) {
        float d = a[k] - b[k];
        s->work[r][k] = d > 0 ? d : 0;
      }
    }
  }
  for (int r = 0; r < s->nres; r++) spectra[r] = s->work[r];
  if (s->mode & SAL_REASSIGN) sal_reassign_frame(s, (after + 1) * s->hop);
  sal_rise_comb(s, spectra, rise, even, odd, third, other, support);
  return 1;
}

static int sal_peak_cmp(const void* a, const void* b) {
  float x = ((const sal_peak_t*)a)->mag, y = ((const sal_peak_t*)b)->mag;
  return x < y ? 1 : (x > y ? -1 : 0);
}

/* The sound before an onset carried on as sinusoids: the peaks of the
   longest before frame, each at the frequency of its phase advance, with its
   amplitude and phase through the window's response, decaying as it did
   over the last hops. Adds L samples from sample from into out. */
static void sal_synth_old(ai_sal* s, int64_t before, int64_t from, int len, float* out) {
  int r = s->nres - 1, n = s->len[r], bins = s->bins[r];
  const float* mag = s->mags[r] + (size_t)(before % SAL_HIST) * (size_t)bins;
  sal_peak_t* peaks = s->peaks;
  int np = 0;
  float top = 0;
  for (int k = 1; k < bins - 1; k++)
    if (mag[k] > top) top = mag[k];
  if (top <= 0) return;
  for (int k = 1; k < bins - 1; k++)
    if (mag[k] >= mag[k - 1] && mag[k] > mag[k + 1] && mag[k] > 1e-3f * top) peaks[np++] = (sal_peak_t){mag[k], k};
  qsort(peaks, (size_t)np, sizeof(sal_peak_t), sal_peak_cmp);
  if (np > SAL_PEAKS) np = SAL_PEAKS;
  int64_t n0 = (before + 1) * s->hop - n;
  double tc = n0 + s->wcentre;
  for (int p = 0; p < np; p++) {
    int k = peaks[p].k;
    double adv;
    if (!sal_advance(s, r, k, before, &adv)) continue;
    double nominal = 2.0 * AI_PI * k * s->hop / n;
    double w = (nominal + princarg(adv - nominal)) / s->hop;
    double d = w * n / (2.0 * AI_PI) - k;
    if (fabs(d) > 1.9) continue;
    double x = d * 16.0 + (SAL_GTAB - 1) / 2;
    int j = (int)floor(x);
    double t = x - j;
    double gr = s->gre[j] + t * (s->gre[j + 1] - s->gre[j]), gi = s->gim[j] + t * (s->gim[j + 1] - s->gim[j]);
    double g2 = gr * gr + gi * gi;
    if (g2 < 1e-30) continue;
    double xr, xi;
    sal_cget(s, r, before, k, &xr, &xi);
    double cr = (xr * gr + xi * gi) / g2, ci = (xi * gr - xr * gi) / g2;
    double rho = 1.0;
    if (sal_cavail(s, before - 4)) {
      double pr, pi;
      sal_cget(s, r, before - 4, k, &pr, &pi);
      double was = sqrt(pr * pr + pi * pi), now = sqrt(xr * xr + xi * xi);
      if (was > 0 && now < was) {
        double ratio = now / was;
        rho = pow(ratio < 0.25 ? 0.25 : ratio, 1.0 / (4.0 * s->hop));
      }
    }
    double ph = w * (double)(from - n0), amp = pow(rho, (double)from - tc);
    double zr = amp * (cr * cos(ph) - ci * sin(ph)), zi = amp * (cr * sin(ph) + ci * cos(ph));
    double sr_ = rho * cos(w), si_ = rho * sin(w);
    for (int i = 0; i < len; i++) {
      out[i] += (float)(2.0 * zr);
      double nr = zr * sr_ - zi * si_;
      zi = zr * si_ + zi * sr_;
      zr = nr;
    }
  }
}

static int sal_since_window(ai_sal* s, int r, int n) {
  if (s->swlen[r] == n) return 1;
  free(s->sw[r]);
  free(s->swd[r]);
  s->swlen[r] = 0;
  s->sw[r] = (float*)malloc(sizeof(float) * (size_t)n);
  s->swd[r] = (float*)malloc(sizeof(float) * (size_t)n);
  if (!s->sw[r] || !s->swd[r]) return 0;
  // The samples start at the onset already, so the rise is as short as the fall: the window keeps them all.
  int m = s->fall[r] < n / 2 ? s->fall[r] : n / 2;
  double sum = 0;
  for (int i = 0; i < n; i++) {
    double v = 1.0;
    if (i < m) v = sin(AI_PI * 0.5 * i / m);
    else if (i >= n - m) v = cos(AI_PI * 0.5 * (i - (n - m)) / m);
    s->sw[r][i] = (float)(v * v);
    sum += s->sw[r][i];
  }
  s->swscale[r] = (float)(2.0 / sum);
  const float* w = s->sw[r];
  for (int i = 0; i < n; i++) {
    float a = w[i > 0 ? i - 1 : 0], b = w[i < n - 1 ? i + 1 : n - 1];
    s->swd[r][i] = (b - a) / (i > 0 && i < n - 1 ? 2.0f : 1.0f);
  }
  s->swlen[r] = n;
  return 1;
}

AI_API int32_t ai_sal_rise_since(void* h, int64_t after, int64_t before, int64_t onset, float* rise, float* even,
                                 float* odd, float* third, float* other, float* support) {
  ai_sal* s = (ai_sal*)h;
  if (s == NULL || !sal_has(s, after) || !sal_has(s, before)) return 0;
  int64_t end = (after + 1) * s->hop, behind = sal_pushed(s) - end;
  int64_t span = end - onset;
  if (span > s->buflen) span = s->buflen;
  if (span < 64 || behind < 0 || behind + span > s->buflen)
    return ai_sal_rise(h, after, before, rise, even, odd, third, other, support);
  int len = (int)span;
  const float* x = s->buf + s->buflen - behind - len;
  int synth = (s->mode & SAL_COMPLEX) && sal_cavail(s, before) && sal_cavail(s, before - 2);
  memset(s->old, 0, sizeof(float) * (size_t)len);
  if (synth) sal_synth_old(s, before, end - len, len, s->old);
  for (int i = 0; i < len; i++) s->seg[i] = x[i] - s->old[i];
  float* spectra[SAL_RES];
  for (int r = 0; r < s->nres; r++) {
    int n = s->len[r], m = len < n ? len : n;
    if (!sal_since_window(s, r, m)) return 0;
    memset(s->tmp, 0, sizeof(float) * (size_t)n);
    const float* src = s->seg + len - m;
    for (int i = 0; i < m; i++) s->tmp[n - m + i] = src[i] * s->sw[r][i];
    rfft_cplx(s->plan[r], s->tmp, s->xre, s->xim);
    if (s->mode & SAL_REASSIGN) {
      memset(s->tmp, 0, sizeof(float) * (size_t)n);
      for (int i = 0; i < m; i++) s->tmp[n - m + i] = src[i] * s->swd[r][i];
      rfft_cplx(s->plan[r], s->tmp, s->dre, s->dim);
      sal_ifreq_fill(s, r, n);
      s->ilen[r] = m;
    } else {
      for (int k = 0; k < s->bins[r]; k++) s->ifreq[r][k] = NAN;
    }
    const float* mb = s->mags[r] + (size_t)(before % SAL_HIST) * (size_t)s->bins[r];
    float sc = s->swscale[r];
    for (int k = 0; k < s->bins[r]; k++) {
      float v = sc * sqrtf(s->xre[k] * s->xre[k] + s->xim[k] * s->xim[k]);
      s->work[r][k] = v;
    }
    if (synth) {
      /* Plain since-window spectrum for the magnitude fallback. */
      memset(s->tmp, 0, sizeof(float) * (size_t)n);
      const float* raw = x + len - m;
      for (int i = 0; i < m; i++) s->tmp[n - m + i] = raw[i] * s->sw[r][i];
      rfft_mag(s->plan[r], s->tmp, s->resid[r]);
    }
    int lr = s->nres - 1;
    for (int k = 0; k < s->bins[r]; k++) {
      double v;
      if (!synth) {
        v = s->work[r][k] - mb[k];
      } else {
        double plain = sc * s->resid[r][k] - mb[k];
        int kl = (int)((int64_t)k * s->len[lr] / s->len[r]);
        double floor = sal_floor(s, lr, kl, before, (end - (before + 1) * s->hop) / s->hop + 1);
        v = floor < 0 ? plain : s->work[r][k] - floor;
        if (plain > v) v = plain;
      }
      s->work[r][k] = (float)(v > 0 ? v : 0);
    }
    sal_own_sub(s, r, after, before, s->work[r]);
    spectra[r] = s->work[r];
  }
  sal_rise_comb(s, spectra, rise, even, odd, third, other, support);
  return 1;
}

AI_API void ai_sal_set_mode(void* h, int32_t mode) {
  ai_sal* s = (ai_sal*)h;
  if (s == NULL) return;
  if ((mode & SAL_COMPLEX) && s->cre[0] == NULL) {
    for (int r = 0; r < s->nres; r++) {
      s->cre[r] = (float*)calloc((size_t)SAL_CHIST * (size_t)s->bins[r], sizeof(float));
      s->cim[r] = (float*)calloc((size_t)SAL_CHIST * (size_t)s->bins[r], sizeof(float));
      if (!s->cre[r] || !s->cim[r]) {
        for (int q = 0; q <= r; q++) {
          free(s->cre[q]);
          free(s->cim[q]);
          s->cre[q] = s->cim[q] = NULL;
        }
        mode &= ~SAL_COMPLEX;
        break;
      }
    }
    s->cfrom = s->frames;
  }
  s->mode = mode;
  if (!(mode & SAL_REASSIGN)) sal_clear_ifreq(s);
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
#define ONS_TIERS 2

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
  /* Thresholds judged on the same features, each with its own refractory time: strong and weak onsets in one
     pass. */
  float threshold[ONS_TIERS];
  int64_t last_onset[ONS_TIERS];
  int tiers;
  float gate;
  int64_t refractory;
  int64_t q_at[ONS_QUEUE];
  float q_strength[ONS_QUEUE], q_level[ONS_QUEUE];
  int q_tier[ONS_QUEUE];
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
  o->threshold[0] = threshold_db;
  o->tiers = 1;
  o->gate = gate_db;
  o->refractory = (int64_t)(refractory_ms * 0.001 * sample_rate);
  for (int t = 0; t < ONS_TIERS; t++) o->last_onset[t] = INT64_MIN / 2;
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

/* Returns a bit per tier that found an onset in this frame, with its time, strength and level in tier order. */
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
  if (!(f >= o->flux[0] && f > o->flux[2] && lvl > o->gate)) return 0;
  int fired = 0, refined = 0;
  int64_t t = 0;
  float level = 0;
  for (int k = 0; k < o->tiers; k++) {
    if (!(f > o->threshold[k] && o->start[1] - o->last_onset[k] > o->refractory)) continue;
    if (!refined) {
      t = onset_refine(o, o->start[1], &level);
      refined = 1;
    }
    if (t - o->last_onset[k] <= o->refractory) continue;
    o->last_onset[k] = t;
    at[k] = t;
    strength[k] = f;
    level_db[k] = level;
    fired |= 1 << k;
  }
  return fired;
}

static int32_t onset_push(ai_onset* o, const float* x, const float* ref, int32_t n, int64_t* at, float* strength,
                          float* level_db, int32_t* tier, int32_t max_out) {
  if (ref && o->ref == NULL) o->ref = (float*)calloc(ONS_RAW, sizeof(float));
  if (ref && o->ref) o->ref_used = 1;
  int found = 0;
  while (found < max_out && found < o->qn) {
    at[found] = o->q_at[found];
    strength[found] = o->q_strength[found];
    level_db[found] = o->q_level[found];
    if (tier) tier[found] = o->q_tier[found];
    found++;
  }
  o->qn -= found;
  memmove(o->q_at, o->q_at + found, sizeof(int64_t) * (size_t)o->qn);
  memmove(o->q_strength, o->q_strength + found, sizeof(float) * (size_t)o->qn);
  memmove(o->q_level, o->q_level + found, sizeof(float) * (size_t)o->qn);
  memmove(o->q_tier, o->q_tier + found, sizeof(int) * (size_t)o->qn);
  for (int i = 0; i < n; i++) {
    o->raw[o->total % ONS_RAW] = x[i];
    if (o->ref) o->ref[o->total % ONS_RAW] = ref ? ref[i] : 0.0f;
    o->total++;
    o->since_hop++;
    if (o->since_hop >= o->hop && o->total >= o->n) {
      o->since_hop = 0;
      int64_t t[ONS_TIERS], prev[ONS_TIERS];
      float st[ONS_TIERS], l[ONS_TIERS];
      memcpy(prev, o->last_onset, sizeof(prev));
      int fired = onset_frame(o, t, st, l);
      for (int k = 0; k < o->tiers; k++) {
        if (!(fired & (1 << k))) continue;
        if (found < max_out) {
          at[found] = t[k];
          strength[found] = st[k];
          level_db[found] = l[k];
          if (tier) tier[found] = k;
          found++;
        } else if (o->qn < ONS_QUEUE) {
          o->q_at[o->qn] = t[k];
          o->q_strength[o->qn] = st[k];
          o->q_level[o->qn] = l[k];
          o->q_tier[o->qn] = k;
          o->qn++;
        } else {
          // Dropped, so it must not hold off the next real onset.
          o->last_onset[k] = prev[k];
        }
      }
    }
  }
  return found;
}

AI_API int32_t ai_onset_push(void* h, const float* x, int32_t n, int64_t* at, float* strength, float* level_db,
                             int32_t max_out) {
  ai_onset* o = (ai_onset*)h;
  if (o == NULL || x == NULL) return 0;
  return onset_push(o, x, NULL, n, at, strength, level_db, NULL, max_out);
}

AI_API int32_t ai_onset_push_ref(void* h, const float* x, const float* ref, int32_t n, int64_t* at, float* strength,
                                 float* level_db, int32_t max_out) {
  ai_onset* o = (ai_onset*)h;
  if (o == NULL || x == NULL) return 0;
  return onset_push(o, x, ref, n, at, strength, level_db, NULL, max_out);
}

AI_API int32_t ai_onset_add_tier(void* h, float threshold_db) {
  ai_onset* o = (ai_onset*)h;
  if (o == NULL || o->tiers >= ONS_TIERS) return -1;
  o->threshold[o->tiers] = threshold_db;
  return o->tiers++;
}

AI_API int32_t ai_onset_push_tiers(void* h, const float* x, const float* ref, int32_t n, int64_t* at, float* strength,
                                   float* level_db, int32_t* tier, int32_t max_out) {
  ai_onset* o = (ai_onset*)h;
  if (o == NULL || x == NULL) return 0;
  return onset_push(o, x, ref, n, at, strength, level_db, tier, max_out);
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
      /* Noise ripples the dip: its floor is the period, not its first wiggle. */
      best = t;
      for (t++; t <= tmax && d[t] < p->threshold; t++)
        if (d[t] < d[best]) best = t;
      /* A strong second harmonic dips at half the period first, but only just:
         the period itself dips far deeper. */
      float first = d[best];
      for (; first > 0.5f * p->threshold && t <= tmax; t++) {
        if (d[t] < 0.3f * first) {
          best = t;
          for (t++; t <= tmax && d[t] < p->threshold; t++)
            if (d[t] < d[best]) best = t;
          break;
        }
      }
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
