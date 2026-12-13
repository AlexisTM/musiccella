#include "audio_io.h"
#include "ma_config.h"
#include "miniaudio.h"
#include "platform.h"
#include "piano.h"
#include "pluck.h"
#include "wind.h"
#include "tsf.h"

#include <math.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

int ai_tsf_preset_info(tsf* f, int index, int* bank, int* program, char* name, int name_cap);

#define AI_QUEUE_CAP 8192u
#define AI_HEAP_CAP 8192
#define AI_CHANNELS 16
#define AI_CLICKS 8
#define AI_CAPTURE_CAP (1u << 18)
#define AI_GAP_NS 30000000.0
#define AI_GAP_CALLBACKS 3
#define AI_TIMESTAMP_PERIOD_NS 50000000LL
#define AI_TIMESTAMP_STALE_NS 250000000LL

typedef struct ai_event {
  int64_t frame;
  uint32_t seq;
  int16_t type;
  int16_t channel;
  int32_t a;
  int32_t b;
} ai_event;

typedef struct ai_click {
  int active;
  float re, im, cr, ci;
  float amp, decay;
  int remaining;
} ai_click;

// Freeverb-style room, tunings at 44.1 kHz scaled to the device rate.
#define AI_REV_COMBS 8
#define AI_REV_ALLPASS 4
#define AI_REV_MAX 3700
static const int rev_comb_len[AI_REV_COMBS] = {1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617};
static const int rev_ap_len[AI_REV_ALLPASS] = {556, 441, 341, 225};
#define AI_REV_SPREAD 23

typedef struct ai_reverb {
  float comb[2][AI_REV_COMBS][AI_REV_MAX];
  float comb_lp[2][AI_REV_COMBS];
  int comb_n[2][AI_REV_COMBS];
  int comb_i[2][AI_REV_COMBS];
  float ap[2][AI_REV_ALLPASS][AI_REV_MAX];
  int ap_n[2][AI_REV_ALLPASS];
  int ap_i[2][AI_REV_ALLPASS];
} ai_reverb;

typedef struct ai_stamp {
  double smoothed;
  int init;
  int64_t ts_query_ns;
  int64_t ts_frame;
  int64_t ts_time;
  int64_t ts_count;
  int ts_valid;
} ai_stamp;

struct ai_engine {
  int32_t sample_rate;
  int32_t period_frames;
  int32_t flags;

  ma_context context;
  int context_ok;
  ma_device playback;
  int playback_ok;
  ma_device capture;
  int capture_ok;

  ai_event queue[AI_QUEUE_CAP];
  _Atomic uint32_t q_head;
  _Atomic uint32_t q_tail;
  uint32_t post_seq;

  ai_event heap[AI_HEAP_CAP];
  int heap_n;

  tsf* font;
  _Atomic(tsf*) pending_font;
  _Atomic(tsf*) retired_font;
  int chan_bank[AI_CHANNELS];
  int chan_prog[AI_CHANNELS];
  int chan_set[AI_CHANNELS];

  ai_click clicks[AI_CLICKS];
  _Atomic uint32_t gain_bits;
  _Atomic uint32_t reverb_bits;
  _Atomic uint32_t click_bits;
  ai_reverb* reverb;
  ai_pluck* pluck;
  ai_wind* wind;
  ai_piano* piano;
  _Atomic int voice;

  int64_t frame;

  _Atomic uint32_t clock_seq;
  ai_clock clock;
  ai_stamp out_stamp;
  int out_source;
  double out_lat_ns;
  int late_callbacks;
  int skipped;
  double buffer_latency_ns;
  int64_t gap_count;

  _Atomic int64_t plat_out_ns;
  _Atomic int64_t plat_in_ns;
  _Atomic int64_t plat_io_ns;
  _Atomic int plat_valid;

  float* out_ring;
  _Atomic int64_t out_write;

  float* cap_ring;
  _Atomic uint64_t cap_write;
  _Atomic uint64_t cap_read;
  _Atomic int64_t cap_dropped;
  _Atomic uint64_t cap_offset_bits;
  _Atomic uint64_t cap_skip_to;
  _Atomic int64_t cap_in_latency_ns;
  _Atomic int cap_latency_source;
  _Atomic int mic_open;
  ai_stamp in_stamp;
  int in_source;
  double in_lat_ns;
  int cap_gap;
  double capture_period_ns;

  _Atomic int loop_delay;
  _Atomic uint32_t loop_gain_bits;
  float* loop_line;
  int loop_len;
  int loop_pos;
  int64_t loop_base;
  int loop_started;

  char backend[32];
};

static uint32_t f2u(float f) {
  uint32_t u;
  memcpy(&u, &f, 4);
  return u;
}

static float u2f(uint32_t u) {
  float f;
  memcpy(&f, &u, 4);
  return f;
}

static uint64_t d2u(double d) {
  uint64_t u;
  memcpy(&u, &d, 8);
  return u;
}

static double u2d(uint64_t u) {
  double d;
  memcpy(&d, &u, 8);
  return d;
}

AI_API int64_t ai_monotonic_ns(void) { return ai_platform_monotonic_ns(); }

static int queue_push(ai_engine* e, const ai_event* ev) {
  uint32_t h = atomic_load_explicit(&e->q_head, memory_order_relaxed);
  uint32_t t = atomic_load_explicit(&e->q_tail, memory_order_acquire);
  if (h - t >= AI_QUEUE_CAP) return 0;
  e->queue[h & (AI_QUEUE_CAP - 1)] = *ev;
  atomic_store_explicit(&e->q_head, h + 1, memory_order_release);
  return 1;
}

static int queue_pop(ai_engine* e, ai_event* ev) {
  uint32_t t = atomic_load_explicit(&e->q_tail, memory_order_relaxed);
  uint32_t h = atomic_load_explicit(&e->q_head, memory_order_acquire);
  if (t == h) return 0;
  *ev = e->queue[t & (AI_QUEUE_CAP - 1)];
  atomic_store_explicit(&e->q_tail, t + 1, memory_order_release);
  return 1;
}

static int ev_before(const ai_event* a, const ai_event* b) {
  if (a->frame != b->frame) return a->frame < b->frame;
  return (int32_t)(a->seq - b->seq) < 0;
}

