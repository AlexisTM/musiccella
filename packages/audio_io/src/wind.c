#include "wind.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>

#define WD_VOICES 16
#define WD_HARM 8
#define WD_TABLE 4096
#define WD_TWO_PI 6.28318530717958647692

typedef struct wd_biquad {
  float b0, b2, a1, a2;
  float x1, x2, y1, y2;
} wd_biquad;

typedef struct wd_voice {
  int active;
  int channel;
  int pitch;
  int style;
  int released;
  int age;
  int since_release;
  int slur_from;
  double phase;
  double freq;
  double target;
  float level;
  float level_target;
  float bright;
  float fund_env;
  float upper_env;
  float overshoot;
  float scoop;
  float chiff;
  float rel;
  float rel_mul;
  float wander;
  float flutter;
  float env;
  wd_biquad core;
  wd_biquad chiff_bp;
} wd_voice;

struct ai_wind {
  int sample_rate;
  uint32_t rng;
  float table[WD_TABLE + 1];
  float hp_x[1], hp_y[1], lp_y[1];
  float k_fund[2], k_upper, k_over, k_scoop, k_chiff, k_glide, k_level, k_rel, k_kill, k_wander, k_flutter;
  float hp_a, lp_a;
  float wander_scale, flutter_scale;
  wd_voice voices[WD_VOICES];
};

// Harmonic levels against the fundamental. Wood is dark, soft and breathy; plastic bright and edgy with a
// crisp chiff. Closer than about 15 dB on the 2nd and 3rd harmonics, a phone speaker makes them one sound.
static const float harm[2][WD_HARM] = {
    {1.0f, 0.06f, 0.065f, 0.015f, 0.018f, 0.005f, 0.005f, 0.002f},
    {1.0f, 0.42f, 0.48f, 0.20f, 0.22f, 0.11f, 0.09f, 0.05f},
};
static const float hiss_level[2] = {0.018f, 0.012f};
static const float core_level[2] = {0.040f, 0.030f};
static const float chiff_level[2] = {0.20f, 0.50f};
static const float attack_s[2] = {0.045f, 0.015f};

static float rnd(uint32_t* s) {
  *s = *s * 1664525u + 1013904223u;
  return (float)((*s >> 8) & 0xFFFFFF) / 8388608.0f - 1.0f;
}

static float coef(int rate, double seconds) { return (float)(1.0 - exp(-1.0 / (seconds * rate))); }

static void bandpass(wd_biquad* b, int rate, double f, double q) {
  if (f > 0.45 * rate) f = 0.45 * rate;
  double w0 = WD_TWO_PI * f / rate, alpha = sin(w0) / (2 * q), a0 = 1 + alpha;
  b->b0 = (float)(alpha / a0);
  b->b2 = (float)(-alpha / a0);
  b->a1 = (float)(-2 * cos(w0) / a0);
  b->a2 = (float)((1 - alpha) / a0);
}

static float run(wd_biquad* b, float x) {
  float y = b->b0 * x + b->b2 * b->x2 - b->a1 * b->y1 - b->a2 * b->y2;
  b->x2 = b->x1;
  b->x1 = x;
  b->y2 = b->y1;
  b->y1 = fabsf(y) < 1e-20f ? 0.0f : y;
  return y;
}

ai_wind* ai_wind_create(int32_t sample_rate) {
  if (sample_rate <= 0) return NULL;
  ai_wind* w = (ai_wind*)calloc(1, sizeof(ai_wind));
  if (w == NULL) return NULL;
  int r = sample_rate;
  w->sample_rate = r;
  w->rng = 0x2468ACE1u;
  for (int i = 0; i <= WD_TABLE; i++) w->table[i] = (float)sin(WD_TWO_PI * i / WD_TABLE);
  w->k_fund[0] = coef(r, attack_s[0]);
  w->k_fund[1] = coef(r, attack_s[1]);
  w->k_upper = coef(r, 0.006);
  w->k_over = (float)exp(-1.0 / (0.035 * r));
  w->k_scoop = (float)exp(-1.0 / (0.020 * r));
  w->k_chiff = (float)exp(-1.0 / (0.022 * r));
  w->k_glide = coef(r, 0.008);
  w->k_level = coef(r, 0.010);
  w->k_rel = (float)exp(-1.0 / (0.015 * r));
  w->k_kill = (float)exp(-1.0 / (0.002 * r));
  w->k_wander = coef(r, 1.0 / (WD_TWO_PI * 3.0));
  w->k_flutter = coef(r, 1.0 / (WD_TWO_PI * 12.0));
  // Low-passed white noise shrinks with the cutoff; scale it back to about unit spread.
  w->wander_scale = 1.0f / sqrtf(w->k_wander / 2.0f);
  w->flutter_scale = 1.0f / sqrtf(w->k_flutter / 2.0f);
  w->hp_a = (float)exp(-WD_TWO_PI * 1500.0 / r);
  w->lp_a = coef(r, 1.0 / (WD_TWO_PI * 7000.0));
  return w;
}

