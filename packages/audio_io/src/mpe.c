/* Multi-pitch estimator: JIT-MPE (Kobayashi 2026) front-end and its streaming network on a chosen backend, with
   the CPU step as the fallback. */
#include "mpe.h"

#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "audio_io.h"

#if defined(_WIN32)
#include <windows.h>
#else
#include <time.h>
#endif
#if defined(__ANDROID__)
#include <sys/system_properties.h>
#elif defined(__APPLE__)
#include <TargetConditionals.h>
#include <sys/sysctl.h>
#endif

#define MPE_PI 3.14159265358979323846
#define MPE_KEEP 64
#define MPE_PHASES 512
#define MPE_WARMUP 3

static int64_t mpe_now_ns(void) {
#if defined(_WIN32)
  LARGE_INTEGER f, c;
  QueryPerformanceFrequency(&f);
  QueryPerformanceCounter(&c);
  return (int64_t)((double)c.QuadPart * 1e9 / (double)f.QuadPart);
#else
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return (int64_t)ts.tv_sec * 1000000000 + ts.tv_nsec;
#endif
}

static int64_t mpe_cpu_ns(void) {
#if defined(_WIN32)
  FILETIME created, ended, kernel, user;
  if (!GetProcessTimes(GetCurrentProcess(), &created, &ended, &kernel, &user)) return 0;
  ULARGE_INTEGER k = {{kernel.dwLowDateTime, kernel.dwHighDateTime}}, u = {{user.dwLowDateTime, user.dwHighDateTime}};
  return (int64_t)(k.QuadPart + u.QuadPart) * 100;
#else
  struct timespec ts;
  clock_gettime(CLOCK_PROCESS_CPUTIME_ID, &ts);
  return (int64_t)ts.tv_sec * 1000000000 + ts.tv_nsec;
#endif
}

static void mpe_sleep_until(int64_t t) {
  /* Looped: the Dart VM's signals cut sleeps short. */
  for (int64_t left; (left = t - mpe_now_ns()) > 0;) {
#if defined(_WIN32)
    Sleep((DWORD)(left / 1000000) + 1);
#else
    struct timespec ts = {(time_t)(left / 1000000000), (long)(left % 1000000000)};
    nanosleep(&ts, NULL);
#endif
  }
}

typedef struct mpe_win {
  int len;
  int nfft;
  double* w;
  void* spec;
  int first[MPE_BANDS];
  int count[MPE_BANDS];
  int at[MPE_BANDS];
  double* weight;
} mpe_win;

static void mpe_win_free(mpe_win* m) {
  free(m->w);
  free(m->weight);
  ai_spec_destroy(m->spec);
}

static double mpe_midi_hz(double m) { return 440.0 * pow(2.0, (m - 69.0) / 12.0); }

/* Hann rise over all but the last fall samples, Hann fall over those; unit sum. Bands are a third of a
   semitone from MIDI 20 2/3: a triangle over the FFT bins where it spans more than one, else an
   interpolation between the two nearest bins. */
static int mpe_win_init(mpe_win* m, double ms, double fall_ms) {
  m->len = (int)floor(ms * MPE_RATE / 1000.0 + 0.5);
  int nf = (int)floor(fall_ms * MPE_RATE / 1000.0 + 0.5), nr = m->len - nf;
  m->nfft = 1;
  while (m->nfft < m->len) m->nfft <<= 1;
  m->w = (double*)malloc(sizeof(double) * (size_t)m->len);
  m->spec = ai_spec_create(m->nfft);
  if (!m->w || !m->spec) return 0;
  double sum = 0;
  for (int i = 0; i < m->len; i++) {
    m->w[i] = i < nr ? 0.5 * (1 - cos(MPE_PI * (i + 0.5) / nr)) : 0.5 * (1 + cos(MPE_PI * (i - nr + 0.5) / nf));
    sum += m->w[i];
  }
  for (int i = 0; i < m->len; i++) m->w[i] /= sum;
  double df = (double)MPE_RATE / m->nfft;
  int bins = m->nfft / 2 + 1, total = 0;
  for (int pass = 0; pass < 2; pass++) {
    if (pass == 1) {
      m->weight = (double*)malloc(sizeof(double) * (size_t)total);
      if (!m->weight) return 0;
    }
    int at = 0;
    for (int k = 0; k < MPE_BANDS; k++) {
      double centre = 21 + (k - 1) / 3.0;
      double fc = mpe_midi_hz(centre), fl = mpe_midi_hz(centre - 1 / 3.0), fh = mpe_midi_hz(centre + 1 / 3.0);
      int lo = (int)floor(fl / df) + 1, hi = (int)ceil(fh / df) - 1;
      if (hi >= bins) hi = bins - 1;
      double tri = 0;
      for (int j = lo; j <= hi; j++) {
        double f = j * df, a = (f - fl) / (fc - fl), b = (fh - f) / (fh - fc);
        tri += a < b ? a : b;
      }
      if ((fh - fl) / 2 > df && tri > 0) {
        m->first[k] = lo;
        m->count[k] = hi - lo + 1;
        if (pass == 1)
          for (int j = lo; j <= hi; j++) {
            double f = j * df, a = (f - fl) / (fc - fl), b = (fh - f) / (fh - fc);
            m->weight[at + j - lo] = (a < b ? a : b) / tri;
          }
      } else {
        double j = fc / df;
        int j0 = (int)floor(j);
        m->first[k] = j0;
        m->count[k] = 2;
        if (pass == 1) {
          m->weight[at] = 1 - (j - j0);
          m->weight[at + 1] = j - j0;
        }
      }
      m->at[k] = at;
      at += m->count[k];
    }
    total = at;
  }
  return 1;
}