static int heap_push(ai_engine* e, const ai_event* ev) {
  if (e->heap_n >= AI_HEAP_CAP) return 0;
  int i = e->heap_n++;
  e->heap[i] = *ev;
  while (i > 0) {
    int p = (i - 1) / 2;
    if (!ev_before(&e->heap[i], &e->heap[p])) break;
    ai_event tmp = e->heap[i];
    e->heap[i] = e->heap[p];
    e->heap[p] = tmp;
    i = p;
  }
  return 1;
}

static void heap_sift_down(ai_engine* e, int i) {
  for (;;) {
    int l = 2 * i + 1, r = l + 1, m = i;
    if (l < e->heap_n && ev_before(&e->heap[l], &e->heap[m])) m = l;
    if (r < e->heap_n && ev_before(&e->heap[r], &e->heap[m])) m = r;
    if (m == i) break;
    ai_event tmp = e->heap[i];
    e->heap[i] = e->heap[m];
    e->heap[m] = tmp;
    i = m;
  }
}

static ai_event heap_pop(ai_engine* e) {
  ai_event top = e->heap[0];
  e->heap[0] = e->heap[--e->heap_n];
  heap_sift_down(e, 0);
  return top;
}

static void heap_drop_after(ai_engine* e, int64_t frame) {
  int n = 0;
  for (int i = 0; i < e->heap_n; i++) {
    if (e->heap[i].frame <= frame) e->heap[n++] = e->heap[i];
  }
  e->heap_n = n;
  for (int i = n / 2 - 1; i >= 0; i--) heap_sift_down(e, i);
}

static void start_click(ai_engine* e, int accent) {
  ai_click* c = NULL;
  for (int i = 0; i < AI_CLICKS; i++) {
    if (!e->clicks[i].active) {
      c = &e->clicks[i];
      break;
    }
  }
  if (c == NULL) c = &e->clicks[0];
  float freq = accent ? 1760.0f : 1175.0f;
  float w = 2.0f * 3.14159265f * freq / (float)e->sample_rate;
  c->active = 1;
  c->re = 1.0f;
  c->im = 0.0f;
  c->cr = cosf(w);
  c->ci = sinf(w);
  c->amp = (accent ? 0.8f : 0.55f) * u2f(atomic_load_explicit(&e->click_bits, memory_order_relaxed));
  c->decay = expf(-1.0f / (0.006f * (float)e->sample_rate));
  c->remaining = (int)(0.035f * (float)e->sample_rate);
}

static void mix_clicks(ai_engine* e, float* out, uint32_t n) {
  for (int i = 0; i < AI_CLICKS; i++) {
    ai_click* c = &e->clicks[i];
    if (!c->active) continue;
    uint32_t count = n < (uint32_t)c->remaining ? n : (uint32_t)c->remaining;
    for (uint32_t k = 0; k < count; k++) {
      float v = c->re * c->amp;
      out[2 * k] += v;
      out[2 * k + 1] += v;
      float re = c->re * c->cr - c->im * c->ci;
      float im = c->re * c->ci + c->im * c->cr;
      c->re = re;
      c->im = im;
      c->amp *= c->decay;
    }
    c->remaining -= (int)count;
    if (c->remaining <= 0) c->active = 0;
  }
}

static void reverb_init(ai_reverb* r, int32_t rate) {
  double k = (double)rate / 44100.0;
  for (int c = 0; c < 2; c++) {
    int spread = c ? AI_REV_SPREAD : 0;
    for (int i = 0; i < AI_REV_COMBS; i++) {
      int n = (int)((rev_comb_len[i] + spread) * k);
      r->comb_n[c][i] = n < 1 ? 1 : (n > AI_REV_MAX ? AI_REV_MAX : n);
    }
    for (int i = 0; i < AI_REV_ALLPASS; i++) {
      int n = (int)((rev_ap_len[i] + spread) * k);
      r->ap_n[c][i] = n < 1 ? 1 : (n > AI_REV_MAX ? AI_REV_MAX : n);
    }
  }
}

static void reverb_process(ai_reverb* r, float* out, uint32_t n, float wet) {
  const float feedback = 0.84f, damp = 0.3f, in_gain = 0.015f;
  for (uint32_t k = 0; k < n; k++) {
    float in = (out[2 * k] + out[2 * k + 1]) * in_gain;
    for (int c = 0; c < 2; c++) {
      float acc = 0;
      for (int i = 0; i < AI_REV_COMBS; i++) {
        float* buf = r->comb[c][i];
        int at = r->comb_i[c][i];
        float y = buf[at];
        r->comb_lp[c][i] = y * (1 - damp) + r->comb_lp[c][i] * damp;
        buf[at] = in + r->comb_lp[c][i] * feedback;
        if (++at >= r->comb_n[c][i]) at = 0;
        r->comb_i[c][i] = at;
        acc += y;
      }
      for (int i = 0; i < AI_REV_ALLPASS; i++) {
        float* buf = r->ap[c][i];
        int at = r->ap_i[c][i];
        float b = buf[at];
        buf[at] = acc + b * 0.5f;
        acc = b - acc;
        if (++at >= r->ap_n[c][i]) at = 0;
        r->ap_i[c][i] = at;
      }
      out[2 * k + c] += acc * wet;
    }
  }
}

static void synth_render(ai_engine* e, float* out, uint32_t n) {
  if (n == 0) return;
  if (e->font != NULL) {
    tsf_render_float(e->font, out, (int)n, 0);
  } else {
    memset(out, 0, sizeof(float) * 2 * n);
  }
  ai_pluck_render(e->pluck, out, n);
  ai_wind_render(e->wind, out, n);
  ai_piano_render(e->piano, out, n);
  float wet = u2f(atomic_load_explicit(&e->reverb_bits, memory_order_relaxed));
  if (wet > 0 && e->reverb != NULL) reverb_process(e->reverb, out, n, wet);
  mix_clicks(e, out, n);
}

static void apply_presets(ai_engine* e) {
  for (int ch = 0; ch < AI_CHANNELS; ch++) {
    if (e->chan_set[ch]) tsf_channel_set_bank_preset(e->font, ch, e->chan_bank[ch], e->chan_prog[ch]);
  }
}

static void all_off_now(ai_engine* e) {
  e->heap_n = 0;
  ai_pluck_all_off(e->pluck);
  ai_wind_all_off(e->wind);
  ai_piano_all_off(e->piano);
  if (e->font == NULL) return;
  for (int ch = 0; ch < AI_CHANNELS; ch++) {
    tsf_channel_set_sustain(e->font, ch, 0);
    tsf_channel_sounds_off_all(e->font, ch);
  }
}

