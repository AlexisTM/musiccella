#include "pluck.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>

#define PL_VOICES 16
#define PL_LINE 4096
#define PL_MASK (PL_LINE - 1)
#define PL_BODIES 3
#define PL_STYLES 3
#define PL_CHANNELS 16
#define PL_TWO_PI 6.28318530717958647692

typedef struct pl_pol {
  float buf[PL_LINE];
  int m;
  float a;
  float up, vp;
  float v1, v2;
  float b0, b1;
  float mix;
} pl_pol;

// What changes between a steel-string acoustic, a nylon classical and a clean electric.
typedef struct pl_style {
  float t60_low_mul, t60_high_mul;
  float loss_fh;
  float fc_base, fc_vel;
  float beta_min, beta_span;
  float pick_depth;
  float detune_cents;
  float gain;
  int pickup;
} pl_style;

static const pl_style styles[PL_STYLES] = {
    {1.0f, 1.0f, 5000.0f, 900.0f, 9000.0f, 0.11f, 0.06f, 0.85f, 0.9f, 1.0f, 0},
    {0.85f, 0.9f, 5000.0f, 1100.0f, 8500.0f, 0.12f, 0.07f, 0.75f, 0.5f, 1.2f, 0},
    {1.6f, 1.5f, 6000.0f, 1400.0f, 7000.0f, 0.09f, 0.03f, 0.9f, 0.6f, 1.8f, 1},
};

typedef struct pl_voice {
  int active;
  int channel;
  int pitch;
  int style;
  int pickup_d;
  float res_b0, res_a1, res_a2, res_y1, res_y2;
  int released;
  int held;
  int w;
  pl_pol pol[2];
  float pan_l, pan_r;

  const float* exc;
  int exc_len;
  int exc_pos;
  int pick;
  float pick_depth;
  float lp_a, lp_s;
  float exc_gain;

  float damp;
  float damp_target;
  float release_mul;
  float kill_mul;
  int period;
  int restrike_left;
  float restrike_mul;
  float env;
  int age;
} pl_voice;

struct ai_pluck {
  int sample_rate;
  float* body[PL_STYLES][PL_BODIES];
  int body_len;
  int next_body;
  uint32_t rng;
  int sustain[PL_CHANNELS];
  float damp_k;
  float env_decay;
  float dc_x[2], dc_y[2];
  pl_voice voices[PL_VOICES];
};

static float rnd(uint32_t* s) {
  *s = *s * 1664525u + 1013904223u;
  return (float)((*s >> 8) & 0xFFFFFF) / 16777216.0f;
}

// Body tap response fed into the string, so the body comes for free (commuted synthesis).
static void make_body(float* t, int n, int rate, uint32_t seed, float jitter, int style) {
  static const float modes[][3] = {
      {101, 0.065f, 1.00f}, {204, 0.050f, 0.85f}, {238, 0.040f, 0.45f}, {387, 0.032f, 0.50f},
      {468, 0.028f, 0.32f}, {556, 0.024f, 0.36f}, {690, 0.020f, 0.26f}, {860, 0.017f, 0.24f},
      {1060, 0.014f, 0.21f}, {1320, 0.011f, 0.17f}, {1650, 0.009f, 0.15f}, {2080, 0.007f, 0.13f},
      {2650, 0.0055f, 0.11f}, {3350, 0.0045f, 0.09f}, {4300, 0.0035f, 0.07f}, {5600, 0.0025f, 0.05f},
  };
  const int count = (int)(sizeof(modes) / sizeof(modes[0]));
  uint32_t s = seed;
  float freq[32], amp[32], tau[32];
  // Nylon: a lighter, lower classical top whose upper modes are soft; electric: a solid body, no air.
  const float fscale = style == 1 ? 0.93f : 1.0f;
  for (int i = 0; i < count; i++) {
    freq[i] = modes[i][0] * fscale * (1.0f + jitter * (rnd(&s) - 0.5f));
    tau[i] = modes[i][1] * (style == 1 ? 1.15f : 1.0f);
    amp[i] = modes[i][2] * (style == 1 && i > 5 ? 0.8f : 1.0f);
  }
  const float noise = style == 2 ? 0.9f : (style == 1 ? 1.15f : 1.3f);
  const float noise_tau = style == 1 ? 0.002f : 0.0015f;
  float peak = 0;
  for (int k = 0; k < n; k++) {
    double time = (double)k / rate;
    double v = 0;
    if (style != 2) {
      for (int i = 0; i < count; i++) {
        if (freq[i] > 0.45f * rate) continue;
        v += amp[i] * exp(-time / tau[i]) * sin(PL_TWO_PI * freq[i] * time);
      }
    }
    v += noise * (rnd(&s) * 2.0 - 1.0) * exp(-time / noise_tau);
    t[k] = (float)v;
    if (fabs(v) > peak) peak = (float)fabs(v);
  }
  for (int k = 0; k < n; k++) t[k] *= 0.16f / peak;
  const float click = style == 1 ? 0.9f : 1.0f;
  t[0] += 0.45f * click;
  t[1] += 0.3f * click;
  t[2] += 0.12f * click;
  // No DC into the loop: the strings would hold it for seconds.
  double mean = 0;
  for (int k = 0; k < n; k++) mean += t[k];
  mean /= n;
  for (int k = 0; k < n; k++) t[k] -= (float)mean;
}