typedef struct ai_mpe {
  int rate;
  double step;
  double pos;
  int half;
  float* kernel;
  float* in;
  int in_len;
  int in_cap;
  float* hist;
  int hist_len;
  int fill;
  mpe_win win[2];
  double* frame;
  double* power;
  float feat[2 * MPE_BANDS];
  int64_t rows;
  float* logits;
  uint8_t silent[MPE_KEEP];
  int delays[MPE_HEADS];
  float bias[MPE_NOTES * MPE_HEADS];
  int sel_ms[16];
  int sel_delay[16];
  int sel_n;
  mpe_backend net;
  mpe_backend cpu;
  float* state;
  int64_t budget_ns;
  int steps;
} ai_mpe;

static void mpe_backend_close(mpe_backend* b) {
  if (b->destroy) b->destroy(b->ctx);
  memset(b, 0, sizeof(*b));
}

AI_API int32_t ai_mpe_available(void) { return 1; }

AI_API int32_t ai_mpe_backend_available(int32_t backend) {
  switch (backend) {
    case MPE_CPU:
      return 1;
    case MPE_CPU_FP16:
      return mpe_cpu_fp16_supported();
    case MPE_COREML:
      return mpe_coreml_supported();
    case MPE_LITERT_GPU:
    case MPE_LITERT_QNN:
      return mpe_litert_supported(backend);
    case MPE_GLES:
      return mpe_gles_supported();
    default:
      return 0;
  }
}

AI_API void ai_mpe_destroy(void* h) {
  ai_mpe* m = (ai_mpe*)h;
  if (m == NULL) return;
  mpe_backend_close(&m->net);
  mpe_backend_close(&m->cpu);
  mpe_win_free(&m->win[0]);
  mpe_win_free(&m->win[1]);
  free(m->kernel);
  free(m->in);
  free(m->hist);
  free(m->frame);
  free(m->power);
  free(m->logits);
  free(m->state);
  free(m);
}

static double mpe_bessel0(double x) {
  double sum = 1, term = 1;
  for (int k = 1; k < 40; k++) {
    term *= (x / (2 * k)) * (x / (2 * k));
    sum += term;
  }
  return sum;
}

/* Kaiser windowed sinc, MPE_PHASES + 1 fractional offsets of 2 * half taps each, unit gain at DC. */
static int mpe_resampler_init(ai_mpe* m) {
  double cut = 0.94 * (m->step > 1 ? 1 / m->step : 1);
  m->half = (int)ceil(16 / cut);
  int taps = 2 * m->half;
  m->kernel = (float*)malloc(sizeof(float) * (size_t)(MPE_PHASES + 1) * (size_t)taps);
  m->in_cap = taps + 8192;
  m->in = (float*)calloc((size_t)m->in_cap, sizeof(float));
  if (!m->kernel || !m->in) return 0;
  double beta = 9.0, norm = mpe_bessel0(beta);
  for (int p = 0; p <= MPE_PHASES; p++) {
    double frac = (double)p / MPE_PHASES, sum = 0;
    float* k = m->kernel + (size_t)p * (size_t)taps;
    for (int i = 0; i < taps; i++) {
      double t = i - (m->half - 1) - frac, u = t / m->half;
      double w = fabs(u) < 1 ? mpe_bessel0(beta * sqrt(1 - u * u)) / norm : 0;
      double s = fabs(t) < 1e-12 ? cut : sin(MPE_PI * cut * t) / (MPE_PI * t);
      k[i] = (float)(s * w);
      sum += s * w;
    }
    for (int i = 0; i < taps; i++) k[i] = (float)(k[i] / sum);
  }
  m->in_len = m->half - 1;
  m->pos = m->half - 1;
  return 1;
}