static void apply_event(ai_engine* e, const ai_event* ev) {
  int ch = ev->channel & (AI_CHANNELS - 1);
  int voice = ch == 9 ? AI_VOICE_SOUNDFONT : atomic_load_explicit(&e->voice, memory_order_relaxed);
  int plucked = e->pluck != NULL && voice >= AI_VOICE_GUITAR_STEEL && voice <= AI_VOICE_GUITAR_ELECTRIC;
  int blown = e->wind != NULL && (voice == AI_VOICE_RECORDER_WOOD || voice == AI_VOICE_RECORDER_PLASTIC);
  int struck = e->piano != NULL && voice >= AI_VOICE_PIANO_ELECTRIC && voice <= AI_VOICE_PIANO_BRIGHT;
  switch (ev->type) {
    case AI_EV_NOTE_ON:
      if (plucked) {
        ai_pluck_note_on(e->pluck, ch, ev->a & 127, ev->b & 127, voice - AI_VOICE_GUITAR_STEEL);
      } else if (blown) {
        ai_wind_note_on(e->wind, ch, ev->a & 127, ev->b & 127, voice - AI_VOICE_RECORDER_WOOD);
      } else if (struck) {
        ai_piano_note_on(e->piano, ch, ev->a & 127, ev->b & 127, voice - AI_VOICE_PIANO_ELECTRIC);
      } else if (e->font) {
        tsf_channel_note_on(e->font, ch, ev->a & 127, (float)(ev->b & 127) / 127.0f);
      }
      break;
    case AI_EV_NOTE_OFF:
      // Every engine hears note-offs, so a voice change never strands a note.
      if (e->font) tsf_channel_note_off(e->font, ch, ev->a & 127);
      ai_pluck_note_off(e->pluck, ch, ev->a & 127);
      ai_wind_note_off(e->wind, ch, ev->a & 127);
      ai_piano_note_off(e->piano, ch, ev->a & 127);
      break;
    case AI_EV_CC:
      if (e->font) tsf_channel_midi_control(e->font, ch, ev->a & 127, ev->b & 127);
      if ((ev->a & 127) == 64) {
        ai_pluck_sustain(e->pluck, ch, (ev->b & 127) >= 64);
        ai_piano_sustain(e->piano, ch, (ev->b & 127) >= 64);
      }
      if ((ev->a & 127) == 120 || (ev->a & 127) == 123) {
        ai_pluck_channel_off(e->pluck, ch);
        ai_wind_channel_off(e->wind, ch);
        ai_piano_channel_off(e->piano, ch);
      }
      break;
    case AI_EV_CLICK:
      start_click(e, ev->a);
      break;
    case AI_EV_PRESET:
      e->chan_bank[ch] = ev->a;
      e->chan_prog[ch] = ev->b;
      e->chan_set[ch] = 1;
      if (e->font) tsf_channel_set_bank_preset(e->font, ch, ev->a, ev->b);
      break;
    case AI_EV_PITCH_BEND:
      if (e->font) tsf_channel_set_pitchwheel(e->font, ch, ev->a);
      break;
    default:
      break;
  }
}

static void swap_font(ai_engine* e) {
  if (atomic_load_explicit(&e->pending_font, memory_order_acquire) == NULL) return;
  if (atomic_load_explicit(&e->retired_font, memory_order_acquire) != NULL) return;
  tsf* next = atomic_exchange_explicit(&e->pending_font, NULL, memory_order_acq_rel);
  if (next == NULL) return;
  tsf* old = e->font;
  e->font = next;
  apply_presets(e);
  if (old != next) atomic_store_explicit(&e->retired_font, old, memory_order_release);
}

static void loopback_push(ai_engine* e, const float* out, uint32_t n) {
  int delay = atomic_load_explicit(&e->loop_delay, memory_order_relaxed);
  if (delay <= 0 || e->loop_line == NULL) {
    e->loop_started = 0;
    return;
  }
  if (!atomic_load_explicit(&e->mic_open, memory_order_acquire)) {
    e->loop_started = 0;
    return;
  }
  if (!e->loop_started) {
    memset(e->loop_line, 0, sizeof(float) * (size_t)e->loop_len);
    e->loop_pos = 0;
    uint64_t w = atomic_load_explicit(&e->cap_write, memory_order_relaxed);
    double offset = (double)(e->frame - (int64_t)n) - (double)w;
    atomic_store_explicit(&e->cap_offset_bits, d2u(offset), memory_order_release);
    atomic_store_explicit(&e->cap_latency_source, AI_LAT_EXACT, memory_order_relaxed);
    atomic_store_explicit(&e->cap_in_latency_ns, 0, memory_order_relaxed);
    e->loop_started = 1;
  }
  if (delay > e->loop_len) delay = e->loop_len;
  float gain = u2f(atomic_load_explicit(&e->loop_gain_bits, memory_order_relaxed));
  uint64_t w = atomic_load_explicit(&e->cap_write, memory_order_relaxed);
  uint64_t r = atomic_load_explicit(&e->cap_read, memory_order_acquire);
  int64_t dropped = 0;
  for (uint32_t i = 0; i < n; i++) {
    int read_pos = e->loop_pos - delay;
    if (read_pos < 0) read_pos += e->loop_len;
    float delayed = e->loop_line[read_pos];
    e->loop_line[e->loop_pos] = 0.5f * (out[2 * i] + out[2 * i + 1]) * gain;
    e->loop_pos = (e->loop_pos + 1) % e->loop_len;
    if (w - r < AI_CAPTURE_CAP) {
      e->cap_ring[w & (AI_CAPTURE_CAP - 1)] = delayed;
      w++;
    } else {
      dropped++;
    }
  }
  if (dropped > 0) {
    atomic_fetch_add_explicit(&e->cap_dropped, dropped, memory_order_relaxed);
    double offset = u2d(atomic_load_explicit(&e->cap_offset_bits, memory_order_relaxed)) + (double)dropped;
    atomic_store_explicit(&e->cap_skip_to, w, memory_order_release);
    atomic_store_explicit(&e->cap_offset_bits, d2u(offset), memory_order_release);
  }
  atomic_store_explicit(&e->cap_write, w, memory_order_release);
}

