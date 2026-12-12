/* OpenGL ES 3.1 compute backend: the whole step on the GPU, front-end included. Samples go up, logits come
   down, everything else stays in GPU buffers between hops. EGL and GLES are opened at run time, so a device
   or build without them keeps the CPU step. */
#include <dlfcn.h>
#include <math.h>
#include <pthread.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "mpe.h"

#if defined(__ANDROID__)
#include <android/log.h>
#define MPE_LOG(...) (__android_log_print(ANDROID_LOG_WARN, "mpe_gles", __VA_ARGS__), fprintf(stderr, __VA_ARGS__))
#else
#define MPE_LOG(...) fprintf(stderr, "mpe_gles: " __VA_ARGS__)
#endif

typedef void* EGLDisplay;
typedef void* EGLConfig;
typedef void* EGLContext;
typedef void* EGLSurface;
typedef int32_t EGLint;
typedef unsigned EGLenum;
typedef unsigned EGLBoolean;

enum {
  EGL_NONE = 0x3038,
  EGL_RENDERABLE_TYPE = 0x3040,
  EGL_OPENGL_ES3_BIT = 0x40,
  EGL_SURFACE_TYPE = 0x3033,
  EGL_PBUFFER_BIT = 0x1,
  EGL_WIDTH = 0x3057,
  EGL_HEIGHT = 0x3056,
  EGL_CONTEXT_MAJOR_VERSION = 0x3098,
  EGL_CONTEXT_MINOR_VERSION = 0x30FB,
  EGL_OPENGL_ES_API = 0x30A0,
  EGL_EXTENSIONS = 0x3055,
  EGL_DRAW = 0x3059,
  EGL_READ = 0x305A,
  EGL_PLATFORM_SURFACELESS_MESA = 0x31DD,
};

enum {
  GL_COMPUTE_SHADER = 0x91B9,
  GL_COMPILE_STATUS = 0x8B81,
  GL_LINK_STATUS = 0x8B82,
  GL_SHADER_STORAGE_BUFFER = 0x90D2,
  GL_STATIC_DRAW = 0x88E4,
  GL_DYNAMIC_DRAW = 0x88E8,
  GL_DYNAMIC_READ = 0x88E9,
  GL_MAP_READ_BIT = 0x1,
  GL_SHADER_STORAGE_BARRIER_BIT = 0x2000,
  GL_BUFFER_UPDATE_BARRIER_BIT = 0x200,
  GL_VERSION = 0x1F02,
  GL_RENDERER = 0x1F01,
  GL_EXTENSIONS = 0x1F03,
  GL_MAX_COMPUTE_WORK_GROUP_INVOCATIONS = 0x90EB,
  GL_MAX_COMPUTE_SHADER_STORAGE_BLOCKS = 0x90DB,
  GL_TIME_ELAPSED = 0x88BF,
  GL_QUERY_RESULT = 0x8866,
};

#define EGLFN(X)                                                                         \
  X(EGLDisplay, eglGetDisplay, (void*))                                                  \
  X(EGLBoolean, eglInitialize, (EGLDisplay, EGLint*, EGLint*))                           \
  X(EGLBoolean, eglBindAPI, (EGLenum))                                                   \
  X(EGLBoolean, eglChooseConfig, (EGLDisplay, const EGLint*, EGLConfig*, EGLint, EGLint*)) \
  X(EGLContext, eglCreateContext, (EGLDisplay, EGLConfig, EGLContext, const EGLint*))    \
  X(EGLSurface, eglCreatePbufferSurface, (EGLDisplay, EGLConfig, const EGLint*))         \
  X(EGLBoolean, eglMakeCurrent, (EGLDisplay, EGLSurface, EGLSurface, EGLContext))        \
  X(EGLBoolean, eglDestroyContext, (EGLDisplay, EGLContext))                             \
  X(EGLBoolean, eglDestroySurface, (EGLDisplay, EGLSurface))                             \
  X(EGLContext, eglGetCurrentContext, (void))                                            \
  X(EGLDisplay, eglGetCurrentDisplay, (void))                                            \
  X(EGLSurface, eglGetCurrentSurface, (EGLint))                                          \
  X(const char*, eglQueryString, (EGLDisplay, EGLint))                                   \
  X(void*, eglGetProcAddress, (const char*))

#define GLFN(X)                                                            \
  X(void, GetIntegerv, (unsigned, int*))                                   \
  X(const char*, GetString, (unsigned))                                    \
  X(unsigned, GetError, (void))                                            \
  X(unsigned, CreateShader, (unsigned))                                    \
  X(void, ShaderSource, (unsigned, int, const char* const*, const int*))   \
  X(void, CompileShader, (unsigned))                                       \
  X(void, GetShaderiv, (unsigned, unsigned, int*))                         \
  X(void, GetShaderInfoLog, (unsigned, int, int*, char*))                  \
  X(void, DeleteShader, (unsigned))                                        \
  X(unsigned, CreateProgram, (void))                                       \
  X(void, AttachShader, (unsigned, unsigned))                              \
  X(void, LinkProgram, (unsigned))                                         \
  X(void, GetProgramiv, (unsigned, unsigned, int*))                        \
  X(void, GetProgramInfoLog, (unsigned, int, int*, char*))                 \
  X(void, UseProgram, (unsigned))                                          \
  X(void, GenBuffers, (int, unsigned*))                                    \
  X(void, BindBuffer, (unsigned, unsigned))                                \
  X(void, BufferData, (unsigned, ptrdiff_t, const void*, unsigned))        \
  X(void, BufferSubData, (unsigned, ptrdiff_t, ptrdiff_t, const void*))    \
  X(void, BindBufferBase, (unsigned, unsigned, unsigned))                  \
  X(void*, MapBufferRange, (unsigned, ptrdiff_t, ptrdiff_t, unsigned))     \
  X(unsigned char, UnmapBuffer, (unsigned))                                \
  X(void, DispatchCompute, (unsigned, unsigned, unsigned))                 \
  X(void, MemoryBarrier, (unsigned))                                       \
  X(void, Flush, (void))                                                   \
  X(void, GenQueries, (int, unsigned*))                                    \
  X(void, BeginQuery, (unsigned, unsigned))                                \
  X(void, EndQuery, (unsigned))

#define DECL(ret, name, args) ret(*name) args;
static struct {
  EGLFN(DECL)
  GLFN(DECL)
  void (*GetQueryObjectui64vEXT)(unsigned, unsigned, uint64_t*);
  EGLDisplay (*eglGetPlatformDisplayEXT)(EGLenum, void*, const EGLint*);
  int loaded;
} gl;
#undef DECL

static void* mpe_gl_open(const char* const* names) {
  for (int i = 0; names[i]; i++) {
    void* h = dlopen(names[i], RTLD_NOW | RTLD_LOCAL);
    if (h) return h;
  }
  return NULL;
}