static int mpe_open(ai_mpe* m, mpe_backend* b, int backend, const void* weights, size_t wsize, const void* model,
                    size_t msize) {
  mpe_window win[2];
  for (int c = 0; c < 2; c++) {
    const mpe_win* w = &m->win[c];
    win[c] = (mpe_window){w->len, w->nfft, w->w, w->first, w->count, w->at, w->weight};
  }
  switch (backend) {
    case MPE_CPU:
    case MPE_CPU_FP16:
      return mpe_cpu_open(b, weights, wsize, backend == MPE_CPU_FP16);
    case MPE_COREML:
      return model != NULL && mpe_coreml_open(b, model, msize);
    case MPE_LITERT_GPU:
    case MPE_LITERT_QNN:
      return model != NULL && mpe_litert_open(b, backend, model, msize, weights, wsize);
    case MPE_GLES:
      return mpe_gles_open(b, weights, wsize, win);
    default:
      return 0;
  }
}

/* weights: jit_mpe_s.weights; model: the backend's own form, if it has one. Neither is kept. A backend that
   does not open leaves the CPU step in charge (ai_mpe_backend tells). */
AI_API void* ai_mpe_create(const void* weights, int32_t wsize, const void* model, int32_t msize, int32_t backend,
                           int32_t sample_rate) {
  if (weights == NULL || wsize <= 0 || sample_rate < 8000 || sample_rate > 384000) return NULL;
  ai_mpe* m = (ai_mpe*)calloc(1, sizeof(ai_mpe));
  if (m == NULL) return NULL;
  m->rate = sample_rate;
  m->step = (double)sample_rate / MPE_RATE;
  static const int delays[MPE_HEADS] = {0, 1, 2, 4, 8};
  memcpy(m->delays, delays, sizeof(delays));
  int ok = mpe_win_init(&m->win[0], 4096 / 48.0, 10) && mpe_win_init(&m->win[1], 16384 / 48.0, 20);
  if (ok && sample_rate != MPE_RATE) ok = mpe_resampler_init(m);
  if (ok) {
    m->hist_len = m->win[1].len;
    m->hist = (float*)calloc((size_t)m->hist_len, sizeof(float));
    m->frame = (double*)malloc(sizeof(double) * (size_t)m->win[1].len);
    m->power = (double*)malloc(sizeof(double) * (size_t)(m->win[1].nfft / 2 + 1));
    m->logits = (float*)calloc((size_t)MPE_KEEP * MPE_OUT, sizeof(float));
    m->state = (float*)malloc(sizeof(float) * MPE_STATE);
    ok = m->hist && m->frame && m->power && m->logits && m->state &&
         mpe_cpu_open(&m->cpu, weights, (size_t)wsize, 0);
  }
  if (ok && backend != MPE_CPU && ai_mpe_backend_available(backend))
    (void)mpe_open(m, &m->net, backend, weights, (size_t)wsize, model, msize > 0 ? (size_t)msize : 0);
  if (!ok) {
    ai_mpe_destroy(m);
    return NULL;
  }
  return m;
}

/* The backend running the network now: the one asked for, or MPE_CPU once it failed or fell back. */
AI_API int32_t ai_mpe_backend(void* h) {
  ai_mpe* m = (ai_mpe*)h;
  return m == NULL ? -1 : m->net.step ? m->net.kind : MPE_CPU;
}

/* A hop slower than us (after the first few) hands the network to the CPU step for good; 0 never does. */
AI_API void ai_mpe_set_budget(void* h, int32_t us) {
  if (h != NULL) ((ai_mpe*)h)->budget_ns = us > 0 ? (int64_t)us * 1000 : 0;
}