static void drain_queue(ai_engine* e) {
  ai_event ev;
  while (e->heap_n < AI_HEAP_CAP && queue_pop(e, &ev)) {
    if (ev.type == AI_EV_ALL_OFF) {
      all_off_now(e);
    } else if (ev.type == AI_EV_CANCEL_AFTER) {
      heap_drop_after(e, ev.frame);
    } else {
      heap_push(e, &ev);
    }
  }
}

static void engine_render(ai_engine* e, float* out, uint32_t n) {
  swap_font(e);
  drain_queue(e);
  if (e->heap_n >= AI_HEAP_CAP) {
    // Control events must not wait behind a full heap; a cancel applied early still only hits older events.
    uint32_t t = atomic_load_explicit(&e->q_tail, memory_order_relaxed);
    uint32_t h = atomic_load_explicit(&e->q_head, memory_order_acquire);
    uint32_t cut = t;
    int all_off = 0;
    for (uint32_t i = t; i != h; i++) {
      const ai_event* q = &e->queue[i & (AI_QUEUE_CAP - 1)];
      if (q->type == AI_EV_ALL_OFF) {
        cut = i;
        all_off = 1;
      } else if (q->type == AI_EV_CANCEL_AFTER) {
        heap_drop_after(e, q->frame);
      }
    }
    if (all_off) atomic_store_explicit(&e->q_tail, cut, memory_order_release);
    drain_queue(e);
  }
  int64_t start = e->frame;
  if (e->skipped) {
    // Events the stall skipped over keep their state changes but make no sound.
    while (e->heap_n > 0 && e->heap[0].frame < start) {
      ai_event late = heap_pop(e);
      if (late.type != AI_EV_NOTE_ON && late.type != AI_EV_CLICK) apply_event(e, &late);
    }
    e->skipped = 0;
  }
  uint32_t pos = 0;
  while (e->heap_n > 0 && e->heap[0].frame < start + (int64_t)n) {
    ai_event next = heap_pop(e);
    int64_t rel = next.frame - start;
    if (rel < 0) rel = 0;
    if ((uint32_t)rel > pos) {
      synth_render(e, out + 2 * pos, (uint32_t)rel - pos);
      pos = (uint32_t)rel;
    }
    apply_event(e, &next);
  }
  synth_render(e, out + 2 * pos, n - pos);
  float gain = u2f(atomic_load_explicit(&e->gain_bits, memory_order_relaxed));
  for (uint32_t i = 0; i < 2 * n; i++) {
    float v = out[i] * gain;
    out[i] = v > 1.0f ? 1.0f : (v < -1.0f ? -1.0f : v);
  }
  for (uint32_t i = 0; i < n; i++) e->out_ring[(uint64_t)(start + i) & (AI_CAPTURE_CAP - 1)] = 0.5f * (out[2 * i] + out[2 * i + 1]);
  e->frame += n;
  atomic_store_explicit(&e->out_write, e->frame, memory_order_release);
  loopback_push(e, out, n);
}

static void publish_clock(ai_engine* e, int64_t cb_frame, int64_t cb_ns, double offset_ns, int source) {
  uint32_t s = atomic_load_explicit(&e->clock_seq, memory_order_relaxed);
  atomic_store_explicit(&e->clock_seq, s + 1, memory_order_relaxed);
  atomic_thread_fence(memory_order_release);
  double frame_ns = (double)cb_frame * 1e9 / (double)e->sample_rate;
  e->clock.anchor_frame = (double)cb_frame;
  e->clock.anchor_ns = (int64_t)llround(frame_ns + offset_ns);
  e->clock.callback_frame = cb_frame;
  e->clock.callback_ns = cb_ns;
  e->clock.output_latency_ns = e->clock.anchor_ns - cb_ns;
  e->clock.callbacks++;
  e->clock.gaps = e->gap_count;
  e->clock.latency_source = source;
  atomic_store_explicit(&e->clock_seq, s + 2, memory_order_release);
}

static void read_clock(ai_engine* e, ai_clock* out) {
  for (;;) {
    uint32_t s1 = atomic_load_explicit(&e->clock_seq, memory_order_acquire);
    if (s1 & 1u) continue;
    *out = e->clock;
    atomic_thread_fence(memory_order_acquire);
    uint32_t s2 = atomic_load_explicit(&e->clock_seq, memory_order_relaxed);
    if (s1 == s2) return;
  }
}

static double stamp_update(ai_stamp* st, double measured, int exact) {
  if (!st->init) {
    st->smoothed = measured;
    st->init = 1;
    return measured;
  }
  double diff = measured - st->smoothed;
  if (exact) {
    st->smoothed += diff * 0.1;
  } else if (diff < 0) {
    // Callbacks only ever run late, so the earliest arrival is the truest.
    st->smoothed += diff * 0.5;
  } else {
    st->smoothed += diff * 0.003;
  }
  return st->smoothed;
}

static void* aaudio_stream(ma_device* device, int playback) {
#if defined(MA_SUPPORT_AAUDIO)
  return playback ? (void*)device->aaudio.pStreamPlayback : (void*)device->aaudio.pStreamCapture;
#else
  (void)device;
  (void)playback;
  return NULL;
#endif
}

AI_API int32_t ai_engine_xruns(ai_engine* e) {
  if (e == NULL || e->context.backend != ma_backend_aaudio) return -1;
  return ai_aaudio_xruns(aaudio_stream(&e->playback, 1));
}