void ai_wind_destroy(ai_wind* w) { free(w); }

static double hz(int pitch, int velocity) {
  // Players blow a touch sharp when they push; level with a firm note at 100.
  double cents = 8.0 * (velocity - 100) / 127.0;
  return 440.0 * pow(2.0, (pitch - 69 + cents / 100.0) / 12.0);
}

static float level_of(int velocity) {
  double v = velocity / 127.0;
  return (float)(0.12 * (0.35 + 0.65 * pow(v, 1.2)));
}

static void filters(ai_wind* w, wd_voice* v) {
  bandpass(&v->core, w->sample_rate, v->target, 9.0);
  bandpass(&v->chiff_bp, w->sample_rate, v->target * 3.0, 2.0);
}

static void slur(ai_wind* w, wd_voice* v, int pitch, int velocity) {
  v->pitch = pitch;
  v->target = hz(pitch, velocity);
  v->level_target = level_of(velocity);
  v->chiff += 0.08f;
  filters(w, v);
}

void ai_wind_note_on(ai_wind* w, int channel, int pitch, int velocity, int style) {
  if (w == NULL) return;
  if (velocity <= 0) {
    ai_wind_note_off(w, channel, pitch);
    return;
  }
  if (pitch < 12 || pitch > 120) return;
  if (style < 0 || style > 1) style = 0;
  // A slur: the line's previous note ends where this one starts, so the fingers move and the air keeps going.
  const int sounded = w->sample_rate * 3 / 100;
  int held = -1, count = 0, ended = -1;
  for (int i = 0; i < WD_VOICES; i++) {
    wd_voice* o = &w->voices[i];
    if (!o->active || o->channel != channel || o->style != style) continue;
    if (!o->released) {
      held = i;
      count++;
    } else if (o->since_release <= w->sample_rate / 200 && o->age > sounded &&
               (ended < 0 || o->since_release < w->voices[ended].since_release)) {
      ended = i;
    }
  }
  if (count == 0 && ended >= 0) {
    wd_voice* o = &w->voices[ended];
    o->released = 0;
    o->rel_mul = 1.0f;
    slur(w, o, pitch, velocity);
    return;
  }
  wd_voice* v = NULL;
  for (int i = 0; i < WD_VOICES && v == NULL; i++) {
    if (!w->voices[i].active) v = &w->voices[i];
  }
  if (v == NULL) {
    float quiet = 1e30f;
    for (int i = 0; i < WD_VOICES; i++) {
      float e = w->voices[i].env * (w->voices[i].released ? 0.25f : 1.0f);
      if (e < quiet) {
        quiet = e;
        v = &w->voices[i];
      }
    }
  }
  memset(v, 0, sizeof(wd_voice));
  v->active = 1;
  v->channel = channel;
  v->pitch = pitch;
  v->style = style;
  v->target = hz(pitch, velocity);
  v->freq = v->target;
  v->level = v->level_target = level_of(velocity);
  double b = 1.2 - (pitch - 72) / 30.0;
  v->bright = (float)(b < 0.4 ? 0.4 : (b > 1.2 ? 1.2 : b)) * (float)(0.6 + 0.6 * velocity / 127.0);
  v->overshoot = 1.5f;
  v->scoop = -14.0f;
  v->chiff = chiff_level[style];
  v->rel = 1.0f;
  v->rel_mul = 1.0f;
  // Becomes a slur if the held note ends at this same frame, before this voice renders.
  v->slur_from = (count == 1 && w->voices[held].age > sounded) ? held : -1;
  filters(w, v);
}

void ai_wind_note_off(ai_wind* w, int channel, int pitch) {
  if (w == NULL) return;
  for (int i = 0; i < WD_VOICES; i++) {
    wd_voice* v = &w->voices[i];
    if (!v->active || v->released || v->channel != channel || v->pitch != pitch) continue;
    for (int k = 0; k < WD_VOICES; k++) {
      wd_voice* next = &w->voices[k];
      if (k == i || !next->active || next->slur_from != i || next->age != 0) continue;
      next->active = 0;
      v->level_target = next->level_target;
      v->pitch = next->pitch;
      v->target = next->target;
      v->chiff += 0.08f;
      filters(w, v);
      return;
    }
    v->released = 1;
    v->since_release = 0;
    v->rel_mul = w->k_rel;
  }
}