/* One network step on the active backend; any failure or a hop over budget moves the state to the CPU step. */
static int mpe_net_step(ai_mpe* m, const float* x, float* out) {
  if (m->net.step == NULL) return m->cpu.step(m->cpu.ctx, x, out);
  int64_t t0 = mpe_now_ns();
  int ok = m->net.step(m->net.ctx, x, out);
  int64_t dt = mpe_now_ns() - t0;
  int slow = m->budget_ns > 0 && m->steps >= MPE_WARMUP && dt > m->budget_ns;
  m->steps++;
  if (ok && !slow) return 1;
  m->net.get_state(m->net.ctx, m->state);
  m->cpu.set_state(m->cpu.ctx, m->state);
  mpe_backend_close(&m->net);
  return ok || m->cpu.step(m->cpu.ctx, x, out);
}

/* bias[note * heads + head] is added to each logit; a note sounds from 0 up. */
AI_API void ai_mpe_set_calibration(void* h, const float* bias) {
  if (h != NULL && bias != NULL) memcpy(((ai_mpe*)h)->bias, bias, sizeof(float) * MPE_OUT);
}

AI_API void ai_mpe_set_heads(void* h, const int32_t* deadline_ms, const int32_t* delay, int32_t n) {
  ai_mpe* m = (ai_mpe*)h;
  if (m == NULL || n < 0) return;
  m->sel_n = n > 16 ? 16 : n;
  for (int i = 0; i < m->sel_n; i++) {
    m->sel_ms[i] = deadline_ms[i];
    m->sel_delay[i] = delay[i];
  }
}

/* Network alone on rows of features from its current state, without fallback: logits[row * 440], the wall time
   of each row's step and, when asked, the process CPU time from each row's start to the next one's. A pace above
   0 starts a row every pace_us, so a GPU sees the duty cycle it gets in use; CPU time then also counts the work
   other threads (a GL driver) do between hops. Returns the rows done before any failure. For calibration and
   parity checks. */
AI_API int32_t ai_mpe_run(void* h, const float* x, int32_t rows, float* logits, int64_t* ns, int32_t pace_us,
                          int64_t* cpu_ns) {
  ai_mpe* m = (ai_mpe*)h;
  if (m == NULL || x == NULL || logits == NULL) return 0;
  mpe_backend* b = m->net.step ? &m->net : &m->cpu;
  int64_t start = mpe_now_ns(), cpu = mpe_cpu_ns();
  for (int r = 0; r < rows; r++) {
    if (pace_us > 0) mpe_sleep_until(start + (int64_t)r * pace_us * 1000);
    int64_t t0 = mpe_now_ns();
    if (r > 0 && cpu_ns) {
      int64_t c = mpe_cpu_ns();
      cpu_ns[r - 1] = c - cpu;
      cpu = c;
    }
    if (!b->step(b->ctx, x + (size_t)r * MPE_IN, logits + (size_t)r * MPE_OUT)) return r;
    if (ns) ns[r] = mpe_now_ns() - t0;
  }
  if (rows > 0 && cpu_ns) {
    if (pace_us > 0) mpe_sleep_until(start + (int64_t)rows * pace_us * 1000);
    cpu_ns[rows - 1] = mpe_cpu_ns() - cpu;
  }
  return rows;
}

static int mpe_row(ai_mpe* m) {
  double var = 0, mean = 0;
  const float* tail = m->hist + m->hist_len - m->win[0].len;
  for (int i = 0; i < m->win[0].len; i++) mean += tail[i];
  mean /= m->win[0].len;
  for (int i = 0; i < m->win[0].len; i++) var += (tail[i] - mean) * (tail[i] - mean);
  for (int c = 0; c < 2; c++) {
    const mpe_win* w = &m->win[c];
    const float* x = m->hist + m->hist_len - w->len;
    for (int i = 0; i < w->len; i++) m->frame[i] = x[i] * w->w[i];
    ai_spec_power(w->spec, m->frame, w->len, m->power);
    int top = w->first[MPE_BANDS - 1] + w->count[MPE_BANDS - 1];
    for (int j = w->first[0]; j < top; j++) m->power[j] = sqrt(m->power[j]);
    for (int k = 0; k < MPE_BANDS; k++) {
      double a = 0;
      const double* wt = w->weight + w->at[k];
      for (int j = 0; j < w->count[k]; j++) a += wt[j] * m->power[w->first[k] + j];
      m->feat[c * MPE_BANDS + k] = (float)log1p(MPE_GAIN * a);
    }
  }
  int slot = (int)(m->rows % MPE_KEEP);
  if (!mpe_net_step(m, m->feat, m->logits + (size_t)slot * MPE_OUT)) return 0;
  m->silent[slot] = var / m->win[0].len < MPE_SILENCE;
  m->rows++;
  return 1;
}

/* A hop on a backend that runs the front-end itself; the CPU front-end takes over the way mpe_net_step hands
   over the network, with the samples the windows still need. */