static void playback_callback(ma_device* device, void* output, const void* input, ma_uint32 n) {
  (void)input;
  ai_engine* e = (ai_engine*)device->pUserData;
  int64_t now = ai_platform_monotonic_ns();
  double sr = (double)e->sample_rate;
  double measured;
  double lat = e->buffer_latency_ns;
  int source = AI_LAT_BUFFER;
  int exact = 0;

  if (e->context.backend == ma_backend_aaudio) {
    void* stream = aaudio_stream(device, 1);
    ai_stamp* st = &e->out_stamp;
    int64_t written = ai_aaudio_frames_written(stream);
    if (written >= 0 && written < st->ts_count) {
      // The counter went backwards: the stream was reopened, so the old stamp is meaningless.
      st->ts_valid = 0;
      st->ts_query_ns = 0;
    }
    if (written >= 0) st->ts_count = written;
    if (now - st->ts_query_ns > AI_TIMESTAMP_PERIOD_NS) {
      st->ts_query_ns = now;
      int64_t f, t;
      if (ai_aaudio_timestamp(stream, &f, &t)) {
        st->ts_frame = f;
        st->ts_time = t;
        st->ts_valid = 1;
      } else if (now - st->ts_time > AI_TIMESTAMP_STALE_NS) {
        st->ts_valid = 0;
      }
    }
    if (st->ts_valid && written >= 0) {
      double dev_rate = (double)device->playback.internalSampleRate;
      double present = (double)st->ts_time + (double)(written - st->ts_frame) * 1e9 / dev_rate;
      measured = present - (double)e->frame * 1e9 / sr;
      lat = 0;
      source = AI_LAT_AAUDIO;
      exact = 1;
    } else {
      measured = (double)now + e->buffer_latency_ns - (double)e->frame * 1e9 / sr;
    }
  } else if (atomic_load_explicit(&e->plat_valid, memory_order_acquire)) {
    lat = (double)atomic_load_explicit(&e->plat_out_ns, memory_order_relaxed) +
          (double)atomic_load_explicit(&e->plat_io_ns, memory_order_relaxed);
    measured = (double)now + lat - (double)e->frame * 1e9 / sr;
    source = AI_LAT_APPLE;
  } else {
    measured = (double)now + e->buffer_latency_ns - (double)e->frame * 1e9 / sr;
  }

  if (source != e->out_source || lat != e->out_lat_ns) {
    // A new latency estimate is not a stall: re-anchor instead of skipping.
    // A stall already under way is judged by the old estimate, or the re-anchor would swallow it.
    if (e->late_callbacks > 0 && e->out_source != AI_LAT_AAUDIO) {
      double stall = (double)now + e->out_lat_ns - (double)e->frame * 1e9 / sr - e->out_stamp.smoothed;
      if (stall > AI_GAP_NS) {
        int64_t skip = (int64_t)(stall * sr / 1e9);
        e->frame += skip;
        measured -= (double)skip * 1e9 / sr;
        e->gap_count++;
        e->skipped = 1;
      }
    }
    e->out_stamp.init = 0;
    e->late_callbacks = 0;
    e->out_source = source;
    e->out_lat_ns = lat;
  }
  double offset;
  if (e->out_stamp.init && measured - e->out_stamp.smoothed > AI_GAP_NS) {
    if (++e->late_callbacks < AI_GAP_CALLBACKS) {
      // One late callback is jitter; only a run of them is a stall.
      offset = e->out_stamp.smoothed;
    } else {
      // The stream stalled (reroute, interruption): skip ahead so frames stay locked to time.
      int64_t skip = (int64_t)((measured - e->out_stamp.smoothed) * sr / 1e9);
      e->frame += skip;
      measured -= (double)skip * 1e9 / sr;
      e->gap_count++;
      e->late_callbacks = 0;
      e->skipped = 1;
      offset = stamp_update(&e->out_stamp, measured, exact);
    }
  } else {
    e->late_callbacks = 0;
    offset = stamp_update(&e->out_stamp, measured, exact);
  }
  publish_clock(e, e->frame, now, offset, source);
  engine_render(e, (float*)output, n);
}

static void capture_callback(ma_device* device, void* output, const void* input, ma_uint32 n) {
  (void)output;
  ai_engine* e = (ai_engine*)device->pUserData;
  if (atomic_load_explicit(&e->loop_delay, memory_order_relaxed) > 0) return;
  int64_t now = ai_platform_monotonic_ns();
  double sr = (double)e->sample_rate;
  uint64_t w = atomic_load_explicit(&e->cap_write, memory_order_relaxed);
  double t_first;
  double in_latency;
  double lat = e->capture_period_ns;
  int source = AI_LAT_BUFFER;
  int exact = 0;

  if (e->context.backend == ma_backend_aaudio) {
    void* stream = aaudio_stream(device, 0);
    ai_stamp* st = &e->in_stamp;
    int64_t read = ai_aaudio_frames_read(stream);
    if (read >= 0 && read < st->ts_count) {
      st->ts_valid = 0;
      st->ts_query_ns = 0;
    }
    if (read >= 0) st->ts_count = read;
    if (now - st->ts_query_ns > AI_TIMESTAMP_PERIOD_NS) {
      st->ts_query_ns = now;
      int64_t f, t;
      if (ai_aaudio_timestamp(stream, &f, &t)) {
        st->ts_frame = f;
        st->ts_time = t;
        st->ts_valid = 1;
      } else if (now - st->ts_time > AI_TIMESTAMP_STALE_NS) {
        st->ts_valid = 0;
      }
    }
    if (st->ts_valid && read >= 0) {
      double dev_rate = (double)device->capture.internalSampleRate;
      // AAudio reads the block before calling back, so the counter already includes it.
      double block = (double)n * dev_rate / sr;
      t_first = (double)st->ts_time + ((double)(read - st->ts_frame) - block) * 1e9 / dev_rate;
      lat = 0;
      source = AI_LAT_AAUDIO;
      exact = 1;
    } else {
      t_first = (double)now - e->capture_period_ns - (double)n * 1e9 / sr;
    }
  } else if (atomic_load_explicit(&e->plat_valid, memory_order_acquire)) {
    lat = (double)atomic_load_explicit(&e->plat_in_ns, memory_order_relaxed);
    t_first = (double)now - lat - (double)n * 1e9 / sr;
    source = AI_LAT_APPLE;
  } else {
    t_first = (double)now - e->capture_period_ns - (double)n * 1e9 / sr;
  }
  in_latency = (double)now - (t_first + (double)n * 1e9 / sr);

  atomic_store_explicit(&e->cap_in_latency_ns, (int64_t)in_latency, memory_order_relaxed);
  atomic_store_explicit(&e->cap_latency_source, source, memory_order_relaxed);

  ai_clock clock;
  read_clock(e, &clock);
  // No timeline to place samples on until the output has called back.
  if (clock.callbacks == 0) return;
  if (source != e->in_source || lat != e->in_lat_ns) {
    e->in_stamp.init = 0;
    e->in_source = source;
    e->in_lat_ns = lat;
  }
  double timeline = clock.anchor_frame + (t_first - (double)clock.anchor_ns) * sr / 1e9;
  double measured = timeline - (double)w;
  // Capture stamps err late, so track the minimum like the output side.
  double offset = stamp_update(&e->in_stamp, measured * 1e9 / sr, exact) * sr / 1e9;
  if (e->cap_gap) {
    // The new anchor is wrong for samples before the drop, so the reader skips them.
    atomic_store_explicit(&e->cap_skip_to, w, memory_order_release);
    e->cap_gap = 0;
  }
  atomic_store_explicit(&e->cap_offset_bits, d2u(offset), memory_order_release);

  const float* x = (const float*)input;
  uint64_t r = atomic_load_explicit(&e->cap_read, memory_order_acquire);
  for (ma_uint32 i = 0; i < n; i++) {
    if (w - r >= AI_CAPTURE_CAP) {
      atomic_fetch_add_explicit(&e->cap_dropped, (int64_t)(n - i), memory_order_relaxed);
      // Dropped samples break index continuity, so re-anchor the offset next callback.
      e->in_stamp.init = 0;
      e->cap_gap = 1;
      break;
    }
    e->cap_ring[w & (AI_CAPTURE_CAP - 1)] = x[i];
    w++;
  }
  atomic_store_explicit(&e->cap_write, w, memory_order_release);
}

