#include "piano.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>

#define PN_VOICES 24
#define PN_OSC 64
#define PN_STRINGS 3
#define PN_CHANNELS 16
#define PN_TABLE 4096
#define PN_BLOCK 256
#define PN_TWO_PI 6.28318530717958647692
#define PN_ELECTRIC 0

typedef struct pn_voice {
  int active;
  int channel;
  int pitch;
  int style;
  int released;
  int held;

  // Additive: one decaying rotator per string partial, highest partials last.
  int count;
  float re[PN_OSC], im[PN_OSC], c[PN_OSC], s[PN_OSC];
  float thunk, thunk_lp[2], thunk_a, k_thunk;

  // FM: the carrier is its own modulator, plus a short bell pair for the tine.
  uint32_t phase, inc, tine_phase, tine_inc;
  float index, index_sus, index_env, k_index;
  float tine, tine_index, k_tine;
  float amp, k_amp;

  float attack, k_attack;
  float prompt, k_prompt, after;
  float rel, rel_mul, release_mul;
  float pan_l, pan_r;
  float env;
} pn_voice;

struct ai_piano {
  int sample_rate;
  uint32_t rng;
  int sustain[PN_CHANNELS];
  float k_kill, k_restrike;
  float table[PN_TABLE + 1];
  pn_voice voices[PN_VOICES];
};

typedef struct pn_model {
  int partials;
  int budget;
  int strings;
  float detune[PN_STRINGS];
  float weight[PN_STRINGS];
  // Beat between strings as a share of the pitch, kept between two rates in Hz.
  float beat, beat_min, beat_max;
  float tilt;
  float hammer_hz, hammer_track, hammer_order;
  float partial_loss, loss_hz;
  float sustain;
  float after;
  float attack_s;
  float knock, knock_s;
  float release_s;
  float level;
} pn_model;

static const pn_model models[2] = {
    {24, 32, 2, {0, 1, 0}, {1.0f, 0.5f, 0}, 0.0006f, 0.05f, 0.5f, 0.8f, 650, 0.55f, 2.5f, 0.30f, 1400, 0.6f, 0.45f,
     0.003f, 0.25f, 0.020f, 0.060f, 0.25f},
    {48, 64, 3, {0, 1, -0.8f}, {1.0f, 0.5f, 0.35f}, 0.0026f, 0.15f, 2.4f, 0.5f, 2200, 0.40f, 2.0f, 0.20f, 2500,
     1.0f, 0.5f, 0.0007f, 0.10f, 0.012f, 0.070f, 0.24f},
};

static float rnd(uint32_t* s) {
  *s = *s * 1664525u + 1013904223u;
  return (float)((*s >> 8) & 0xFFFFFF) / 8388608.0f - 1.0f;
}

static float decay(int rate, double seconds) { return (float)exp(-1.0 / (seconds * rate)); }

static double clampd(double x, double lo, double hi) { return x < lo ? lo : (x > hi ? hi : x); }

ai_piano* ai_piano_create(int32_t sample_rate) {
  if (sample_rate <= 0) return NULL;
  ai_piano* p = (ai_piano*)calloc(1, sizeof(ai_piano));
  if (p == NULL) return NULL;
  p->sample_rate = sample_rate;
  p->rng = 0x13579BDFu;
  p->k_kill = decay(sample_rate, 0.002);
  p->k_restrike = decay(sample_rate, 0.012);
  for (int i = 0; i <= PN_TABLE; i++) p->table[i] = (float)sin(PN_TWO_PI * i / PN_TABLE);
  return p;
}

void ai_piano_destroy(ai_piano* p) { free(p); }