static int mpe_hop_net(ai_mpe* m) {
  const float* hop = m->hist + m->hist_len - MPE_HOP;
  int slot = (int)(m->rows % MPE_KEEP), silent = 0;
  int64_t t0 = mpe_now_ns();
  int ok = m->net.step_samples(m->net.ctx, hop, m->logits + (size_t)slot * MPE_OUT, &silent);
  int64_t dt = mpe_now_ns() - t0;
  int slow = m->budget_ns > 0 && m->steps >= MPE_WARMUP && dt > m->budget_ns;
  m->steps++;
  if (ok && !slow) {
    m->silent[slot] = (uint8_t)silent;
    m->rows++;
    return 1;
  }
  m->net.get_state(m->net.ctx, m->state);
  m->cpu.set_state(m->cpu.ctx, m->state);
  m->net.history(m->net.ctx, m->hist);
  if (ok) m->net.features(m->net.ctx, m->feat);
  mpe_backend_close(&m->net);
  if (ok) {
    m->silent[slot] = (uint8_t)silent;
    m->rows++;
    return 1;
  }
  int done = mpe_row(m);
  memmove(m->hist, m->hist + MPE_HOP, sizeof(float) * (size_t)(m->hist_len - MPE_HOP));
  return done;
}

static int mpe_sample(ai_mpe* m, float v) {
  m->hist[m->hist_len - MPE_HOP + m->fill] = v;
  if (++m->fill < MPE_HOP) return 0;
  if (m->net.step_samples) {
    m->fill = 0;
    return mpe_hop_net(m);
  }
  int done = mpe_row(m);
  memmove(m->hist, m->hist + MPE_HOP, sizeof(float) * (size_t)(m->hist_len - MPE_HOP));
  m->fill = 0;
  return done;
}

/* Returns the rows completed by these samples. */
AI_API int32_t ai_mpe_push(void* h, const float* x, int32_t n) {
  ai_mpe* m = (ai_mpe*)h;
  if (m == NULL || x == NULL || n <= 0) return 0;
  int rows = 0;
  if (m->kernel == NULL) {
    for (int i = 0; i < n; i++) rows += mpe_sample(m, x[i]);
    return rows;
  }
  int taps = 2 * m->half;
  while (n > 0) {
    int take = m->in_cap - m->in_len;
    if (take > n) take = n;
    memcpy(m->in + m->in_len, x, sizeof(float) * (size_t)take);
    m->in_len += take;
    x += take;
    n -= take;
    for (;;) {
      int base = (int)floor(m->pos) - (m->half - 1);
      if (base + taps > m->in_len) break;
      double frac = (m->pos - floor(m->pos)) * MPE_PHASES;
      int p = (int)frac;
      float f = (float)(frac - p), acc = 0;
      const float* k0 = m->kernel + (size_t)p * (size_t)taps;
      const float* k1 = k0 + taps;
      const float* s = m->in + base;
      for (int i = 0; i < taps; i++) acc += s[i] * (k0[i] + f * (k1[i] - k0[i]));
      rows += mpe_sample(m, acc);
      m->pos += m->step;
    }
    int drop = (int)floor(m->pos) - (m->half - 1);
    if (drop > m->in_len) drop = m->in_len;
    if (drop > 0) {
      memmove(m->in, m->in + drop, sizeof(float) * (size_t)(m->in_len - drop));
      m->in_len -= drop;
      m->pos -= drop;
    }
  }
  return rows;
}

AI_API int64_t ai_mpe_rows(void* h) { return h ? ((ai_mpe*)h)->rows : 0; }

/* First input sample past row's analysis windows. */
AI_API int64_t ai_mpe_row_end(void* h, int64_t row) {
  ai_mpe* m = (ai_mpe*)h;
  if (m == NULL) return 0;
  return (int64_t)ceil((double)(row + 1) * MPE_HOP * m->step) + (m->kernel ? m->half : 0);
}

/* Margins (logit plus bias, a note sounds from 0 up) of row as the head with this delay in rows gives
   them, known once row + delay is in. Returns 0 when that is not kept or not there yet. */