static void notification_callback(const ma_device_notification* notification) {
  if (notification->type == ma_device_notification_type_interruption_ended) {
    ma_device_start(notification->pDevice);
  }
}

AI_API ai_engine* ai_engine_create(int32_t sample_rate, int32_t period_frames, int32_t flags) {
  ai_engine* e = (ai_engine*)calloc(1, sizeof(ai_engine));
  if (e == NULL) return NULL;
  e->sample_rate = sample_rate > 0 ? sample_rate : 48000;
  e->period_frames = period_frames;
  e->flags = flags;
  e->cap_ring = (float*)calloc(AI_CAPTURE_CAP, sizeof(float));
  e->out_ring = (float*)calloc(AI_CAPTURE_CAP, sizeof(float));
  e->reverb = (ai_reverb*)calloc(1, sizeof(ai_reverb));
  if (e->reverb) reverb_init(e->reverb, e->sample_rate);
  e->pluck = ai_pluck_create(e->sample_rate);
  e->wind = ai_wind_create(e->sample_rate);
  e->piano = ai_piano_create(e->sample_rate);
  e->loop_len = e->sample_rate;
  e->loop_line = (float*)calloc((size_t)e->loop_len, sizeof(float));
  if (e->cap_ring == NULL || e->out_ring == NULL || e->loop_line == NULL) {
    free(e->cap_ring);
    free(e->out_ring);
    free(e->loop_line);
    free(e->reverb);
    ai_pluck_destroy(e->pluck);
    ai_wind_destroy(e->wind);
    ai_piano_destroy(e->piano);
    free(e);
    return NULL;
  }
  atomic_store(&e->gain_bits, f2u(0.7f));
  atomic_store(&e->click_bits, f2u(1.0f));
  atomic_store(&e->loop_gain_bits, f2u(1.0f));
  e->clock.sample_rate = e->sample_rate;
  e->capture_period_ns = 10e6;
  strcpy(e->backend, (flags & AI_FLAG_OFFLINE) ? "offline" : "none");
  return e;
}

static void refresh_platform(ai_engine* e) {
  int64_t out_ns, in_ns, io_ns;
  if (ai_platform_latencies(&out_ns, &in_ns, &io_ns)) {
    atomic_store_explicit(&e->plat_out_ns, out_ns, memory_order_relaxed);
    atomic_store_explicit(&e->plat_in_ns, in_ns, memory_order_relaxed);
    atomic_store_explicit(&e->plat_io_ns, io_ns, memory_order_relaxed);
    atomic_store_explicit(&e->plat_valid, 1, memory_order_release);
  }
}

AI_API void ai_engine_refresh_latency(ai_engine* e) {
  if (e == NULL || (e->flags & (AI_FLAG_OFFLINE | AI_FLAG_NULL_BACKEND))) return;
  refresh_platform(e);
}

AI_API int32_t ai_engine_start(ai_engine* e) {
  if (e == NULL) return -1;
  if (e->flags & AI_FLAG_OFFLINE) {
    e->clock.callbacks = 1;
    e->clock.anchor_frame = 0;
    e->clock.anchor_ns = ai_platform_monotonic_ns();
    e->clock.latency_source = AI_LAT_EXACT;
    return 0;
  }
  if (e->playback_ok) return (int32_t)ma_device_start(&e->playback);
  if (!(e->flags & AI_FLAG_NULL_BACKEND)) ai_platform_session(0, e->sample_rate);

  ma_context_config ctx_config = ma_context_config_init();
  ctx_config.coreaudio.sessionCategory = ma_ios_session_category_none;
  ma_backend null_backend[1] = {ma_backend_null};
  ma_result result = MA_SUCCESS;
  if (!e->context_ok) {
    result = ma_context_init((e->flags & AI_FLAG_NULL_BACKEND) ? null_backend : NULL,
                             (e->flags & AI_FLAG_NULL_BACKEND) ? 1 : 0, &ctx_config, &e->context);
    if (result != MA_SUCCESS) return (int32_t)result;
    e->context_ok = 1;
  }

  ma_device_config config = ma_device_config_init(ma_device_type_playback);
  config.playback.format = ma_format_f32;
  config.playback.channels = 2;
  config.sampleRate = (ma_uint32)e->sample_rate;
  config.periodSizeInFrames = (ma_uint32)(e->period_frames > 0 ? e->period_frames : 0);
  config.performanceProfile = ma_performance_profile_low_latency;
  config.noPreSilencedOutputBuffer = MA_TRUE;
  config.noClip = MA_TRUE;
  config.noFixedSizedCallback = MA_TRUE;
  config.dataCallback = playback_callback;
  config.notificationCallback = notification_callback;
  config.pUserData = e;
  config.aaudio.usage = ma_aaudio_usage_media;
  config.aaudio.contentType = ma_aaudio_content_type_music;
  // Some vendor HALs fail the first start of a fresh MMAP stream (Galaxy S23: the speaker route is not ready
  // and AAudio reports the stream as stolen); a new stream then starts.
  for (int attempt = 0;; attempt++) {
    result = ma_device_init(&e->context, &config, &e->playback);
    if (result != MA_SUCCESS) return (int32_t)result;
    e->buffer_latency_ns = (double)e->playback.playback.internalPeriodSizeInFrames *
                           (double)(e->playback.playback.internalPeriods > 0 ? e->playback.playback.internalPeriods : 1) *
                           1e9 / (double)(e->playback.playback.internalSampleRate > 0
                                              ? e->playback.playback.internalSampleRate
                                              : (ma_uint32)e->sample_rate);
    const char* name = ma_get_backend_name(e->context.backend);
    strncpy(e->backend, name ? name : "unknown", sizeof(e->backend) - 1);
    e->playback_ok = 1;
    ai_engine_refresh_latency(e);

    int64_t now = ai_platform_monotonic_ns();
    e->clock.anchor_frame = 0;
    e->clock.anchor_ns = now + (int64_t)e->buffer_latency_ns;
    result = ma_device_start(&e->playback);
    if (result == MA_SUCCESS) break;
    ma_device_uninit(&e->playback);
    e->playback_ok = 0;
    if (e->context.backend != ma_backend_aaudio || attempt == 2) return (int32_t)result;
  }
  return 0;
}