ai_pluck* ai_pluck_create(int32_t sample_rate) {
  if (sample_rate <= 0) return NULL;
  ai_pluck* p = (ai_pluck*)calloc(1, sizeof(ai_pluck));
  if (p == NULL) return NULL;
  p->sample_rate = sample_rate;
  p->body_len = (int)(0.14 * sample_rate);
  for (int st = 0; st < PL_STYLES; st++) {
    for (int i = 0; i < PL_BODIES; i++) {
      p->body[st][i] = (float*)calloc((size_t)p->body_len, sizeof(float));
      if (p->body[st][i] == NULL) {
        ai_pluck_destroy(p);
        return NULL;
      }
      make_body(p->body[st][i], p->body_len, sample_rate, 0x9E3779B9u * (uint32_t)(i + 1 + st * 7), 0.05f, st);
    }
  }
  p->rng = 0x12345678u;
  p->damp_k = (float)(1.0 - exp(-1.0 / (0.004 * sample_rate)));
  p->env_decay = (float)exp(-1.0 / (0.05 * sample_rate));
  return p;
}

void ai_pluck_destroy(ai_pluck* p) {
  if (p == NULL) return;
  for (int st = 0; st < PL_STYLES; st++) {
    for (int i = 0; i < PL_BODIES; i++) free(p->body[st][i]);
  }
  free(p);
}

static double lerp_log(double p, const double (*pts)[2], int n) {
  if (p <= pts[0][0]) return pts[0][1];
  for (int i = 1; i < n; i++) {
    if (p <= pts[i][0]) {
      double t = (p - pts[i - 1][0]) / (pts[i][0] - pts[i - 1][0]);
      return exp(log(pts[i - 1][1]) * (1 - t) + log(pts[i][1]) * t);
    }
  }
  return pts[n - 1][1];
}

// Decay at the fundamental: open low strings ring for seconds, high frets die sooner.
static double t60_low(double pitch) {
  static const double pts[][2] = {{36, 12.0}, {40, 11.0}, {52, 7.5}, {64, 4.8}, {76, 2.8}, {88, 1.6}, {100, 1.0}};
  return lerp_log(pitch, pts, 7);
}

static double t60_high(double pitch) {
  static const double pts[][2] = {{40, 0.50}, {64, 0.36}, {88, 0.26}};
  return lerp_log(pitch, pts, 3);
}

// Level so a mid-velocity note sounds about as loud anywhere on the neck.
static double level(double pitch) {
  static const double pts[][2] = {{36, 2.8},  {40, 2.73}, {45, 2.48}, {52, 3.79}, {59, 3.07},
                                  {64, 3.22}, {69, 3.15}, {76, 2.49}, {88, 2.35}, {100, 2.3}};
  return lerp_log(pitch, pts, 10);
}