static void strike_strings(ai_piano* p, pn_voice* v, int pitch, double vel, double f0, float level) {
  const pn_model* m = &models[v->style - 1];
  const double rate = p->sample_rate;
  // Stiffness: least in the low tenor, more on the wound bass strings and far more in the treble.
  double stiff = 1.6e-4 * exp(0.092 * (pitch - 48)) + 1.2e-4 * exp(-0.08 * (pitch - 21));
  if (stiff > 0.015) stiff = 0.015;
  double tau = clampd(2.2 * pow(2.0, -(pitch - 60) / 15.0), 0.18, 7.0) * m->sustain;
  double cutoff = m->hammer_hz * pow(f0 / 261.63, m->hammer_track) * (0.45 + 1.4 * pow(vel, 1.5));
  double beat = clampd(f0 * m->beat, m->beat_min, m->beat_max);

  double hz[PN_OSC], amp[PN_OSC], loss[PN_OSC];
  int partials = 0;
  double top = 0;
  for (int n = 1; n <= m->partials; n++) {
    // The fundamental stays in tune; the partials above it run sharp.
    double f = n * f0 * sqrt((1.0 + stiff * n * n) / (1.0 + stiff));
    if (f + n * beat > 0.45 * rate) break;
    double a = pow(n, -m->tilt) * pow(1.0 + (f / cutoff) * (f / cutoff), -0.5 * m->hammer_order);
    // The hammer weakens partials with a node near where it strikes, and the soundboard the lowest bass.
    a *= 0.3 + 0.7 * fabs(sin(PN_TWO_PI * 0.06 * n));
    a *= (f / 60.0) * (f / 60.0) / (1.0 + (f / 60.0) * (f / 60.0));
    double up = (f - f0) / m->loss_hz;
    hz[partials] = f;
    amp[partials] = a;
    loss[partials] = (1.0 + m->partial_loss * (n - 1)) / tau + up * up;
    if (a > top) top = a;
    partials++;
  }
  while (partials > 1 && amp[partials - 1] < 0.0015 * top) partials--;

  int full = (m->budget - partials) / (m->strings - 1);
  if (full > partials) full = partials;
  double lone = 0, together = 0;
  for (int j = 0; j < m->strings; j++) {
    lone += m->weight[j] * m->weight[j];
    together += m->weight[j];
  }
  lone = sqrt(lone);
  double power = 0;
  int k = 0;
  for (int i = 0; i < partials; i++) {
    int strings = i < full ? m->strings : 1;
    // Partials that all start in step pile up into one tall spike; stiff strings spread them anyway.
    double start = PN_TWO_PI * 0.5 * i * (i + 1) / partials;
    for (int j = 0; j < strings; j++) {
      double f = hz[i] + (i + 1) * beat * m->detune[j];
      double a = amp[i] * (strings == 1 ? lone : m->weight[j]);
      double w = PN_TWO_PI * f / rate, r = exp(-loss[i] / rate);
      v->c[k] = (float)(r * cos(w));
      v->s[k] = (float)(r * sin(w));
      v->re[k] = (float)(a * sin(start));
      v->im[k] = (float)(-a * cos(start));
      k++;
    }
    // Strings start in step, so the strike is as loud as their sum.
    double struck = amp[i] * (strings == 1 ? lone : together);
    power += struck * struck;
  }
  float norm = (float)(level / sqrt(power));
  for (int i = 0; i < k; i++) {
    v->re[i] *= norm;
    v->im[i] *= norm;
  }
  v->count = (k + 3) & ~3;

  v->amp = 1.0f;
  v->k_amp = 1.0f;
  v->after = m->after;
  v->k_prompt = decay(p->sample_rate, clampd(0.22 * tau, 0.08, 1.0));
  v->k_attack = 1.0f - decay(p->sample_rate, m->attack_s);
  v->thunk = (float)(m->knock * level * 8.0 * (0.4 + 0.6 * vel));
  v->thunk_a = 1.0f - (float)exp(-PN_TWO_PI * clampd(2.0 * f0, 250.0, 900.0) / rate);
  v->k_thunk = decay(p->sample_rate, m->knock_s);
  // The top keys have no dampers.
  double damper = clampd(m->release_s * pow(2.0, -(pitch - 60) / 30.0), 0.03, 0.16);
  v->release_mul = decay(p->sample_rate, pitch > 90 ? 0.4 : damper);
}