AI_API void ai_engine_destroy(ai_engine* e) {
  if (e == NULL) return;
  ai_engine_mic_close(e);
  if (e->playback_ok) ma_device_uninit(&e->playback);
  if (e->context_ok) ma_context_uninit(&e->context);
  if (e->font) tsf_close(e->font);
  tsf* p = atomic_exchange(&e->pending_font, NULL);
  if (p) tsf_close(p);
  tsf* r = atomic_exchange(&e->retired_font, NULL);
  if (r) tsf_close(r);
  free(e->cap_ring);
  free(e->out_ring);
  free(e->loop_line);
  free(e->reverb);
  ai_pluck_destroy(e->pluck);
  ai_wind_destroy(e->wind);
  ai_piano_destroy(e->piano);
  free(e);
}

AI_API int32_t ai_engine_output_read(ai_engine* e, int64_t from, float* dst, int32_t n) {
  if (e == NULL || dst == NULL || n <= 0) return 0;
  int64_t end = atomic_load_explicit(&e->out_write, memory_order_acquire);
  // Keep a margin from the writer, which may be filling the oldest slots right now.
  int64_t oldest = end - (int64_t)AI_CAPTURE_CAP + 8192;
  int32_t valid = 0;
  for (int32_t i = 0; i < n; i++) {
    int64_t f = from + i;
    if (f < 0 || f < oldest || f >= end) {
      dst[i] = 0.0f;
    } else {
      dst[i] = e->out_ring[(uint64_t)f & (AI_CAPTURE_CAP - 1)];
      valid++;
    }
  }
  return valid;
}

AI_API int32_t ai_engine_backend(ai_engine* e, char* out, int32_t cap) {
  if (e == NULL || out == NULL || cap <= 0) return 0;
  int n = (int)strlen(e->backend);
  if (n > cap - 1) n = cap - 1;
  memcpy(out, e->backend, (size_t)n);
  out[n] = 0;
  return n;
}

AI_API int32_t ai_engine_sample_rate(ai_engine* e) { return e ? e->sample_rate : 0; }

AI_API void ai_engine_clock(ai_engine* e, ai_clock* out) {
  if (e == NULL || out == NULL) return;
  if (e->flags & AI_FLAG_OFFLINE) {
    *out = e->clock;
    out->anchor_frame = (double)e->frame;
    out->callback_frame = e->frame;
    return;
  }
  read_clock(e, out);
}

AI_API int32_t ai_engine_post(ai_engine* e, int32_t type, int32_t channel, int32_t a, int32_t b, int64_t frame) {
  if (e == NULL) return 0;
  ai_event ev;
  ev.frame = frame;
  ev.seq = e->post_seq++;
  ev.type = (int16_t)type;
  ev.channel = (int16_t)channel;
  ev.a = a;
  ev.b = b;
  return queue_push(e, &ev);
}

AI_API int32_t ai_engine_render(ai_engine* e, float* out, int32_t frames) {
  if (e == NULL || !(e->flags & AI_FLAG_OFFLINE) || frames <= 0) return 0;
  engine_render(e, out, (uint32_t)frames);
  return frames;
}

static void prepare_font(tsf* f, int sample_rate) {
  tsf_set_output(f, TSF_STEREO_INTERLEAVED, sample_rate, 0.0f);
  tsf_set_max_voices(f, 128);
  for (int ch = AI_CHANNELS - 1; ch >= 0; ch--) tsf_channel_set_presetindex(f, ch, 0);
}

AI_API void* ai_font_load_memory(const void* data, int32_t size, int32_t sample_rate) {
  if (data == NULL || size <= 0) return NULL;
  tsf* f = tsf_load_memory(data, size);
  if (f) prepare_font(f, sample_rate);
  return f;
}

AI_API void* ai_font_load_file(const char* path, int32_t sample_rate) {
  if (path == NULL) return NULL;
  tsf* f = tsf_load_filename(path);
  if (f) prepare_font(f, sample_rate);
  return f;
}

AI_API void ai_font_free(void* font) {
  if (font) tsf_close((tsf*)font);
}

AI_API int32_t ai_font_preset_count(void* font) { return font ? tsf_get_presetcount((tsf*)font) : 0; }

AI_API int32_t ai_font_preset(void* font, int32_t index, int32_t* bank, int32_t* program, char* name, int32_t name_cap) {
  return ai_tsf_preset_info((tsf*)font, index, bank, program, name, name_cap);
}

AI_API int32_t ai_engine_set_font(ai_engine* e, void* font) {
  if (e == NULL || font == NULL) return 0;
  if (e->flags & AI_FLAG_OFFLINE) {
    if (e->font && e->font != (tsf*)font) tsf_close(e->font);
    e->font = (tsf*)font;
    apply_presets(e);
    return 1;
  }
  tsf* prev = atomic_exchange_explicit(&e->pending_font, (tsf*)font, memory_order_acq_rel);
  if (prev && prev != (tsf*)font) tsf_close(prev);
  return 1;
}

AI_API void ai_engine_collect(ai_engine* e) {
  if (e == NULL) return;
  tsf* r = atomic_exchange_explicit(&e->retired_font, NULL, memory_order_acq_rel);
  if (r) tsf_close(r);
}

AI_API void ai_engine_set_gain(ai_engine* e, float gain) {
  if (e) atomic_store_explicit(&e->gain_bits, f2u(gain), memory_order_relaxed);
}