static void tune_pol(pl_pol* pol, int rate, double f0, double t_low, double t_high, double fh) {
  double period = rate / f0;
  double d = period - 1.0;
  if (d < 2.0) d = 2.0;
  if (d > PL_LINE - 4) d = PL_LINE - 4;
  int m = (int)floor(d - 0.5);
  double frac = d - m;
  pol->m = m;
  pol->a = (float)((1.0 - frac) / (1.0 + frac));
  double g0 = pow(10.0, -3.0 / (t_low * f0));
  double gh = pow(10.0, -3.0 / (t_high * f0));
  if (fh < 3 * f0) fh = 3 * f0;
  if (fh > 0.45 * rate) fh = 0.45 * rate;
  double c0 = cos(PL_TWO_PI * f0 / rate), ch, b0, b1;
  // A corner too close to f0 overshoots at Nyquist and the loop would grow; move it up until it can't.
  for (;;) {
    ch = cos(PL_TWO_PI * fh / rate);
    b0 = (g0 - gh) / (2.0 * (c0 - ch));
    b1 = g0 - 2.0 * b0 * c0;
    if (fabs(b1 - 2.0 * b0) < 0.98 || fh >= 0.45 * rate) break;
    fh *= 1.15;
    if (fh > 0.45 * rate) fh = 0.45 * rate;
  }
  double dc = b1 + 2.0 * b0;
  if (dc > 0.99995) {
    b0 *= 0.99995 / dc;
    b1 *= 0.99995 / dc;
  }
  pol->b0 = (float)b0;
  pol->b1 = (float)b1;
}

static void excite(ai_pluck* p, pl_voice* v, int velocity) {
  int rate = p->sample_rate;
  double vel = velocity / 127.0;
  double f0 = 440.0 * pow(2.0, (v->pitch - 69) / 12.0);
  const pl_style* st = &styles[v->style];
  v->exc = p->body[v->style][p->next_body];
  p->next_body = (p->next_body + 1) % PL_BODIES;
  v->exc_len = p->body_len;
  v->exc_pos = 0;
  double beta = st->beta_min + st->beta_span * rnd(&p->rng);
  v->pick = (int)(beta * rate / f0 + 0.5);
  if (v->pick < 1) v->pick = 1;
  v->pick_depth = st->pick_depth;
  double fc = st->fc_base + st->fc_vel * vel * vel;
  if (fc > 0.4 * rate) fc = 0.4 * rate;
  v->lp_a = (float)(1.0 - exp(-PL_TWO_PI * fc / rate));
  double g = st->gain;
  if (v->style == 1) {
    // Nylon basses bloom and its trebles are thin; even them out across the neck.
    static const double pts[][2] = {{40, 0.55}, {52, 0.55}, {64, 0.85}, {76, 1.8}, {88, 1.8}};
    g *= lerp_log(v->pitch, pts, 5);
  }
  if (st->pickup) {
    // A pickup hears less of the low strings than an acoustic body radiates.
    static const double pts[][2] = {{40, 1.8}, {52, 1.0}, {64, 1.0}, {76, 0.95}, {88, 0.8}};
    g *= lerp_log(v->pitch, pts, 5);
  }
  v->exc_gain = (float)(0.44 * g * pow(vel, 1.5) * level(v->pitch));
}

static void start_voice(ai_pluck* p, pl_voice* v, int channel, int pitch, int velocity, int style) {
  int rate = p->sample_rate;
  double f0 = 440.0 * pow(2.0, (pitch - 69) / 12.0);
  memset(v, 0, sizeof(pl_voice));
  v->active = 1;
  v->channel = channel;
  v->pitch = pitch;
  v->style = style;
  const pl_style* st = &styles[style];
  double lo = t60_low(pitch) * st->t60_low_mul, hi = t60_high(pitch) * st->t60_high_mul;
  tune_pol(&v->pol[0], rate, f0, lo, hi, st->loss_fh);
  tune_pol(&v->pol[1], rate, f0 * pow(2.0, st->detune_cents / 1200.0), lo * 1.7, hi * 1.3, st->loss_fh);
  if (st->pickup) {
    // Pickup under the string a fifth of the way along: a comb on the output, then a single-coil peak.
    v->pickup_d = (int)(0.2 * rate / f0 + 0.5);
    if (v->pickup_d < 1) v->pickup_d = 1;
    double fr = 3200.0, q = 1.6;
    if (fr > 0.4 * rate) fr = 0.4 * rate;
    double w0 = PL_TWO_PI * fr / rate, alpha = sin(w0) / (2 * q), a0 = 1 + alpha;
    v->res_a1 = (float)(-2 * cos(w0) / a0);
    v->res_a2 = (float)((1 - alpha) / a0);
    v->res_b0 = (float)((1 - cos(w0)) / a0);
  }
  v->pol[0].mix = 0.62f;
  v->pol[1].mix = 0.38f;
  double pos = (pitch - 62) / 48.0;
  if (pos < -0.5) pos = -0.5;
  if (pos > 0.5) pos = 0.5;
  double angle = (pos * 0.6 + 1.0) * PL_TWO_PI / 8.0;
  v->pan_l = (float)(cos(angle) * 1.41421356);
  v->pan_r = (float)(sin(angle) * 1.41421356);
  v->damp = 1.0f;
  v->damp_target = 1.0f;
  // The loop gain applies once per trip round the string, so decays are set per period.
  v->period = (int)(rate / f0 + 0.5);
  v->release_mul = (float)pow(10.0, -3.0 / (0.14 * f0));
  v->kill_mul = (float)pow(10.0, -3.0 / (0.006 * f0));
  excite(p, v, velocity);
}