static void strike_tine(ai_piano* p, pn_voice* v, int pitch, double vel, double f0, float level) {
  const double rate = p->sample_rate;
  v->inc = (uint32_t)(f0 / rate * 4294967296.0);
  // Sidebands reach about (index + 2) times the pitch; keep them under the top of the band.
  double room = 0.45 * rate / f0 - 2.0;
  double bark = (0.35 + 3.4 * vel * vel) * clampd(pow(2.0, -(pitch - 48) / 30.0), 0.3, 1.3);
  double peak = clampd(bark, 0.0, room < 0 ? 0 : room);
  v->index_sus = (float)(0.22 * peak);
  v->index = (float)(0.78 * peak);
  v->index_env = 1.0f;
  v->k_index = decay(p->sample_rate, clampd(0.45 * pow(2.0, -(pitch - 60) / 24.0), 0.08, 1.2));

  // The bell of the tine: a high partial that rings briefly, dropped where it would fold back.
  double ratio = 14.0, reach = 0.45 * rate / f0;
  if (reach < ratio + 2.0) ratio = floor(reach - 2.0);
  if (ratio >= 3.0) {
    v->tine_inc = (uint32_t)(ratio * f0 / rate * 4294967296.0);
    v->tine_index = 0.9f;
    double bell = ratio * f0;
    double fade = clampd((ratio - 2.0) / 6.0, 0.0, 1.0) * clampd(pow(5000.0 / bell, 1.5), 0.0, 1.0);
    v->tine = (float)((0.07 + 0.28 * vel * vel) * fade);
    v->k_tine = decay(p->sample_rate, clampd(0.16 * pow(2.0, -(pitch - 60) / 24.0), 0.05, 0.4));
  }

  v->amp = level;
  v->k_amp = decay(p->sample_rate, clampd(2.8 * pow(2.0, -(pitch - 60) / 18.0), 0.4, 5.0));
  v->after = 0.7f;
  v->k_prompt = decay(p->sample_rate, 0.25);
  v->k_attack = 1.0f - decay(p->sample_rate, 0.001);
  v->release_mul = decay(p->sample_rate, clampd(0.045 * pow(2.0, -(pitch - 60) / 30.0), 0.02, 0.10));
}

static void start_voice(ai_piano* p, pn_voice* v, int channel, int pitch, int velocity, int style) {
  memset(v, 0, sizeof(pn_voice));
  v->active = 1;
  v->channel = channel;
  v->pitch = pitch;
  v->style = style;
  double vel = velocity / 127.0;
  double f0 = 440.0 * pow(2.0, (pitch - 69) / 12.0);
  double base = style == PN_ELECTRIC ? 0.20 : models[style - 1].level;
  // Equal energy is piercing at the top.
  float level = (float)(base * (0.08 + 0.92 * pow(vel, 1.35)) * clampd(pow(2.0, -(pitch - 64) / 40.0), 0.6, 1.0));
  if (style == PN_ELECTRIC) {
    strike_tine(p, v, pitch, vel, f0, level);
  } else {
    strike_strings(p, v, pitch, vel, f0, level);
  }
  v->prompt = 1.0f;
  v->rel = 1.0f;
  v->rel_mul = 1.0f;
  v->env = level;
  double pos = clampd((pitch - 64) / 48.0, -0.5, 0.5);
  double angle = (pos * 0.6 + 1.0) * PN_TWO_PI / 8.0;
  v->pan_l = (float)(cos(angle) * 1.41421356);
  v->pan_r = (float)(sin(angle) * 1.41421356);
}

static void release(pn_voice* v) {
  v->released = 1;
  v->held = 0;
  if (v->rel_mul > v->release_mul) v->rel_mul = v->release_mul;
}