static int mpe_gl_load(void) {
  static const char* const egl_names[] = {"libEGL.so", "libEGL.so.1", NULL};
  static const char* const gles_names[] = {"libGLESv3.so", "libGLESv2.so", "libGLESv2.so.2", NULL};
  void* egl = mpe_gl_open(egl_names);
  void* gles = mpe_gl_open(gles_names);
  if (egl == NULL) return 0;
  int ok = 1;
#define LOAD_EGL(ret, name, args) ok = ok && (*(void**)&gl.name = dlsym(egl, #name)) != NULL;
  EGLFN(LOAD_EGL)
#undef LOAD_EGL
  if (!ok) return 0;
#define LOAD_GL(ret, name, args)                                       \
  *(void**)&gl.name = gles ? dlsym(gles, "gl" #name) : NULL;           \
  if (gl.name == NULL) *(void**)&gl.name = gl.eglGetProcAddress("gl" #name); \
  ok = ok && gl.name != NULL;
  GLFN(LOAD_GL)
#undef LOAD_GL
  *(void**)&gl.GetQueryObjectui64vEXT = gl.eglGetProcAddress("glGetQueryObjectui64vEXT");
  *(void**)&gl.eglGetPlatformDisplayEXT = gl.eglGetProcAddress("eglGetPlatformDisplayEXT");
  return ok;
}

/* Fixed sizes of the GPU layout. Each window's half-size complex FFT is done four-step: columns of N1 points,
   then rows of MPE_GL_N2. */
#define MPE_GL_PI 3.14159265358979323846
#define MPE_GL_N2 64
#define MPE_GL_RING_HOPS 18
#define MPE_GL_RING (MPE_GL_RING_HOPS * MPE_HOP)
#define MPE_GL_BAND_GROUP 16
#ifndef MPE_GL_NT
#define MPE_GL_NT 4
#endif
#define MPE_GL_PASSES 12
/* Passes after which the commands so far go to the GPU, as a bit mask, on the Adreno 5xx: starting it early
   saves about 0.2 ms a hop on the 530. On the Adreno 740 each flush costs CPU time and none saves any, so
   other GPUs submit once, at the read. */
#define MPE_GL_FLUSH 21

static const int mpe_gl_dil[MPE_LAYERS] = {1, 1, 2, 4, 8, 16, 32, 64};

enum { P_COL, P_ROW, P_BANDS, P_FEATURES, P_LAYER1, P_GATHER = P_LAYER1 + 7, P_FINAL, P_COUNT };

/* Offsets in floats into each buffer. */
typedef struct mpe_gl_layout {
  int mean, std, c0w, c0b, dww[7], dwb[7], pww[7], pwb[7], g, iw, ib, io, iob, nw, nb, wb, rb, pw;
  int wt, rt, gb, pb, g4, iw4;
  int win[2], tw[2], sp[2], band[2], bw, wsize;
  int ring, frames[MPE_LAYERS], h, ssize;
  int fft[2], mag[2], a7, v, proj, tsize;
  int logits, silent, feat, osize;
} mpe_gl_layout;

typedef struct mpe_gles {
  EGLDisplay dpy;
  EGLContext ctx;
  EGLSurface surf;
  unsigned prog[P_COUNT];
  unsigned buf[4];
  mpe_gl_layout at;
  int layer_group;
  uint32_t hop;
  int profile;
  unsigned query[MPE_GL_PASSES];
  double pass_ns[MPE_GL_PASSES];
  int pass_n[MPE_GL_PASSES];
  EGLDisplay saved_dpy;
  EGLContext saved_ctx;
  EGLSurface saved_draw, saved_read;
  int flush;
  int threaded, pending, result;
  pthread_t thread;
  pthread_mutex_t mu;
  pthread_cond_t cv;
  int (*job)(struct mpe_gles* t, void* arg);
  void* arg;
} mpe_gles;

static void mpe_gl_layout_init(mpe_gl_layout* L, const mpe_window* win) {
  int o = 0;
  L->mean = o, o += MPE_IN;
  L->std = o, o += MPE_IN;
  L->c0w = o, o += MPE_C * 2 * 21;
  L->c0b = o, o += MPE_C;
  for (int l = 0; l < 7; l++) {
    L->dww[l] = o, o += MPE_C * 21;
    L->dwb[l] = o, o += MPE_C;
    L->pww[l] = o, o += MPE_C * MPE_C;
    L->pwb[l] = o, o += MPE_C;
  }
  L->g = o, o += MPE_HARMONICS * MPE_C * MPE_D;
  o += MPE_D + MPE_NOTES * MPE_D; /* gather.b and note.b, folded into gb */
  L->iw = o, o += MPE_OFFSETS * MPE_D * MPE_R;
  L->ib = o, o += MPE_R;
  L->io = o, o += MPE_R * MPE_D;
  L->iob = o, o += MPE_D;
  L->nw = o, o += MPE_D;
  L->nb = o, o += MPE_D;
  o += 2 * 3 * MPE_H * MPE_D; /* gru.w and gru.r, transposed into wt and rt */
  L->wb = o, o += 3 * MPE_H;
  L->rb = o, o += 3 * MPE_H;
  L->pw = o, o += MPE_HEADS * MPE_H;
  o += MPE_HEADS + MPE_OUT; /* presence.b and presence_bias, folded into pb */
#define MPE_GL_ALIGN(x) (((x) + 3) & ~3)
  o = MPE_GL_ALIGN(o);
  L->wt = o, o += MPE_D * 3 * MPE_H;
  L->rt = o, o += MPE_H * 3 * MPE_H;
  L->g4 = o, o += MPE_HARMONICS * MPE_C * MPE_D;
  L->iw4 = o, o += MPE_OFFSETS * MPE_D * MPE_R;
  L->gb = o, o += MPE_NOTES * MPE_D;
  L->pb = o, o += MPE_GL_ALIGN(MPE_OUT);
  for (int c = 0; c < 2; c++) {
    int h = win ? win[c].nfft / 2 : 0;
    L->win[c] = o, o += MPE_GL_ALIGN(win ? win[c].len : 0);
    L->tw[c] = o, o += 2 * h;
    L->sp[c] = o, o += MPE_GL_ALIGN(2 * (h + 1));
    L->band[c] = o, o += 3 * MPE_BANDS;
  }
  L->bw = o;
  if (win)
    for (int c = 0; c < 2; c++) o += win[c].at[MPE_BANDS - 1] + win[c].count[MPE_BANDS - 1];
  L->wsize = o;
  o = 0;
  L->ring = o, o += MPE_GL_RING;
  for (int l = 0; l < MPE_LAYERS; l++) L->frames[l] = o, o += (l == 0 ? 2 : MPE_C) * 3 * MPE_BANDS;
  L->h = o, o += MPE_NOTES * MPE_H;
  L->ssize = o;
  o = 0;
  L->fft[0] = o, o += 2 * 2048;
  L->fft[1] = o, o += 2 * 8192;
  L->mag[0] = o, o += 2048 + 1;
  L->mag[1] = o, o += 8192 + 1;
  L->a7 = o, o += MPE_C * MPE_BANDS;
  L->v = o, o += MPE_NOTES * MPE_D;
  L->proj = o, o += MPE_NOTES * MPE_OFFSETS * MPE_R;
  L->tsize = o;
  L->logits = 0;
  L->silent = MPE_OUT;
  L->feat = MPE_OUT + 8;
  L->osize = L->feat + MPE_IN;
}

static const char* mpe_gl_common =
    "layout(std430, binding = 0) readonly buffer Wb { float W[]; };\n"
    "layout(std430, binding = 1) buffer Sb { uint hopc; uint pad0; uint pad1; uint pad2; float S[]; };\n"
    "layout(std430, binding = 2) buffer Tb { float T[]; };\n"
    "layout(std430, binding = 3) buffer Ob { float O[]; };\n"
    "layout(std430, binding = 4) readonly buffer W2b { vec2 W2[]; };\n"
    "layout(std430, binding = 5) readonly buffer W4b { vec4 W4[]; };\n"
    "#define SYNC memoryBarrierShared(); barrier()\n"
    "vec2 cmul(vec2 a, vec2 b) { return vec2(a.x * b.x - a.y * b.y, a.x * b.y + a.y * b.x); }\n"
    "vec2 tw(int base, int e) { return W2[(base >> 1) + e]; }\n"
    "int ring(int i) { return i >= RING ? i - RING : i; }\n"
    /* bitfieldReverse gives wrong results on the Adreno 530 driver. */
    "int brev(int x, int bits) { int r = 0; for (int b = 0; b < bits; b++) r |= ((x >> b) & 1) << (bits - 1 - b); return r; }\n";

/* Columns of both windows' four-step FFTs, the window applied on load from the sample ring; one more group
   measures the short window's variance for the silence flag. */
static const char* mpe_gl_col =
    "layout(local_size_x = 64) in;\n"
    "shared vec2 sh[N1_1];\n"
    "shared float red[64];\n"
    "void main() {\n"
    "  int g = int(gl_WorkGroupID.x), t = int(gl_LocalInvocationID.x);\n"
    "  int end = (int(hopc % uint(RING_HOPS)) + 1) * HOP;\n"
    "  if (g == 2 * N2) {\n"
    "    int start = end - LEN0 + RING;\n"
    "    float s = 0.0;\n"
    "    for (int i = t; i < LEN0; i += 64) s += S[S_RING + ring(start + i)];\n"
    "    red[t] = s;\n"
    "    for (int w = 32; w > 0; w >>= 1) { SYNC; if (t < w) red[t] += red[t + w]; }\n"
    "    SYNC;\n"
    "    float mean = red[0] / float(LEN0);\n"
    "    SYNC;\n"
    "    s = 0.0;\n"
    "    for (int i = t; i < LEN0; i += 64) { float d = S[S_RING + ring(start + i)] - mean; s += d * d; }\n"
    "    red[t] = s;\n"
    "    for (int w = 32; w > 0; w >>= 1) { SYNC; if (t < w) red[t] += red[t + w]; }\n"
    "    if (t == 0) O[O_SILENT] = red[0] / float(LEN0) < SILENCE ? 1.0 : 0.0;\n"
    "  } else {\n"
    "    bool lw = g >= N2;\n"
    "    int n2 = lw ? g - N2 : g;\n"
    "    int len = lw ? LEN1 : LEN0, n1n = lw ? N1_1 : N1_0, bits = lw ? LOG1 : LOG0;\n"
    "    int win = lw ? W_WIN1 : W_WIN0, twb = lw ? W_TW1 : W_TW0, tb = lw ? T_F1 : T_F0;\n"
    "    int start = end - len + RING;\n"
    "    for (int n1 = t; n1 < n1n; n1 += 64) {\n"
    "      int i = 2 * (N2 * n1 + n2);\n"
    "      float x0 = i < len ? S[S_RING + ring(start + i)] * W[win + i] : 0.0;\n"
    "      float x1 = i + 1 < len ? S[S_RING + ring(start + i + 1)] * W[win + i + 1] : 0.0;\n"
    "      sh[brev(n1, bits)] = vec2(x0, x1);\n"
    "    }\n"
    "    for (int lg = 0; lg < bits; lg++) {\n"
    "      SYNC;\n"
    "      int hl = 1 << lg, sh_tw = bits - lg - 1 + LOGN2;\n"
    "      for (int b = t; b < n1n / 2; b += 64) {\n"
    "        int k = b & (hl - 1), a = ((b >> lg) << (lg + 1)) + k;\n"
    "        vec2 x = cmul(sh[a + hl], tw(twb, k << sh_tw)), y = sh[a];\n"
    "        sh[a] = y + x;\n"
    "        sh[a + hl] = y - x;\n"
    "      }\n"
    "    }\n"
    "    SYNC;\n"
    "    for (int k1 = t; k1 < n1n; k1 += 64) {\n"
    "      vec2 y = cmul(sh[k1], tw(twb, n2 * k1));\n"
    "      int at = tb + 2 * (k1 * N2 + n2);\n"
    "      T[at] = y.x;\n"
    "      T[at + 1] = y.y;\n"
    "    }\n"
    "  }\n"
    "}\n";

/* Rows of both four-step FFTs, bin k1 + N1 k2 at row k1, column k2. A group takes rows k1 and N1 - k1, which hold
   every bin's mirror h - k, so it also untangles the real spectrum and writes each bin's magnitude. */
static const char* mpe_gl_row =
    "layout(local_size_x = 128) in;\n"
    "shared vec2 sh[2 * N2];\n"
    "void main() {\n"
    "  int g = int(gl_WorkGroupID.x), t = int(gl_LocalInvocationID.x);\n"
    "  bool lw = g > N1_0 / 2;\n"
    "  int j = lw ? g - N1_0 / 2 - 1 : g, n1n = lw ? N1_1 : N1_0, bits = lw ? LOG1 : LOG0;\n"
    "  int twb = lw ? W_TW1 : W_TW0, sp = lw ? W_SP1 : W_SP0, mb = lw ? T_M1 : T_M0;\n"
    "  int side = t >> LOGN2, i = t & (N2 - 1), k1 = side == 0 ? j : (n1n - j) & (n1n - 1), base = side * N2;\n"
    "  int at = (lw ? T_F1 : T_F0) + 2 * (k1 * N2 + i);\n"
    "  sh[base + brev(i, LOGN2)] = vec2(T[at], T[at + 1]);\n"
    "  for (int lg = 0; lg < LOGN2; lg++) {\n"
    "    SYNC;\n"
    "    int hl = 1 << lg;\n"
    "    if (i < N2 / 2) {\n"
    "      int k = i & (hl - 1), a = base + ((i >> lg) << (lg + 1)) + k;\n"
    "      vec2 x = cmul(sh[a + hl], tw(twb, k << (LOGN2 - lg - 1 + bits))), y = sh[a];\n"
    "      sh[a] = y + x;\n"
    "      sh[a + hl] = y - x;\n"
    "    }\n"
    "  }\n"
    "  SYNC;\n"
    "  int k = k1 + n1n * i, other = ((n1n - k1) & (n1n - 1)) == k1 ? base : N2 - base;\n"
    "  vec2 z = sh[base + i], q = sh[other + (k1 == 0 ? (N2 - i) & (N2 - 1) : N2 - 1 - i)];\n"
    "  q.y = -q.y;\n"
    "  vec2 e = 0.5 * (z + q), o = vec2(0.5 * (z.y - q.y), -0.5 * (z.x - q.x)), w = tw(sp, k);\n"
    "  vec2 x = vec2(e.x + w.x * o.x - w.y * o.y, e.y + w.x * o.y + w.y * o.x);\n"
    "  T[mb + k] = sqrt(x.x * x.x + x.y * x.y);\n"
    "}\n";

/* Band features (from the magnitudes, or as uploaded), standardised into layer 0's frame, then layer 0. Each
   group recomputes the three bands either side it needs. */
static const char* mpe_gl_bands =
    "layout(local_size_x = 128) in;\n"
    "#define BX (BG + 6)\n"
    "shared float xs[2 * BX];\n"
    "shared float wc[C * 2 * 21 + C];\n"
    "float band(int c, int f) {\n"
    "  int base = c == 0 ? W_BAND0 : W_BAND1, mb = c == 0 ? T_M0 : T_M1;\n"
    "  int first = int(W[base + f]), n = int(W[base + BANDS + f]), at = int(W[base + 2 * BANDS + f]);\n"
    "  float a = 0.0;\n"
    "  for (int j = 0; j < n; j++) a += W[at + j] * T[mb + first + j];\n"
    "  return log(1.0 + GAIN * a);\n"
    "}\n"
    "void main() {\n"
    "  int g = int(gl_WorkGroupID.x), t = int(gl_LocalInvocationID.x);\n"
    "  int f0 = g * BG, cur = int(hopc % 3u), s0 = (cur + 1) % 3, s1 = (cur + 2) % 3;\n"
    "  for (int e = t; e < C * 2 * 21 + C; e += 128) wc[e] = W[W_C0W + e];\n"
    "  for (int e = t; e < 2 * BX; e += 128) {\n"
    "    int c = e / BX, j = e % BX, f = f0 - 3 + j;\n"
    "    bool core = j >= 3 && j < BG + 3;\n"
    "    float v = 0.0;\n"
    "    if (f >= 0 && f < BANDS) {\n"
    "#ifdef FROM_FEATURES\n"
    "      float x = O[O_FEAT + c * BANDS + f];\n"
    "#else\n"
    "      float x = band(c, f);\n"
    "      if (core) O[O_FEAT + c * BANDS + f] = x;\n"
    "#endif\n"
    "      v = (x - W[W_MEAN + c * BANDS + f]) / W[W_STD + c * BANDS + f];\n"
    "      if (core) S[S_L0 + (c * 3 + cur) * BANDS + f] = v;\n"
    "    }\n"
    "    xs[e] = v;\n"
    "  }\n"
    "  SYNC;\n"
    "  for (int e = t; e < C * BG; e += 128) {\n"
    "    int o = e / BG, fi = e % BG, f = f0 + fi;\n"
    "    if (f >= BANDS) continue;\n"
    "    float acc = wc[C * 2 * 21 + o];\n"
    "    for (int i = 0; i < 2; i++) {\n"
    "      int wb = (o * 2 + i) * 21, r0 = S_L0 + (i * 3 + s0) * BANDS, r1 = S_L0 + (i * 3 + s1) * BANDS;\n"
    "      for (int k = 0; k < 7; k++) {\n"
    "        int ff = f + k - 3;\n"
    "        if (ff >= 0 && ff < BANDS) acc += wc[wb + k] * S[r0 + ff] + wc[wb + 7 + k] * S[r1 + ff];\n"
    "        acc += wc[wb + 14 + k] * xs[i * BX + fi + k];\n"
    "      }\n"
    "    }\n"
    "    S[S_L1 + (o * 3 + cur) * BANDS + f] = max(acc, 0.0);\n"
    "  }\n"
    "}\n";

/* One dilated depthwise plus pointwise layer with its residual, BL bands by every channel per group, the
   layer's weights staged once per group. */
static const char* mpe_gl_layer =
    "layout(local_size_x = LX) in;\n"
    "shared float ys[LX];\n"
    "shared float wd[C * 21];\n"
    "shared float wp[C * C];\n"
    "shared float wbias[2 * C];\n"
    "void main() {\n"
    "  int g = int(gl_WorkGroupID.x), t = int(gl_LocalInvocationID.x);\n"
    "  for (int e = t; e < C * 21; e += LX) wd[e] = W[W_DWW + e];\n"
    "  for (int e = t; e < C * C; e += LX) wp[e] = W[W_PWW + e];\n"
    "  if (t < 2 * C) wbias[t] = t < C ? W[W_DWB + t] : W[W_PWB + t - C];\n"
    "  int c = t / BL, fi = t % BL, f = g * BL + fi;\n"
    "  int cur = int(hopc % 3u), s0 = (cur + 1) % 3, s1 = (cur + 2) % 3;\n"
    "  int r0 = S_IN + (c * 3 + s0) * BANDS, r1 = S_IN + (c * 3 + s1) * BANDS, r2 = S_IN + (c * 3 + cur) * BANDS;\n"
    "  SYNC;\n"
    "  float y = 0.0;\n"
    "  if (f < BANDS) {\n"
    "    y = wbias[c];\n"
    "    int wb = c * 21;\n"
    "    for (int k = 0; k < 7; k++) {\n"
    "      int ff = f + (k - 3) * DIL;\n"
    "      if (ff >= 0 && ff < BANDS) y += wd[wb + k] * S[r0 + ff] + wd[wb + 7 + k] * S[r1 + ff] + wd[wb + 14 + k] * S[r2 + ff];\n"
    "    }\n"
    "  }\n"
    "  ys[t] = y;\n"
    "  SYNC;\n"
    "  if (f < BANDS) {\n"
    "    float acc = wbias[C + c];\n"
    "    for (int i = 0; i < C; i++) acc += wp[c * C + i] * ys[i * BL + fi];\n"
    "    float res = S[r2 + f] + max(acc, 0.0);\n"
    "#ifdef LAST\n"
    "    T[T_A7 + c * BANDS + f] = res;\n"
    "#else\n"
    "    S[S_OUT + (c * 3 + cur) * BANDS + f] = res;\n"
    "#endif\n"
    "  }\n"
    "}\n";

/* Harmonic gather for NT notes per group, four features per invocation and eight slices of the sum side by
   side; then each note's projection on every interval tap (v[q] iw[k]), while v is at hand, so the next pass
   only adds them up. */
static const char* mpe_gl_gather =
    "layout(local_size_x = 128) in;\n"
    "#define K (HARMONICS * C)\n"
    "#define KQ (K / 8)\n"
    "shared float as[NT * K];\n"
    "shared vec4 part[8 * NT * 16];\n"
    "shared float vs[NT * D];\n"
    "void main() {\n"
    "  int p0 = int(gl_WorkGroupID.x) * NT, t = int(gl_LocalInvocationID.x);\n"
    "  for (int e = t; e < NT * K; e += 128) {\n"
    "    int n = e / K, k = e % K, band = HARM[k / C] + 3 * (p0 + n);\n"
    "    as[e] = p0 + n < NOTES && band >= 0 && band < BANDS ? T[T_A7 + (k % C) * BANDS + band] : 0.0;\n"
    "  }\n"
    "  SYNC;\n"
    "  {\n"
    "    int d4 = t & 15, q = t >> 4;\n"
    "    vec4 acc[NT];\n"
    "    for (int n = 0; n < NT; n++) acc[n] = vec4(0.0);\n"
    "    for (int k = q * KQ; k < q * KQ + KQ; k++) {\n"
    "      vec4 w = W4[(W_G4 >> 2) + k * 16 + d4];\n"
    "      for (int n = 0; n < NT; n++) acc[n] += as[n * K + k] * w;\n"
    "    }\n"
    "    for (int n = 0; n < NT; n++) part[(q * NT + n) * 16 + d4] = acc[n];\n"
    "  }\n"
    "  SYNC;\n"
    "  if (t < NT * 16) {\n"
    "    int n = t >> 4, d4 = t & 15, p = p0 + n;\n"
    "    vec4 v = vec4(0.0);\n"
    "    if (p < NOTES) {\n"
    "      v = W4[(W_GB >> 2) + p * 16 + d4];\n"
    "      for (int q = 0; q < 8; q++) v += part[(q * NT + n) * 16 + d4];\n"
    "      v = max(v, 0.0);\n"
    "      for (int i = 0; i < 4; i++) T[T_V + p * D + d4 * 4 + i] = v[i];\n"
    "    }\n"
    "    for (int i = 0; i < 4; i++) vs[n * D + d4 * 4 + i] = v[i];\n"
    "  }\n"
    "  SYNC;\n"
    "  int kr = t % 60, dp = t / 60, k = kr >> 2, r4 = kr & 3;\n"
    "  vec4 a[NT];\n"
    "  for (int n = 0; n < NT; n++) a[n] = vec4(0.0);\n"
    "  if (dp < 2)\n"
    "    for (int d = dp * 32; d < dp * 32 + 32; d++) {\n"
    "      vec4 w = W4[(W_IW4 >> 2) + (k * D + d) * 4 + r4];\n"
    "      for (int n = 0; n < NT; n++) a[n] += vs[n * D + d] * w;\n"
    "    }\n"
    "  if (dp == 1)\n"
    "    for (int n = 0; n < NT; n++) part[n * 60 + kr] = a[n];\n"
    "  SYNC;\n"
    "  if (dp == 0)\n"
    "    for (int n = 0; n < NT; n++) {\n"
    "      int p = p0 + n;\n"
    "      if (p >= NOTES) continue;\n"
    "      vec4 r = a[n] + part[n * 60 + kr];\n"
    "      for (int i = 0; i < 4; i++) T[T_P + (p * 15 + k) * R + r4 * 4 + i] = r[i];\n"
    "    }\n"
    "}\n";

/* Interval mixing from the projections, LayerNorm, GRU and presence head for NT notes per group. */
static const char* mpe_gl_final =
    "layout(local_size_x = 256) in;\n"
    "shared float mr[NT * R];\n"
    "shared float us[NT * D];\n"
    "shared float hs[NT * H];\n"
    "shared vec4 acc4[NT * 64];\n"
    "shared float red[2 * NT * D];\n"
    "const int OFFS[15] = int[15](0, 1, -1, 2, -2, 5, -5, 7, -7, 12, -12, 19, -19, 24, -24);\n"
    "float sigm(float x) { return 1.0 / (1.0 + exp(-x)); }\n"
    "float th(float x) { float e = exp(-2.0 * abs(x)); return sign(x) * (1.0 - e) / (1.0 + e); }\n"
    "void main() {\n"
    "  int p0 = int(gl_WorkGroupID.x) * NT, t = int(gl_LocalInvocationID.x);\n"
    "  if (t < NT * R) {\n"
    "    int n = t >> 4, r = t & 15, p = p0 + n;\n"
    "    float m = W[W_IB + r];\n"
    "    if (p < NOTES)\n"
    "      for (int k = 0; k < 15; k++) {\n"
    "        int q = p + OFFS[k];\n"
    "        if (q >= 0 && q < NOTES) m += T[T_P + (q * 15 + k) * R + r];\n"
    "      }\n"
    "    mr[t] = max(m, 0.0);\n"
    "  }\n"
    "  for (int e = t; e < NT * H; e += 256) hs[e] = p0 + e / H < NOTES ? S[S_H + p0 * H + e] : 0.0;\n"
    "  SYNC;\n"
    "  for (int e = t; e < NT * D; e += 256) {\n"
    "    int n = e / D, d = e % D, p = min(p0 + n, NOTES - 1);\n"
    "    float u = T[T_V + p * D + d] + W[W_IOB + d];\n"
    "    for (int r = 0; r < R; r++) u += mr[n * R + r] * W[W_IO + r * D + d];\n"
    "    us[e] = u;\n"
    "  }\n"
    "  SYNC;\n"
    "  if (t < NT * D) { float u = us[t]; red[t] = u; red[NT * D + t] = u * u; }\n"
    "  for (int w = D / 2; w > 0; w >>= 1) {\n"
    "    SYNC;\n"
    "    if (t < NT * D && (t & (D - 1)) < w) { red[t] += red[t + w]; red[NT * D + t] += red[NT * D + t + w]; }\n"
    "  }\n"
    "  SYNC;\n"
    "  if (t < NT * D) {\n"
    "    int n = t / D, d = t % D;\n"
    "    float mu = red[n * D] / float(D), var = max(red[NT * D + n * D] / float(D) - mu * mu, 0.0);\n"
    "    us[t] = (us[t] - mu) * (1.0 / sqrt(var + 1e-5)) * W[W_NW + d] + W[W_NB + d];\n"
    "  }\n"
    "  SYNC;\n"
    "  int j4 = t % 48, cp = t / 48, gate = j4 >> 4, jj = j4 & 15;\n"
    "  vec4 gi[NT], gh[NT];\n"
    "  for (int n = 0; n < NT; n++) { gi[n] = vec4(0.0); gh[n] = vec4(0.0); }\n"
    "  if (cp < 4)\n"
    "    for (int c = cp * 16; c < cp * 16 + 16; c++) {\n"
    "      vec4 wi = W4[(W_WT >> 2) + c * 48 + j4], wr = W4[(W_RT >> 2) + c * 48 + j4];\n"
    "      for (int n = 0; n < NT; n++) { gi[n] += us[n * D + c] * wi; gh[n] += hs[n * H + c] * wr; }\n"
    "    }\n"
    "  for (int round = 0; round < 4; round++) {\n"
    "    if (cp == round)\n"
    "      for (int n = 0; n < NT; n++) {\n"
    "        int a = n * 64 + (gate < 2 ? gate * 16 : 32) + jj;\n"
    "        vec4 x = gate < 2 ? gi[n] + gh[n] : gi[n];\n"
    "        acc4[a] = round == 0 ? x : acc4[a] + x;\n"
    "        if (gate == 2) acc4[a + 16] = round == 0 ? gh[n] : acc4[a + 16] + gh[n];\n"
    "      }\n"
    "    SYNC;\n"
    "  }\n"
    "  for (int e = t; e < NT * H; e += 256) {\n"
    "    int n = e / H, j = e % H, b = n * 64 + (j >> 2), c = j & 3;\n"
    "    float z = sigm(acc4[b][c] + W[W_WB + j] + W[W_RB + j]);\n"
    "    float rr = sigm(acc4[b + 16][c] + W[W_WB + H + j] + W[W_RB + H + j]);\n"
    "    float x = th(acc4[b + 32][c] + W[W_WB + 2 * H + j] + rr * (acc4[b + 48][c] + W[W_RB + 2 * H + j]));\n"
    "    float h1 = x + z * (hs[e] - x);\n"
    "    if (p0 + n < NOTES) S[S_H + p0 * H + e] = h1;\n"
    "    us[e] = h1;\n"
    "  }\n"
    "  SYNC;\n"
    "  if (t < NT * HEADS * 8) {\n"
    "    int n = t / (HEADS * 8), j = (t / 8) % HEADS, q = t & 7;\n"
    "    float s = 0.0;\n"
    "    for (int c = q * 8; c < q * 8 + 8; c++) s += W[W_PW + j * H + c] * us[n * H + c];\n"
    "    red[t] = s;\n"
    "  }\n"
    "  SYNC;\n"
    "  if (t < NT * HEADS && p0 + t / HEADS < NOTES) {\n"
    "    int n = t / HEADS, j = t % HEADS, p = p0 + n;\n"
    "    float s = W[W_PB + p * HEADS + j];\n"
    "    for (int q = 0; q < 8; q++) s += red[t * 8 + q];\n"
    "    O[O_LOGITS + p * HEADS + j] = s;\n"
    "  }\n"
    "  if (p0 == 0 && t == 0) hopc = hopc + 1u;\n"
    "}\n";

static unsigned mpe_gl_program(const char* defines, const char* body) {
  const char* src[3] = {defines, mpe_gl_common, body};
  unsigned sh = gl.CreateShader(GL_COMPUTE_SHADER);
  if (sh == 0) return 0;
  gl.ShaderSource(sh, 3, src, NULL);
  gl.CompileShader(sh);
  int ok = 0;
  char log[2048];
  gl.GetShaderiv(sh, GL_COMPILE_STATUS, &ok);
  if (!ok) {
    gl.GetShaderInfoLog(sh, sizeof(log), NULL, log);
    MPE_LOG("compile failed: %s\n", log);
    gl.DeleteShader(sh);
    return 0;
  }
  unsigned p = gl.CreateProgram();
  gl.AttachShader(p, sh);
  gl.LinkProgram(p);
  gl.DeleteShader(sh);
  gl.GetProgramiv(p, GL_LINK_STATUS, &ok);
  if (!ok) {
    gl.GetProgramInfoLog(p, sizeof(log), NULL, log);
    MPE_LOG("link failed: %s\n", log);
    return 0;
  }
  return p;
}

static int mpe_gl_programs(mpe_gles* t) {
  const mpe_gl_layout* L = &t->at;
  char base[4096];
  int n = snprintf(
      base, sizeof(base),
      "#version 310 es\n"
      "#define BANDS %d\n#define C %d\n#define D %d\n#define R %d\n#define H %d\n#define NOTES %d\n"
      "#define HEADS %d\n#define HARMONICS %d\n#define HOP %d\n#define RING %d\n#define RING_HOPS %d\n"
      "#define LEN0 %d\n#define LEN1 %d\n#define H0 2048\n#define H1 8192\n#define N2 %d\n#define LOGN2 6\n"
      "#define N1_0 32\n#define N1_1 128\n#define LOG0 5\n#define LOG1 7\n#define BG %d\n#define BL %d\n#define LX %d\n#define NT %d\n"
      "#define GAIN %.1f\n#define SILENCE %.9e\n"
      "#define W_MEAN %d\n#define W_STD %d\n#define W_C0W %d\n#define W_C0B %d\n#define W_G %d\n#define W_GB %d\n"
      "#define W_IW %d\n#define W_IB %d\n#define W_IO %d\n#define W_IOB %d\n#define W_NW %d\n#define W_NB %d\n"
      "#define W_G4 %d\n#define W_IW4 %d\n#define T_P %d\n#define W_WT %d\n#define W_RT %d\n#define W_WB %d\n#define W_RB %d\n#define W_PW %d\n#define W_PB %d\n"
      "#define W_WIN0 %d\n#define W_WIN1 %d\n#define W_TW0 %d\n#define W_TW1 %d\n#define W_SP0 %d\n#define W_SP1 %d\n"
      "#define W_BAND0 %d\n#define W_BAND1 %d\n"
      "#define S_RING %d\n#define S_L0 %d\n#define S_L1 %d\n#define S_H %d\n"
      "#define T_F0 %d\n#define T_F1 %d\n#define T_M0 %d\n#define T_M1 %d\n#define T_A7 %d\n#define T_V %d\n"
      "#define O_LOGITS %d\n#define O_SILENT %d\n#define O_FEAT %d\n",
      MPE_BANDS, MPE_C, MPE_D, MPE_R, MPE_H, MPE_NOTES, MPE_HEADS, MPE_HARMONICS, MPE_HOP, MPE_GL_RING,
      MPE_GL_RING_HOPS, MPE_SHORT_LEN, MPE_LONG_LEN, MPE_GL_N2, MPE_GL_BAND_GROUP, t->layer_group, MPE_C * t->layer_group, MPE_GL_NT, MPE_GAIN,
      MPE_SILENCE, L->mean, L->std, L->c0w, L->c0b, L->g, L->gb, L->iw, L->ib, L->io, L->iob, L->nw, L->nb, L->g4, L->iw4, L->proj, L->wt,
      L->rt, L->wb, L->rb, L->pw, L->pb, L->win[0], L->win[1], L->tw[0], L->tw[1], L->sp[0], L->sp[1], L->band[0],
      L->band[1], L->ring, L->frames[0], L->frames[1], L->h, L->fft[0], L->fft[1], L->mag[0], L->mag[1], L->a7, L->v, L->logits,
      L->silent, L->feat);
  n += snprintf(base + n, sizeof(base) - (size_t)n, "const int HARM[%d] = int[%d](", MPE_HARMONICS, MPE_HARMONICS);
  for (int i = 0; i < MPE_HARMONICS; i++) {
    double h = i == 0 ? 0.5 : i == 1 ? 1 : i == 2 ? 1.5 : i - 1;
    n += snprintf(base + n, sizeof(base) - (size_t)n, "%s%d", i ? ", " : "", 1 + (int)floor(36 * log2(h) + 0.5));
  }
  snprintf(base + n, sizeof(base) - (size_t)n, ");\n");
  char defs[5120];
  t->prog[P_COL] = mpe_gl_program(base, mpe_gl_col);
  t->prog[P_ROW] = mpe_gl_program(base, mpe_gl_row);
  t->prog[P_BANDS] = mpe_gl_program(base, mpe_gl_bands);
  snprintf(defs, sizeof(defs), "%s#define FROM_FEATURES\n", base);
  t->prog[P_FEATURES] = mpe_gl_program(defs, mpe_gl_bands);
  for (int l = 1; l < MPE_LAYERS; l++) {
    snprintf(defs, sizeof(defs),
             "%s#define DIL %d\n#define S_IN %d\n#define S_OUT %d\n#define W_DWW %d\n#define W_DWB %d\n"
             "#define W_PWW %d\n#define W_PWB %d\n%s",
             base, mpe_gl_dil[l], L->frames[l], l + 1 < MPE_LAYERS ? L->frames[l + 1] : 0, L->dww[l - 1],
             L->dwb[l - 1], L->pww[l - 1], L->pwb[l - 1], l + 1 < MPE_LAYERS ? "" : "#define LAST\n");
    t->prog[P_LAYER1 + l - 1] = mpe_gl_program(defs, mpe_gl_layer);
  }
  t->prog[P_GATHER] = mpe_gl_program(base, mpe_gl_gather);
  t->prog[P_FINAL] = mpe_gl_program(base, mpe_gl_final);
  for (int i = 0; i < P_COUNT; i++)
    if (t->prog[i] == 0) return 0;
  return 1;
}

static int mpe_gl_has(const char* list, const char* name) {
  size_t n = strlen(name);
  for (const char* p = list; p && (p = strstr(p, name)) != NULL; p += n)
    if ((p == list || p[-1] == ' ') && (p[n] == ' ' || p[n] == 0)) return 1;
  return 0;
}

static void mpe_gl_release(mpe_gles* t) {
  if (t->saved_ctx != NULL)
    gl.eglMakeCurrent(t->saved_dpy, t->saved_draw, t->saved_read, t->saved_ctx);
  else
    gl.eglMakeCurrent(t->dpy, NULL, NULL, NULL);
}

static int mpe_gl_acquire(mpe_gles* t) {
  t->saved_ctx = gl.eglGetCurrentContext();
  if (t->saved_ctx == t->ctx) {
    t->saved_ctx = NULL;
    return 1;
  }
  if (t->saved_ctx != NULL) {
    t->saved_dpy = gl.eglGetCurrentDisplay();
    t->saved_draw = gl.eglGetCurrentSurface(EGL_DRAW);
    t->saved_read = gl.eglGetCurrentSurface(EGL_READ);
  }
  if (gl.eglMakeCurrent(t->dpy, t->surf, t->surf, t->ctx)) return 1;
  t->saved_ctx = NULL;
  return 0;
}

/* A headless context of its own: surfaceless where EGL allows it, else a 1x1 pbuffer. The display is shared
   with whoever else uses EGL in the process, so it is never terminated. */
static int mpe_gl_context(mpe_gles* t) {
  const char* client = gl.eglQueryString(NULL, EGL_EXTENSIONS);
  t->dpy = NULL;
#if !defined(__ANDROID__)
  if (gl.eglGetPlatformDisplayEXT && mpe_gl_has(client, "EGL_MESA_platform_surfaceless"))
    t->dpy = gl.eglGetPlatformDisplayEXT(EGL_PLATFORM_SURFACELESS_MESA, NULL, NULL);
#else
  (void)client;
#endif
  if (t->dpy == NULL) t->dpy = gl.eglGetDisplay(NULL);
  if (t->dpy == NULL || !gl.eglInitialize(t->dpy, NULL, NULL) || !gl.eglBindAPI(EGL_OPENGL_ES_API)) return 0;
  int surfaceless = mpe_gl_has(gl.eglQueryString(t->dpy, EGL_EXTENSIONS), "EGL_KHR_surfaceless_context");
  EGLint attribs[] = {EGL_RENDERABLE_TYPE, EGL_OPENGL_ES3_BIT, EGL_SURFACE_TYPE, surfaceless ? 0 : EGL_PBUFFER_BIT,
                      EGL_NONE};
  EGLConfig config;
  EGLint count = 0;
  if (!gl.eglChooseConfig(t->dpy, attribs, &config, 1, &count) || count < 1) return 0;
  const EGLint version[] = {EGL_CONTEXT_MAJOR_VERSION, 3, EGL_CONTEXT_MINOR_VERSION, 1, EGL_NONE};
  const EGLint plain[] = {EGL_CONTEXT_MAJOR_VERSION, 3, EGL_NONE};
  t->ctx = gl.eglCreateContext(t->dpy, config, NULL, version);
  if (t->ctx == NULL) t->ctx = gl.eglCreateContext(t->dpy, config, NULL, plain);
  if (t->ctx == NULL) return 0;
  if (!surfaceless) {
    const EGLint size[] = {EGL_WIDTH, 1, EGL_HEIGHT, 1, EGL_NONE};
    t->surf = gl.eglCreatePbufferSurface(t->dpy, config, size);
    if (t->surf == NULL) return 0;
  }
  if (!mpe_gl_acquire(t)) return 0;
  int major = 0, minor = 0;
  const char* v = gl.GetString(GL_VERSION);
  int ok = v != NULL && sscanf(v, "OpenGL ES %d.%d", &major, &minor) == 2 && (major > 3 || (major == 3 && minor >= 1));
  int inv = 0;
  if (ok) gl.GetIntegerv(GL_MAX_COMPUTE_WORK_GROUP_INVOCATIONS, &inv);
  int blocks = 0;
  if (ok) gl.GetIntegerv(GL_MAX_COMPUTE_SHADER_STORAGE_BLOCKS, &blocks);
  t->layer_group = inv >= MPE_C * 16 ? 16 : inv >= MPE_C * 8 ? 8 : 4;
  return ok && inv >= 256 && blocks >= 6;
}

static const unsigned mpe_gl_groups[P_COUNT] = {
    2 * MPE_GL_N2 + 1, 32 / 2 + 1 + 128 / 2 + 1, (MPE_BANDS + MPE_GL_BAND_GROUP - 1) / MPE_GL_BAND_GROUP,
    (MPE_BANDS + MPE_GL_BAND_GROUP - 1) / MPE_GL_BAND_GROUP};

/* Dispatches from first to the end of the step, a storage barrier between each, one timer query per pass
   when profiling. */
static void mpe_gl_run(mpe_gles* t, int from_samples) {
  int pass = from_samples ? 0 : 2;
  for (int p = from_samples ? P_COL : P_FEATURES; p < P_COUNT; p++) {
    if (from_samples && p == P_FEATURES) continue;
    unsigned groups = p < P_LAYER1 ? mpe_gl_groups[p]
                      : p < P_GATHER ? (unsigned)((MPE_BANDS + t->layer_group - 1) / t->layer_group)
                                     : (MPE_NOTES + MPE_GL_NT - 1) / MPE_GL_NT;
    if (t->profile) gl.BeginQuery(GL_TIME_ELAPSED, t->query[pass]);
    gl.UseProgram(t->prog[p]);
    gl.DispatchCompute(groups, 1, 1);
    gl.MemoryBarrier(p == P_FINAL ? GL_SHADER_STORAGE_BARRIER_BIT | GL_BUFFER_UPDATE_BARRIER_BIT
                                  : GL_SHADER_STORAGE_BARRIER_BIT);
    if (t->profile) gl.EndQuery(GL_TIME_ELAPSED);
    if ((t->flush >> pass) & 1) gl.Flush();
    pass++;
  }
}

static int mpe_gl_read(mpe_gles* t, float* logits, int* silent, int from_samples) {
  gl.BindBuffer(GL_SHADER_STORAGE_BUFFER, t->buf[3]);
  int n = from_samples ? MPE_OUT + 1 : MPE_OUT;
  const float* o = (const float*)gl.MapBufferRange(GL_SHADER_STORAGE_BUFFER, 0, (ptrdiff_t)sizeof(float) * n,
                                                   GL_MAP_READ_BIT);
  if (o == NULL) return 0;
  memcpy(logits, o, sizeof(float) * MPE_OUT);
  if (silent) *silent = o[MPE_OUT] != 0;
  gl.UnmapBuffer(GL_SHADER_STORAGE_BUFFER);
  if (t->profile && gl.GetQueryObjectui64vEXT)
    for (int i = from_samples ? 0 : 2; i < MPE_GL_PASSES; i++) {
      uint64_t ns = 0;
      gl.GetQueryObjectui64vEXT(t->query[i], GL_QUERY_RESULT, &ns);
      t->pass_ns[i] += (double)ns;
      t->pass_n[i]++;
    }
  return gl.GetError() == 0;
}

/* Everything GL runs on the backend's own thread, its context current there for good: making a context
   current and releasing it costs about 0.3 ms a hop on the Adreno 530, and a Dart isolate may move between
   threads, so the caller's thread cannot keep it. */
typedef int (*mpe_gl_job)(mpe_gles* t, void* arg);

static void* mpe_gl_worker(void* arg) {
  mpe_gles* t = (mpe_gles*)arg;
  pthread_mutex_lock(&t->mu);
  for (;;) {
    while (!t->pending) pthread_cond_wait(&t->cv, &t->mu);
    mpe_gl_job job = t->job;
    void* job_arg = t->arg;
    pthread_mutex_unlock(&t->mu);
    int r = job ? job(t, job_arg) : 0;
    pthread_mutex_lock(&t->mu);
    t->result = r;
    t->pending = 0;
    pthread_cond_broadcast(&t->cv);
    if (job == NULL) break;
  }
  pthread_mutex_unlock(&t->mu);
  return NULL;
}

static int mpe_gl_call(mpe_gles* t, mpe_gl_job job, void* arg) {
  pthread_mutex_lock(&t->mu);
  t->job = job;
  t->arg = arg;
  t->pending = 1;
  pthread_cond_broadcast(&t->cv);
  while (t->pending) pthread_cond_wait(&t->cv, &t->mu);
  int r = t->result;
  pthread_mutex_unlock(&t->mu);
  return r;
}

typedef struct {
  const float* in;
  float* logits;
  int* silent;
} mpe_gl_step_args;

static int job_step_samples(mpe_gles* t, void* arg) {
  mpe_gl_step_args* a = (mpe_gl_step_args*)arg;
  gl.BindBuffer(GL_SHADER_STORAGE_BUFFER, t->buf[1]);
  size_t at = 16 + sizeof(float) * ((size_t)t->at.ring + (size_t)(t->hop % MPE_GL_RING_HOPS) * MPE_HOP);
  gl.BufferSubData(GL_SHADER_STORAGE_BUFFER, (ptrdiff_t)at, sizeof(float) * MPE_HOP, a->in);
  mpe_gl_run(t, 1);
  int ok = mpe_gl_read(t, a->logits, a->silent, 1);
  if (ok) t->hop++;
  return ok;
}

static int job_step(mpe_gles* t, void* arg) {
  mpe_gl_step_args* a = (mpe_gl_step_args*)arg;
  gl.BindBuffer(GL_SHADER_STORAGE_BUFFER, t->buf[3]);
  gl.BufferSubData(GL_SHADER_STORAGE_BUFFER, (ptrdiff_t)sizeof(float) * t->at.feat, sizeof(float) * MPE_IN, a->in);
  mpe_gl_run(t, 0);
  int ok = mpe_gl_read(t, a->logits, NULL, 0);
  if (ok) t->hop++;
  return ok;
}

static int gles_step_samples(void* ctx, const float* hop, float* logits, int* silent) {
  mpe_gl_step_args a = {hop, logits, silent};
  return mpe_gl_call((mpe_gles*)ctx, job_step_samples, &a);
}

static int gles_step(void* ctx, const float* x, float* logits) {
  mpe_gl_step_args a = {x, logits, NULL};
  return mpe_gl_call((mpe_gles*)ctx, job_step, &a);
}

typedef struct {
  int buf, offset, n;
  float* data;
} mpe_gl_copy_args;

static int job_copy_out(mpe_gles* t, void* arg) {
  mpe_gl_copy_args* a = (mpe_gl_copy_args*)arg;
  gl.BindBuffer(GL_SHADER_STORAGE_BUFFER, t->buf[a->buf]);
  const float* p = (const float*)gl.MapBufferRange(GL_SHADER_STORAGE_BUFFER, (ptrdiff_t)sizeof(float) * a->offset,
                                                   (ptrdiff_t)sizeof(float) * a->n, GL_MAP_READ_BIT);
  if (p == NULL) {
    memset(a->data, 0, sizeof(float) * (size_t)a->n);
    return 0;
  }
  memcpy(a->data, p, sizeof(float) * (size_t)a->n);
  gl.UnmapBuffer(GL_SHADER_STORAGE_BUFFER);
  return 1;
}

static int job_copy_in(mpe_gles* t, void* arg) {
  mpe_gl_copy_args* a = (mpe_gl_copy_args*)arg;
  gl.BindBuffer(GL_SHADER_STORAGE_BUFFER, t->buf[a->buf]);
  gl.BufferSubData(GL_SHADER_STORAGE_BUFFER, (ptrdiff_t)sizeof(float) * a->offset, (ptrdiff_t)sizeof(float) * a->n,
                   a->data);
  return gl.GetError() == 0;
}

static void gles_features(void* ctx, float* x) {
  mpe_gles* t = (mpe_gles*)ctx;
  mpe_gl_copy_args a = {3, t->at.feat, MPE_IN, x};
  mpe_gl_call(t, job_copy_out, &a);
}

/* The state buffer after its 4-word header, from the ring on. */
static float* mpe_gl_state_copy(mpe_gles* t) {
  float* s = (float*)malloc(sizeof(float) * (size_t)t->at.ssize);
  mpe_gl_copy_args a = {1, 4, t->at.ssize, s};
  if (s) mpe_gl_call(t, job_copy_out, &a);
  return s;
}

static void gles_history(void* ctx, float* out) {
  mpe_gles* t = (mpe_gles*)ctx;
  float* s = mpe_gl_state_copy(t);
  if (s == NULL) return;
  int end = (int)(t->hop % MPE_GL_RING_HOPS) * MPE_HOP;
  for (int i = 0; i < MPE_KEEP_SAMPLES; i++)
    out[i] = s[t->at.ring + (end - MPE_KEEP_SAMPLES + i + MPE_GL_RING) % MPE_GL_RING];
  free(s);
}

/* Frame slots rotate with the hop: the next step writes slot hop % 3. */
static void gles_get_state(void* ctx, float* state) {
  mpe_gles* t = (mpe_gles*)ctx;
  float* s = mpe_gl_state_copy(t);
  if (s == NULL) return;
  const int older = (int)((t->hop + 1) % 3), newer = (int)((t->hop + 2) % 3);
  float* d = state;
  for (int l = 0; l < MPE_LAYERS; l++)
    for (int c = 0; c < (l == 0 ? 2 : MPE_C); c++) {
      memcpy(d, s + t->at.frames[l] + (c * 3 + older) * MPE_BANDS, sizeof(float) * MPE_BANDS);
      memcpy(d + MPE_BANDS, s + t->at.frames[l] + (c * 3 + newer) * MPE_BANDS, sizeof(float) * MPE_BANDS);
      d += 2 * MPE_BANDS;
    }
  memcpy(d, s + t->at.h, sizeof(float) * MPE_NOTES * MPE_H);
  free(s);
}

static void gles_set_state(void* ctx, const float* state) {
  mpe_gles* t = (mpe_gles*)ctx;
  float* s = mpe_gl_state_copy(t);
  if (s == NULL) return;
  const int older = (int)((t->hop + 1) % 3), newer = (int)((t->hop + 2) % 3);
  const float* d = state;
  for (int l = 0; l < MPE_LAYERS; l++)
    for (int c = 0; c < (l == 0 ? 2 : MPE_C); c++) {
      memcpy(s + t->at.frames[l] + (c * 3 + older) * MPE_BANDS, d, sizeof(float) * MPE_BANDS);
      memcpy(s + t->at.frames[l] + (c * 3 + newer) * MPE_BANDS, d + MPE_BANDS, sizeof(float) * MPE_BANDS);
      d += 2 * MPE_BANDS;
    }
  memcpy(s + t->at.h, d, sizeof(float) * MPE_NOTES * MPE_H);
  mpe_gl_copy_args a = {1, 4, t->at.ssize, s};
  mpe_gl_call(t, job_copy_in, &a);
  free(s);
}

static void mpe_gl_free(mpe_gles* t) {
  if (t->profile) {
    static const char* const names[MPE_GL_PASSES] = {"col fft", "row fft", "bands+L0", "L1", "L2", "L3",
                                                     "L4",      "L5",      "L6",       "L7", "gather", "final"};
    for (int i = 0; i < MPE_GL_PASSES; i++)
      if (t->pass_n[i]) MPE_LOG("pass %-8s %8.1f us\n", names[i], t->pass_ns[i] / t->pass_n[i] / 1e3);
  }
  if (t->ctx) {
    if (gl.eglGetCurrentContext() == t->ctx) gl.eglMakeCurrent(t->dpy, NULL, NULL, NULL);
    gl.eglDestroyContext(t->dpy, t->ctx);
  }
  if (t->surf) gl.eglDestroySurface(t->dpy, t->surf);
  t->ctx = NULL;
  t->surf = NULL;
}

static int job_free(mpe_gles* t, void* arg) {
  (void)arg;
  mpe_gl_free(t);
  return 1;
}

static void gles_destroy(void* ctx) {
  mpe_gles* t = (mpe_gles*)ctx;
  if (t == NULL) return;
  if (t->threaded) {
    mpe_gl_call(t, job_free, NULL);
    mpe_gl_call(t, NULL, NULL);
    pthread_join(t->thread, NULL);
    pthread_mutex_destroy(&t->mu);
    pthread_cond_destroy(&t->cv);
  } else {
    mpe_gl_free(t);
  }
  free(t);
}

/* The weights file (LAYOUT in tool/export_mpe.py) as is, then the GRU matrices transposed, the folded biases
   and the front-end's tables, all in one storage buffer. */
static float* mpe_gl_weights(const mpe_gl_layout* L, const void* bytes, size_t size, const mpe_window* win) {
  enum { COUNT = 85789 };
  const unsigned char* b = (const unsigned char*)bytes;
  uint32_t head[3];
  if (bytes == NULL || size != 16 + (size_t)COUNT * 4 || memcmp(b, "MPEW", 4) != 0) return NULL;
  memcpy(head, b + 4, sizeof(head));
  if (head[0] != MPE_WEIGHTS_VERSION || head[1] != COUNT) return NULL;
  float* w = (float*)calloc((size_t)L->wsize, sizeof(float));
  if (w == NULL) return NULL;
  memcpy(w, b + 16, sizeof(float) * COUNT);
  const float* gather_b = w + L->g + MPE_HARMONICS * MPE_C * MPE_D;
  const float* note_b = gather_b + MPE_D;
  const float* gru_w = w + L->nb + MPE_D;
  const float* gru_r = gru_w + 3 * MPE_H * MPE_D;
  const float* presence_b = w + L->pw + MPE_HEADS * MPE_H;
  const float* presence_bias = presence_b + MPE_HEADS;
  for (int j = 0; j < 3 * MPE_H; j++)
    for (int c = 0; c < MPE_D; c++) {
      w[L->wt + c * 3 * MPE_H + j] = gru_w[j * MPE_D + c];
      w[L->rt + c * 3 * MPE_H + j] = gru_r[j * MPE_H + c];
    }
  memcpy(w + L->g4, w + L->g, sizeof(float) * MPE_HARMONICS * MPE_C * MPE_D);
  memcpy(w + L->iw4, w + L->iw, sizeof(float) * MPE_OFFSETS * MPE_D * MPE_R);
  for (int p = 0; p < MPE_NOTES; p++) {
    for (int d = 0; d < MPE_D; d++) w[L->gb + p * MPE_D + d] = note_b[p * MPE_D + d] + gather_b[d];
    for (int j = 0; j < MPE_HEADS; j++)
      w[L->pb + p * MPE_HEADS + j] = presence_bias[p * MPE_HEADS + j] + presence_b[j];
  }
  int bw = L->bw;
  for (int c = 0; win != NULL && c < 2; c++) {
    const mpe_window* m = &win[c];
    int h = m->nfft / 2;
    for (int i = 0; i < m->len; i++) w[L->win[c] + i] = (float)m->w[i];
    for (int e = 0; e < h; e++) {
      w[L->tw[c] + 2 * e] = (float)cos(2 * MPE_GL_PI * e / h);
      w[L->tw[c] + 2 * e + 1] = (float)-sin(2 * MPE_GL_PI * e / h);
    }
    for (int k = 0; k <= h; k++) {
      w[L->sp[c] + 2 * k] = (float)cos(2 * MPE_GL_PI * k / m->nfft);
      w[L->sp[c] + 2 * k + 1] = (float)-sin(2 * MPE_GL_PI * k / m->nfft);
    }
    for (int k = 0; k < MPE_BANDS; k++) {
      w[L->band[c] + k] = (float)m->first[k];
      w[L->band[c] + MPE_BANDS + k] = (float)m->count[k];
      w[L->band[c] + 2 * MPE_BANDS + k] = (float)(bw + m->at[k]);
    }
    int total = m->at[MPE_BANDS - 1] + m->count[MPE_BANDS - 1];
    for (int i = 0; i < total; i++) w[bw + i] = (float)m->weight[i];
    bw += total;
  }
  return w;
}

static int mpe_gl_windows_fit(const mpe_window* win) {
  return win[0].len == MPE_SHORT_LEN && win[0].nfft == 4096 && win[1].len == MPE_LONG_LEN && win[1].nfft == 16384;
}

static pthread_once_t mpe_gl_once = PTHREAD_ONCE_INIT;
static int mpe_gl_ok;

static void mpe_gl_probe(void) {
  if (!mpe_gl_load()) return;
  gl.loaded = 1;
  mpe_gles* t = (mpe_gles*)calloc(1, sizeof(mpe_gles));
  if (t == NULL) return;
  mpe_gl_layout_init(&t->at, NULL);
  if (mpe_gl_context(t)) mpe_gl_ok = mpe_gl_programs(t);
  if (t->ctx) mpe_gl_release(t);
  gles_destroy(t);
}

int mpe_gles_supported(void) {
  pthread_once(&mpe_gl_once, mpe_gl_probe);
  return mpe_gl_ok;
}

static int job_init(mpe_gles* t, void* arg) {
  const float* w = (const float*)arg;
  if (!mpe_gl_context(t) || !mpe_gl_programs(t)) return 0;
  gl.GenBuffers(4, t->buf);
  const int sizes[4] = {t->at.wsize, 4 + t->at.ssize, t->at.tsize, t->at.osize};
  for (int i = 0; i < 4; i++) {
    gl.BindBuffer(GL_SHADER_STORAGE_BUFFER, t->buf[i]);
    void* zero = i == 0 ? NULL : calloc((size_t)sizes[i], sizeof(float));
    gl.BufferData(GL_SHADER_STORAGE_BUFFER, (ptrdiff_t)sizeof(float) * sizes[i], i == 0 ? (const void*)w : zero,
                  i == 0 ? GL_STATIC_DRAW : i == 3 ? GL_DYNAMIC_READ : GL_DYNAMIC_DRAW);
    free(zero);
    gl.BindBufferBase(GL_SHADER_STORAGE_BUFFER, (unsigned)i, t->buf[i]);
  }
  gl.BindBufferBase(GL_SHADER_STORAGE_BUFFER, 4, t->buf[0]);
  gl.BindBufferBase(GL_SHADER_STORAGE_BUFFER, 5, t->buf[0]);
  const char* profile = getenv("MPE_GLES_PROFILE");
  t->profile = profile && *profile && *profile != '0' && gl.GetQueryObjectui64vEXT &&
               mpe_gl_has(gl.GetString(GL_EXTENSIONS), "GL_EXT_disjoint_timer_query");
  if (t->profile) gl.GenQueries(MPE_GL_PASSES, t->query);
  if (profile && *profile && *profile != '0')
    MPE_LOG("%s, %s, timer queries %s\n", gl.GetString(GL_RENDERER), gl.GetString(GL_VERSION),
            t->profile ? "on" : "unavailable");
  const char* renderer = (const char*)gl.GetString(GL_RENDERER);
  t->flush = renderer && strstr(renderer, "Adreno (TM) 5") ? MPE_GL_FLUSH : 0;
  return gl.GetError() == 0;
}

int mpe_gles_open(mpe_backend* b, const void* weights, size_t size, const mpe_window* win) {
  memset(b, 0, sizeof(*b));
  if (!mpe_gles_supported() || (win != NULL && !mpe_gl_windows_fit(win))) return 0;
  mpe_gles* t = (mpe_gles*)calloc(1, sizeof(mpe_gles));
  if (t == NULL) return 0;
  mpe_gl_layout_init(&t->at, win);
  float* w = mpe_gl_weights(&t->at, weights, size, win);
  int ok = w != NULL;
  if (ok) {
    pthread_mutex_init(&t->mu, NULL);
    pthread_cond_init(&t->cv, NULL);
    t->threaded = pthread_create(&t->thread, NULL, mpe_gl_worker, t) == 0;
    if (!t->threaded) {
      pthread_mutex_destroy(&t->mu);
      pthread_cond_destroy(&t->cv);
    }
    ok = t->threaded && mpe_gl_call(t, job_init, w);
  }
  free(w);
  if (!ok) {
    gles_destroy(t);
    return 0;
  }
  b->kind = MPE_GLES;
  b->ctx = t;
  b->step = gles_step;
  b->get_state = gles_get_state;
  b->set_state = gles_set_state;
  b->destroy = gles_destroy;
  if (win != NULL) {
    b->step_samples = gles_step_samples;
    b->features = gles_features;
    b->history = gles_history;
  }
  return 1;
}