void ai_pluck_note_on(ai_pluck* p, int channel, int pitch, int velocity, int style) {
  if (p == NULL) return;
  if (velocity <= 0) {
    ai_pluck_note_off(p, channel, pitch);
    return;
  }
  if (pitch < 12 || pitch > 120) return;
  if (style < 0 || style >= PL_STYLES) style = 0;
  for (int i = 0; i < PL_VOICES; i++) {
    pl_voice* v = &p->voices[i];
    if (v->active && v->channel == channel && v->pitch == pitch && v->style == style && v->damp_target > 0.9f) {
      // The pick stops the string before plucking it again.
      int window = (int)(0.004 * p->sample_rate);
      if (window < v->period * 3 / 2) window = v->period * 3 / 2;
      v->restrike_left = window;
      v->restrike_mul = (float)pow(0.2, (double)v->period / window);
      v->released = 0;
      v->held = 0;
      v->damp_target = 1.0f;
      v->age = 0;
      excite(p, v, velocity);
      return;
    }
  }
  pl_voice* pick = NULL;
  for (int i = 0; i < PL_VOICES && pick == NULL; i++) {
    if (!p->voices[i].active) pick = &p->voices[i];
  }
  if (pick == NULL) {
    float quiet = 1e30f;
    for (int i = 0; i < PL_VOICES; i++) {
      float e = p->voices[i].env * (p->voices[i].released ? 0.25f : 1.0f);
      if (e < quiet) {
        quiet = e;
        pick = &p->voices[i];
      }
    }
  }
  start_voice(p, pick, channel, pitch, velocity, style);
}

static void release(pl_voice* v) {
  v->released = 1;
  v->held = 0;
  if (v->damp_target > v->release_mul) v->damp_target = v->release_mul;
}

void ai_pluck_note_off(ai_pluck* p, int channel, int pitch) {
  if (p == NULL) return;
  for (int i = 0; i < PL_VOICES; i++) {
    pl_voice* v = &p->voices[i];
    if (!v->active || v->released || v->channel != channel || v->pitch != pitch) continue;
    if (p->sustain[channel & (PL_CHANNELS - 1)]) {
      v->held = 1;
    } else {
      release(v);
    }
  }
}

void ai_pluck_sustain(ai_pluck* p, int channel, int down) {
  if (p == NULL) return;
  int ch = channel & (PL_CHANNELS - 1);
  p->sustain[ch] = down;
  if (down) return;
  for (int i = 0; i < PL_VOICES; i++) {
    pl_voice* v = &p->voices[i];
    if (v->active && v->held && v->channel == channel) release(v);
  }
}

void ai_pluck_channel_off(ai_pluck* p, int channel) {
  if (p == NULL) return;
  for (int i = 0; i < PL_VOICES; i++) {
    pl_voice* v = &p->voices[i];
    if (v->active && v->channel == channel) release(v);
  }
}

void ai_pluck_all_off(ai_pluck* p) {
  if (p == NULL) return;
  memset(p->sustain, 0, sizeof(p->sustain));
  for (int i = 0; i < PL_VOICES; i++) {
    pl_voice* v = &p->voices[i];
    if (!v->active) continue;
    v->released = 1;
    v->held = 0;
    v->damp_target = v->kill_mul;
    v->exc_pos = v->exc_len;
  }
}

int ai_pluck_active(const ai_pluck* p) {
  if (p == NULL) return 0;
  int n = 0;
  for (int i = 0; i < PL_VOICES; i++) n += p->voices[i].active;
  return n;
}

// Leaves the body of the sound alone and rounds off strum attacks that would clip.
static float soft_clip(float x) {
  const float knee = 0.6f;
  float a = fabsf(x);
  if (a <= knee) return x;
  float y = knee + (1.0f - knee) * tanhf((a - knee) / (1.0f - knee));
  return x < 0 ? -y : y;
}