void ai_piano_note_on(ai_piano* p, int channel, int pitch, int velocity, int style) {
  if (p == NULL) return;
  if (velocity <= 0) {
    ai_piano_note_off(p, channel, pitch);
    return;
  }
  if (pitch < 12 || pitch > 120) return;
  if (style < 0 || style > 2) style = 0;
  pn_voice* pick = NULL;
  for (int i = 0; i < PN_VOICES; i++) {
    pn_voice* v = &p->voices[i];
    if (!v->active) {
      if (pick == NULL) pick = v;
    } else if (v->channel == channel && v->pitch == pitch && v->rel_mul > p->k_restrike) {
      // The hammer lands on a string that is still sounding: the old ring gives way to the new one.
      v->released = 1;
      v->held = 0;
      v->rel_mul = p->k_restrike;
    }
  }
  if (pick == NULL) {
    float quiet = 1e30f;
    for (int i = 0; i < PN_VOICES; i++) {
      float e = p->voices[i].env * (p->voices[i].released ? 0.25f : 1.0f);
      if (e < quiet) {
        quiet = e;
        pick = &p->voices[i];
      }
    }
  }
  start_voice(p, pick, channel, pitch, velocity, style);
}

void ai_piano_note_off(ai_piano* p, int channel, int pitch) {
  if (p == NULL) return;
  for (int i = 0; i < PN_VOICES; i++) {
    pn_voice* v = &p->voices[i];
    if (!v->active || v->released || v->channel != channel || v->pitch != pitch) continue;
    if (p->sustain[channel & (PN_CHANNELS - 1)]) {
      v->held = 1;
    } else {
      release(v);
    }
  }
}

void ai_piano_sustain(ai_piano* p, int channel, int down) {
  if (p == NULL) return;
  p->sustain[channel & (PN_CHANNELS - 1)] = down;
  if (down) return;
  for (int i = 0; i < PN_VOICES; i++) {
    pn_voice* v = &p->voices[i];
    if (v->active && v->held && v->channel == channel) release(v);
  }
}

void ai_piano_channel_off(ai_piano* p, int channel) {
  if (p == NULL) return;
  for (int i = 0; i < PN_VOICES; i++) {
    pn_voice* v = &p->voices[i];
    if (v->active && v->channel == channel) release(v);
  }
}

void ai_piano_all_off(ai_piano* p) {
  if (p == NULL) return;
  memset(p->sustain, 0, sizeof(p->sustain));
  for (int i = 0; i < PN_VOICES; i++) {
    pn_voice* v = &p->voices[i];
    if (!v->active) continue;
    v->released = 1;
    v->held = 0;
    v->rel_mul = p->k_kill;
  }
}

static float soft_clip(float x) {
  const float knee = 0.6f;
  float a = fabsf(x);
  if (a <= knee) return x;
  float y = knee + (1.0f - knee) * tanhf((a - knee) / (1.0f - knee));
  return x < 0 ? -y : y;
}

static float sine(const float* table, uint32_t phase) {
  uint32_t i = phase >> 20;
  float f = (float)(phase & 0xFFFFF) * (1.0f / 1048576.0f);
  return table[i] + f * (table[i + 1] - table[i]);
}

static uint32_t turn(float radians) { return (uint32_t)(int64_t)(radians * 683565275.58f); }

static void render_tine(ai_piano* p, pn_voice* v, float* mono, uint32_t n) {
  const float* t = p->table;
  for (uint32_t i = 0; i < n; i++) {
    float index = v->index_sus + v->index * v->index_env;
    v->index_env *= v->k_index;
    float y = sine(t, v->phase + turn(index * sine(t, v->phase)));
    if (v->tine > 0) {
      y += v->tine * sine(t, v->phase + turn(v->tine_index * sine(t, v->tine_phase)));
      v->tine *= v->k_tine;
      v->tine_phase += v->tine_inc;
    }
    v->amp *= v->k_amp;
    mono[i] = y * v->amp;
    v->phase += v->inc;
  }
  if (v->index_env < 1e-6f) v->index_env = 0;
  if (v->tine < 1e-5f) v->tine = 0;
  if (v->amp < 1e-5f) v->active = 0;
}