void ai_wind_channel_off(ai_wind* w, int channel) {
  if (w == NULL) return;
  for (int i = 0; i < WD_VOICES; i++) {
    wd_voice* v = &w->voices[i];
    if (v->active && v->channel == channel && !v->released) {
      v->released = 1;
      v->rel_mul = w->k_rel;
      v->since_release = 1 << 28;
    }
  }
}

void ai_wind_all_off(ai_wind* w) {
  if (w == NULL) return;
  for (int i = 0; i < WD_VOICES; i++) {
    wd_voice* v = &w->voices[i];
    if (!v->active) continue;
    v->released = 1;
    v->rel_mul = w->k_kill;
    v->since_release = 1 << 28;
    v->chiff = 0;
  }
}

int ai_wind_active(const ai_wind* w) {
  if (w == NULL) return 0;
  int n = 0;
  for (int i = 0; i < WD_VOICES; i++) n += w->voices[i].active;
  return n;
}

static float sine(const ai_wind* w, double phase) {
  double x = (phase - floor(phase)) * WD_TABLE;
  int i = (int)x;
  float f = (float)(x - i);
  return w->table[i] + f * (w->table[i + 1] - w->table[i]);
}

static void render_voice(ai_wind* w, wd_voice* v, float* out, uint32_t n) {
  const int rate = w->sample_rate;
  const float* h = harm[v->style];
  const float kf = w->k_fund[v->style];
  int top = WD_HARM;
  while (top > 1 && top * v->target > 0.45 * rate) top--;
  for (uint32_t i = 0; i < n; i++) {
    float white = rnd(&w->rng);
    v->wander += (rnd(&w->rng) - v->wander) * w->k_wander;
    v->flutter += (rnd(&w->rng) - v->flutter) * w->k_flutter;
    v->freq += (v->target - v->freq) * w->k_glide;
    v->level += (v->level_target - v->level) * w->k_level;
    double cents = v->scoop + 1.2f * v->wander * w->wander_scale;
    v->scoop *= w->k_scoop;
    if (fabsf((float)v->scoop) < 1e-9f) v->scoop = 0;
    double f = v->freq * (1.0 + cents * 0.000577623);
    v->phase += f / rate;
    if (v->phase >= 1.0) v->phase -= 1.0;

    v->fund_env += (1.0f - v->fund_env) * kf;
    v->upper_env += (1.0f - v->upper_env) * w->k_upper;
    v->overshoot *= w->k_over;
    if (v->overshoot < 1e-9f) v->overshoot = 0;
    float upper = v->upper_env * (1.0f + v->overshoot) * v->bright;
    float tone = h[0] * sine(w, v->phase) * v->fund_env;
    for (int k = 1; k < top; k++) tone += h[k] * upper * sine(w, v->phase * (k + 1));

    float core = run(&v->core, white) * core_level[v->style] * 6.0f;
    float burst = run(&v->chiff_bp, white) * v->chiff * 2.0f;
    v->chiff *= w->k_chiff;
    if (v->chiff < 1e-9f) v->chiff = 0;

    v->rel *= v->rel_mul;
    if (!v->released && v->rel < 1.0f) v->rel += (1.0f - v->rel) * w->k_level;
    float amp = v->level * v->rel * (1.0f + 0.015f * v->flutter * w->flutter_scale);
    float s = amp * (tone + core * v->fund_env) + v->level * v->rel * burst;
    out[2 * i] += s;
    out[2 * i + 1] += s;
    float mag = fabsf(s);
    v->env = mag > v->env ? mag : v->env * 0.9995f;
  }
  v->age += (int)n;
  if (v->released) v->since_release += (int)n;
  if (v->released && v->rel < 1e-4f) v->active = 0;
}

void ai_wind_render(ai_wind* w, float* out, uint32_t n) {
  if (w == NULL || n == 0) return;
  float breath = 0;
  int any = 0;
  for (int i = 0; i < WD_VOICES; i++) {
    wd_voice* v = &w->voices[i];
    if (!v->active) continue;
    any = 1;
    float b = v->level * v->rel * v->fund_env * hiss_level[v->style] / 0.12f;
    if (b > breath) breath = b;
    render_voice(w, v, out, n);
  }
  if (!any) return;
  for (uint32_t i = 0; i < n; i++) {
    float x = rnd(&w->rng);
    float hp = x - w->hp_x[0] + w->hp_a * w->hp_y[0];
    w->hp_x[0] = x;
    w->hp_y[0] = hp;
    w->lp_y[0] += (hp - w->lp_y[0]) * w->lp_a;
    float s = w->lp_y[0] * breath;
    out[2 * i] += s;
    out[2 * i + 1] += s;
  }
}