static void render_voice(ai_pluck* p, pl_voice* v, float* out, uint32_t n) {
  pl_pol* a = &v->pol[0];
  pl_pol* b = &v->pol[1];
  const float k = p->damp_k;
  const float env_decay = p->env_decay;
  for (uint32_t i = 0; i < n; i++) {
    float x = 1e-20f;
    if (v->exc_pos < v->exc_len) {
      int e = v->exc_pos;
      float raw = v->exc[e];
      if (e >= v->pick) raw -= v->pick_depth * v->exc[e - v->pick];
      v->lp_s += v->lp_a * (raw - v->lp_s);
      x += v->lp_s * v->exc_gain;
      v->exc_pos++;
    }
    v->damp += (v->damp_target - v->damp) * k;
    float g = v->damp;
    if (v->restrike_left > 0) {
      g *= v->restrike_mul;
      v->restrike_left--;
    }
    int w = v->w;

    float u = a->buf[(w - a->m) & PL_MASK];
    float ap = a->a * u + a->up - a->a * a->vp;
    a->up = u;
    a->vp = ap;
    float f = a->b0 * (ap + a->v2) + a->b1 * a->v1;
    a->v2 = a->v1;
    a->v1 = ap;
    float ya = x + f * g;
    a->buf[w & PL_MASK] = ya;

    u = b->buf[(w - b->m) & PL_MASK];
    ap = b->a * u + b->up - b->a * b->vp;
    b->up = u;
    b->vp = ap;
    f = b->b0 * (ap + b->v2) + b->b1 * b->v1;
    b->v2 = b->v1;
    b->v1 = ap;
    float yb = x + f * g;
    b->buf[w & PL_MASK] = yb;

    v->w = w + 1;
    float sa = ya * a->mix, sb = yb * b->mix;
    if (v->pickup_d) {
      int d = v->pickup_d;
      sa -= 0.8f * a->buf[(w - d) & PL_MASK] * a->mix;
      sb -= 0.8f * b->buf[(w - d) & PL_MASK] * b->mix;
      float in = sa + sb;
      float r = v->res_b0 * in - v->res_a1 * v->res_y1 - v->res_a2 * v->res_y2;
      v->res_y2 = v->res_y1;
      v->res_y1 = r;
      // A little amp warmth: soft saturation, level-neutral for small signals.
      float sat = r * 1.6f / (1.0f + 0.9f * fabsf(r * 1.6f));
      sa = 0.5f * sat;
      sb = sa;
    }
    out[2 * i] += (sa * 1.2f + sb * 0.8f) * v->pan_l;
    out[2 * i + 1] += (sa * 0.8f + sb * 1.2f) * v->pan_r;
    float mag = fabsf(sa + sb);
    v->env = mag > v->env ? mag : v->env * env_decay;
  }
  v->age += (int)n;
  if (v->exc_pos >= v->exc_len && v->age > p->sample_rate / 20 && v->env < 2e-5f) v->active = 0;
}

void ai_pluck_render(ai_pluck* p, float* out, uint32_t n) {
  if (p == NULL || n == 0) return;
  int any = 0;
  for (int i = 0; i < PL_VOICES; i++) any |= p->voices[i].active;
  if (!any && fabsf(p->dc_y[0]) < 1e-9f && fabsf(p->dc_y[1]) < 1e-9f) return;
  // Voices add into a scratch block so the DC blocker sees only the strings.
  float scratch[512];
  uint32_t done = 0;
  while (done < n) {
    uint32_t m = n - done > 256 ? 256 : n - done;
    memset(scratch, 0, sizeof(float) * 2 * m);
    for (int i = 0; i < PL_VOICES; i++) {
      if (p->voices[i].active) render_voice(p, &p->voices[i], scratch, m);
    }
    for (uint32_t j = 0; j < m; j++) {
      for (int c = 0; c < 2; c++) {
        float xin = scratch[2 * j + c];
        float y = xin - p->dc_x[c] + 0.9995f * p->dc_y[c];
        p->dc_x[c] = xin;
        p->dc_y[c] = fabsf(y) < 1e-15f ? 0.0f : y;
        out[2 * (done + j) + c] += soft_clip(y);
      }
    }
    done += m;
  }
}