AI_API int32_t ai_mpe_read_row(void* h, int64_t row, int32_t delay, float* out) {
  ai_mpe* m = (ai_mpe*)h;
  if (m == NULL || out == NULL || row < 0) return 0;
  int head = -1;
  for (int i = 0; i < MPE_HEADS; i++)
    if (m->delays[i] == delay) head = i;
  int64_t at = row + delay;
  if (head < 0 || at >= m->rows || at < m->rows - MPE_KEEP || row < m->rows - MPE_KEEP) return 0;
  const float* l = m->logits + (size_t)(at % MPE_KEEP) * MPE_OUT;
  int silent = m->silent[row % MPE_KEEP];
  for (int p = 0; p < MPE_NOTES; p++)
    out[p] = silent ? -100.0f : l[p * MPE_HEADS + head] + m->bias[p * MPE_HEADS + head];
  return 1;
}

/* Margins of the newest row whose answer a deadline of deadline_ms allows, from the head selected for
   it. Returns that row, or -1. */
AI_API int64_t ai_mpe_read(void* h, int32_t deadline_ms, float* out) {
  ai_mpe* m = (ai_mpe*)h;
  if (m == NULL) return -1;
  int delay = 0, best = -1;
  for (int i = 0; i < m->sel_n; i++)
    if (m->sel_ms[i] <= deadline_ms && m->sel_ms[i] > best) {
      best = m->sel_ms[i];
      delay = m->sel_delay[i];
    }
  int64_t row = m->rows - 1 - delay;
  return ai_mpe_read_row(h, row, delay, out) ? row : -1;
}

/* Features of the newest row: MPE_BANDS of the short window, then of the long one. */
AI_API int32_t ai_mpe_features(void* h, float* out) {
  ai_mpe* m = (ai_mpe*)h;
  if (m == NULL || out == NULL || m->rows == 0) return 0;
  if (m->net.step_samples) m->net.features(m->net.ctx, m->feat);
  memcpy(out, m->feat, sizeof(m->feat));
  return 2 * MPE_BANDS;
}

/* What the device is, for keying a stored backend choice: model and, on Android, the build fingerprint (it
   changes with every OS update). */
AI_API int32_t ai_mpe_device(char* out, int32_t cap) {
  if (out == NULL || cap <= 0) return 0;
  char text[512] = "";
#if defined(__ANDROID__)
  char a[PROP_VALUE_MAX] = "", b[PROP_VALUE_MAX] = "", c[PROP_VALUE_MAX] = "";
  __system_property_get("ro.product.manufacturer", a);
  __system_property_get("ro.product.model", b);
  __system_property_get("ro.build.fingerprint", c);
  snprintf(text, sizeof(text), "%s %s %s", a, b, c);
#elif defined(__APPLE__)
  size_t n = sizeof(text) - 1;
#if TARGET_OS_IPHONE
  if (sysctlbyname("hw.machine", text, &n, NULL, 0) != 0) text[0] = 0;
#else
  if (sysctlbyname("hw.model", text, &n, NULL, 0) != 0) text[0] = 0;
#endif
#elif defined(__linux__)
  FILE* f = fopen("/proc/cpuinfo", "r");
  char line[256];
  while (f && fgets(line, sizeof(line), f))
    if (strncmp(line, "model name", 10) == 0 || strncmp(line, "Hardware", 8) == 0) {
      char* v = strchr(line, ':');
      snprintf(text, sizeof(text), "%s", v ? v + 2 : line);
      text[strcspn(text, "\n")] = 0;
      break;
    }
  if (f) fclose(f);
#elif defined(_WIN32)
  const char* id = getenv("PROCESSOR_IDENTIFIER");
  snprintf(text, sizeof(text), "%s", id ? id : "");
#endif
  int len = (int)strlen(text);
  if (len >= cap) len = cap - 1;
  memcpy(out, text, (size_t)len);
  out[len] = 0;
  return len;
}

#if !defined(__APPLE__)
int mpe_coreml_supported(void) { return 0; }
int mpe_coreml_open(mpe_backend* b, const void* model, size_t size) {
  (void)b;
  (void)model;
  (void)size;
  return 0;
}
#endif

#if !defined(MPE_WITH_GLES)
int mpe_gles_supported(void) { return 0; }
int mpe_gles_open(mpe_backend* b, const void* weights, size_t size, const mpe_window* win) {
  (void)b;
  (void)weights;
  (void)size;
  (void)win;
  return 0;
}
#endif

#if !defined(__ANDROID__)
int mpe_litert_supported(int kind) {
  (void)kind;
  return 0;
}
int mpe_litert_open(mpe_backend* b, int kind, const void* model, size_t size, const void* weights, size_t wsize) {
  (void)b;
  (void)kind;
  (void)model;
  (void)size;
  (void)weights;
  (void)wsize;
  return 0;
}
#endif