AI_API void ai_engine_set_reverb(ai_engine* e, float wet) {
  if (e) atomic_store_explicit(&e->reverb_bits, f2u(wet < 0 ? 0 : wet), memory_order_relaxed);
}

AI_API void ai_engine_set_voice(ai_engine* e, int32_t voice) {
  if (e) atomic_store_explicit(&e->voice, voice, memory_order_relaxed);
}

AI_API void ai_engine_set_click_volume(ai_engine* e, float volume) {
  if (e) atomic_store_explicit(&e->click_bits, f2u(volume < 0 ? 0 : volume), memory_order_relaxed);
}

AI_API void ai_engine_set_loopback(ai_engine* e, int32_t delay_frames, float gain) {
  // The capture ring has one writer: the real mic or the loopback, never both.
  if (e == NULL || e->capture_ok) return;
  atomic_store_explicit(&e->loop_gain_bits, f2u(gain), memory_order_relaxed);
  atomic_store_explicit(&e->loop_delay, delay_frames, memory_order_release);
}

AI_API int32_t ai_engine_mic_open(ai_engine* e) {
  if (e == NULL) return -1;
  if (atomic_load(&e->mic_open)) return 0;
  uint64_t w = atomic_load(&e->cap_write);
  atomic_store(&e->cap_read, w);
  e->in_stamp.init = 0;
  e->in_stamp.ts_valid = 0;
  e->in_stamp.ts_count = 0;
  if (atomic_load(&e->loop_delay) > 0 || (e->flags & AI_FLAG_OFFLINE)) {
    atomic_store_explicit(&e->mic_open, 1, memory_order_release);
    return 0;
  }
  if (!e->context_ok) return -1;
  ai_platform_session(1, e->sample_rate);
  ma_device_config config = ma_device_config_init(ma_device_type_capture);
  config.capture.format = ma_format_f32;
  config.capture.channels = 1;
  config.sampleRate = (ma_uint32)e->sample_rate;
  config.performanceProfile = ma_performance_profile_low_latency;
  config.noFixedSizedCallback = MA_TRUE;
  config.dataCallback = capture_callback;
  config.notificationCallback = notification_callback;
  config.pUserData = e;
  const ma_aaudio_input_preset presets[3] = {ma_aaudio_input_preset_unprocessed,
                                             ma_aaudio_input_preset_voice_recognition,
                                             ma_aaudio_input_preset_default};
  ma_result result = MA_ERROR;
  for (int i = 0; i < 3 && result != MA_SUCCESS; i++) {
    config.aaudio.inputPreset = presets[i];
    result = ma_device_init(&e->context, &config, &e->capture);
    if (e->context.backend != ma_backend_aaudio) break;
  }
  if (result != MA_SUCCESS) {
    ai_platform_session(0, e->sample_rate);
    return (int32_t)result;
  }
  e->capture_ok = 1;
  e->capture_period_ns = (double)e->capture.capture.internalPeriodSizeInFrames * 1e9 /
                         (double)(e->capture.capture.internalSampleRate > 0 ? e->capture.capture.internalSampleRate
                                                                            : (ma_uint32)e->sample_rate);
  ai_engine_refresh_latency(e);
  result = ma_device_start(&e->capture);
  // A fresh stream after a failed start, as for playback.
  for (int attempt = 1; result != MA_SUCCESS && e->context.backend == ma_backend_aaudio && attempt < 3; attempt++) {
    ma_device_uninit(&e->capture);
    e->capture_ok = 0;
    result = ma_device_init(&e->context, &config, &e->capture);
    if (result != MA_SUCCESS) break;
    e->capture_ok = 1;
    result = ma_device_start(&e->capture);
  }
  if (result != MA_SUCCESS) {
    if (e->capture_ok) ma_device_uninit(&e->capture);
    e->capture_ok = 0;
    ai_platform_session(0, e->sample_rate);
    return (int32_t)result;
  }
  atomic_store_explicit(&e->mic_open, 1, memory_order_release);
  return 0;
}

AI_API void ai_engine_mic_close(ai_engine* e) {
  if (e == NULL) return;
  atomic_store_explicit(&e->mic_open, 0, memory_order_release);
  if (e->capture_ok) {
    ma_device_uninit(&e->capture);
    e->capture_ok = 0;
    ai_platform_session(0, e->sample_rate);
    ai_engine_refresh_latency(e);
  }
}

AI_API int32_t ai_engine_mic_read(ai_engine* e, float* dst, int32_t max, int64_t* first_index, double* first_timeline_frame) {
  if (e == NULL || dst == NULL || max <= 0) return 0;
  uint64_t r = atomic_load_explicit(&e->cap_read, memory_order_relaxed);
  uint64_t w = atomic_load_explicit(&e->cap_write, memory_order_acquire);
  double offset = u2d(atomic_load_explicit(&e->cap_offset_bits, memory_order_acquire));
  uint64_t skip_to = atomic_load_explicit(&e->cap_skip_to, memory_order_acquire);
  if ((int64_t)(skip_to - r) > 0 && (int64_t)(w - skip_to) >= 0) {
    atomic_fetch_add_explicit(&e->cap_dropped, (int64_t)(skip_to - r), memory_order_relaxed);
    r = skip_to;
  }
  uint64_t avail = w - r;
  if (avail > (uint64_t)max) avail = (uint64_t)max;
  for (uint64_t i = 0; i < avail; i++) dst[i] = e->cap_ring[(r + i) & (AI_CAPTURE_CAP - 1)];
  if (first_index) *first_index = (int64_t)r;
  if (first_timeline_frame) *first_timeline_frame = (double)r + offset;
  atomic_store_explicit(&e->cap_read, r + avail, memory_order_release);
  return (int32_t)avail;
}

AI_API void ai_engine_mic_info(ai_engine* e, ai_mic_info* out) {
  if (e == NULL || out == NULL) return;
  out->captured = (int64_t)atomic_load(&e->cap_write);
  out->dropped = atomic_load(&e->cap_dropped);
  out->input_latency_ns = atomic_load(&e->cap_in_latency_ns);
  out->timeline_offset = u2d(atomic_load(&e->cap_offset_bits));
  out->latency_source = atomic_load(&e->cap_latency_source);
  out->running = atomic_load(&e->mic_open);
}