static void render_strings(ai_piano* p, pn_voice* v, float* mono, uint32_t n) {
  const int count = v->count;
  float* re = v->re;
  float* im = v->im;
  const float* c = v->c;
  const float* s = v->s;
  for (uint32_t i = 0; i < n; i++) {
    // Four sums side by side, so the partials vectorize without reordering float adds.
    float acc[4] = {0, 0, 0, 0};
    for (int k = 0; k < count; k += 4) {
      for (int j = 0; j < 4; j++) {
        float a = re[k + j], b = im[k + j];
        float x = a * c[k + j] - b * s[k + j];
        im[k + j] = a * s[k + j] + b * c[k + j];
        re[k + j] = x;
        acc[j] += x;
      }
    }
    mono[i] = (acc[0] + acc[1]) + (acc[2] + acc[3]);
  }
  if (v->thunk > 0) {
    for (uint32_t i = 0; i < n; i++) {
      v->thunk_lp[0] += (rnd(&p->rng) * v->thunk - v->thunk_lp[0]) * v->thunk_a;
      v->thunk_lp[1] += (v->thunk_lp[0] - v->thunk_lp[1]) * v->thunk_a;
      v->thunk *= v->k_thunk;
      mono[i] += v->thunk_lp[1];
    }
    if (v->thunk < 1e-6f) {
      v->thunk = 0;
      v->thunk_lp[0] = v->thunk_lp[1] = 0;
    }
  }
  // Partials that have died away stop costing anything.
  int left = count;
  while (left > 0) {
    float sum = 0;
    for (int j = left - 4; j < left; j++) sum += fabsf(re[j]) + fabsf(im[j]);
    if (sum > 1e-5f) break;
    left -= 4;
  }
  v->count = left;
  if (left == 0 && v->thunk == 0) v->active = 0;
}

static void render_voice(ai_piano* p, pn_voice* v, float* out, uint32_t n) {
  float mono[PN_BLOCK];
  if (v->style == PN_ELECTRIC) {
    render_tine(p, v, mono, n);
  } else {
    render_strings(p, v, mono, n);
  }
  float peak = 0;
  for (uint32_t i = 0; i < n; i++) {
    v->attack += (1.0f - v->attack) * v->k_attack;
    v->prompt *= v->k_prompt;
    v->rel *= v->rel_mul;
    float y = mono[i] * v->attack * v->rel * (v->after + (1.0f - v->after) * v->prompt);
    out[2 * i] += y * v->pan_l;
    out[2 * i + 1] += y * v->pan_r;
    float mag = fabsf(y);
    if (mag > peak) peak = mag;
  }
  if (v->prompt < 1e-6f) v->prompt = 0;
  v->env = peak > v->env ? peak : 0.5f * (v->env + peak);
  if (v->released && v->rel < 1e-4f) v->active = 0;
}

void ai_piano_render(ai_piano* p, float* out, uint32_t n) {
  if (p == NULL || n == 0) return;
  int any = 0;
  for (int i = 0; i < PN_VOICES; i++) any |= p->voices[i].active;
  if (!any) return;
  float scratch[2 * PN_BLOCK];
  uint32_t done = 0;
  while (done < n) {
    uint32_t m = n - done > PN_BLOCK ? PN_BLOCK : n - done;
    memset(scratch, 0, sizeof(float) * 2 * m);
    for (int i = 0; i < PN_VOICES; i++) {
      if (p->voices[i].active) render_voice(p, &p->voices[i], scratch, m);
    }
    for (uint32_t j = 0; j < 2 * m; j++) out[2 * done + j] += soft_clip(scratch[j]);
    done += m;
  }
}
