/* LiteRT backends on Android: the step as TFLite (tool/export_mpe.py --tflite) on the GPU delegate, or on
   Qualcomm's QNN delegate (Hexagon NPU). LiteRT and the delegates are opened at run time, so a device or build
   without them keeps the CPU step. Not NNAPI: deprecated from Android 15. */
#include <dlfcn.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "mpe.h"

typedef struct TfLiteModel TfLiteModel;
typedef struct TfLiteInterpreterOptions TfLiteInterpreterOptions;
typedef struct TfLiteInterpreter TfLiteInterpreter;
typedef struct TfLiteTensor TfLiteTensor;
typedef struct TfLiteDelegate TfLiteDelegate;

enum { TFL_OK = 0, TFL_FLOAT32 = 1 };

static struct {
  TfLiteModel* (*model_create)(const void*, size_t);
  void (*model_delete)(TfLiteModel*);
  TfLiteInterpreterOptions* (*options_create)(void);
  void (*options_delete)(TfLiteInterpreterOptions*);
  void (*options_threads)(TfLiteInterpreterOptions*, int32_t);
  void (*options_delegate)(TfLiteInterpreterOptions*, TfLiteDelegate*);
  TfLiteInterpreter* (*create)(const TfLiteModel*, const TfLiteInterpreterOptions*);
  void (*destroy)(TfLiteInterpreter*);
  int (*allocate)(TfLiteInterpreter*);
  int (*invoke)(TfLiteInterpreter*);
  int32_t (*input_count)(const TfLiteInterpreter*);
  TfLiteTensor* (*input)(const TfLiteInterpreter*, int32_t);
  int32_t (*output_count)(const TfLiteInterpreter*);
  const TfLiteTensor* (*output)(const TfLiteInterpreter*, int32_t);
  int (*type)(const TfLiteTensor*);
  size_t (*bytes)(const TfLiteTensor*);
  const char* (*name)(const TfLiteTensor*);
  int (*copy_in)(TfLiteTensor*, const void*, size_t);
  int (*copy_out)(const TfLiteTensor*, void*, size_t);
  TfLiteDelegate* (*gpu_create)(const void*);
  void (*gpu_delete)(TfLiteDelegate*);
  void (*gpu_defaults)(void*);
  TfLiteDelegate* (*qnn_create)(const void*);
  void (*qnn_delete)(TfLiteDelegate*);
  void (*qnn_defaults)(void*);
  char qnn_dir[512];
  int core, gpu, qnn;
} tfl;

/* Leading fields of TfLiteGpuDelegateOptionsV2; the rest stays as the library's defaults fill it. Both option
   structs come back by value through a hidden pointer, so the spare room only needs to be large enough. */
typedef struct {
  int32_t is_precision_loss_allowed;
  int32_t inference_preference;
  int32_t inference_priority1, inference_priority2, inference_priority3;
  int64_t experimental_flags;
  int32_t max_delegated_partitions;
  char spare[512];
} gpu_options;

/* Leading fields of TfLiteQnnDelegateOptions. */
typedef struct {
  int32_t backend_type;
  const char* library_path;
  const char* skel_library_dir;
  char spare[4096];
} qnn_options;

enum { GPU_PRIORITY_MAX_PRECISION = 1, GPU_PRIORITY_MIN_LATENCY = 2, QNN_HTP = 2 };

#define SYM(lib, field, name) ok = ok && (*(void**)&tfl.field = dlsym(lib, name)) != NULL

static void* mpe_dlopen(const char* const* names) {
  for (int i = 0; names[i]; i++) {
    void* h = dlopen(names[i], RTLD_NOW | RTLD_LOCAL);
    if (h) return h;
  }
  return NULL;
}

/* The two return types differ in size; both go through the hidden result pointer, so call them as returning
   a struct of the spare-room size. */
typedef gpu_options (*gpu_defaults_fn)(void);
typedef qnn_options (*qnn_defaults_fn)(void);
static void* gpu_defaults_sym;
static void* qnn_defaults_sym;

static void mpe_tfl_load(void) {
  static const char* const core[] = {"libtensorflowlite_jni.so", "libLiteRt.so", "libtensorflowlite_c.so", NULL};
  static const char* const gpu[] = {"libtensorflowlite_gpu_jni.so", "libtensorflowlite_gpu_delegate.so", NULL};
  void* lib = mpe_dlopen(core);
  int ok = lib != NULL;
  SYM(lib, model_create, "TfLiteModelCreate");
  SYM(lib, model_delete, "TfLiteModelDelete");
  SYM(lib, options_create, "TfLiteInterpreterOptionsCreate");
  SYM(lib, options_delete, "TfLiteInterpreterOptionsDelete");
  SYM(lib, options_threads, "TfLiteInterpreterOptionsSetNumThreads");
  SYM(lib, options_delegate, "TfLiteInterpreterOptionsAddDelegate");
  SYM(lib, create, "TfLiteInterpreterCreate");
  SYM(lib, destroy, "TfLiteInterpreterDelete");
  SYM(lib, allocate, "TfLiteInterpreterAllocateTensors");
  SYM(lib, invoke, "TfLiteInterpreterInvoke");
  SYM(lib, input_count, "TfLiteInterpreterGetInputTensorCount");
  SYM(lib, input, "TfLiteInterpreterGetInputTensor");
  SYM(lib, output_count, "TfLiteInterpreterGetOutputTensorCount");
  SYM(lib, output, "TfLiteInterpreterGetOutputTensor");
  SYM(lib, type, "TfLiteTensorType");
  SYM(lib, bytes, "TfLiteTensorByteSize");
  SYM(lib, name, "TfLiteTensorName");
  SYM(lib, copy_in, "TfLiteTensorCopyFromBuffer");
  SYM(lib, copy_out, "TfLiteTensorCopyToBuffer");
  tfl.core = ok;
  if (!ok) return;
  void* g = mpe_dlopen(gpu);
  ok = g != NULL;
  SYM(g, gpu_create, "TfLiteGpuDelegateV2Create");
  SYM(g, gpu_delete, "TfLiteGpuDelegateV2Delete");
  ok = ok && (gpu_defaults_sym = dlsym(g, "TfLiteGpuDelegateOptionsV2Default")) != NULL;
  tfl.gpu = ok;
}

/* QNN arrives as its own optional download, possibly while the app runs: looked for again until found. */
static pthread_mutex_t mpe_qnn_lock = PTHREAD_MUTEX_INITIALIZER;

static void mpe_qnn_load(void) {
  static const char* const qnn[] = {"libQnnTFLiteDelegate.so", NULL};
  void* q = mpe_dlopen(qnn);
  int ok = q != NULL;
  SYM(q, qnn_create, "TfLiteQnnDelegateCreate");
  SYM(q, qnn_delete, "TfLiteQnnDelegateDelete");
  ok = ok && (qnn_defaults_sym = dlsym(q, "TfLiteQnnDelegateOptionsDefault")) != NULL;
  Dl_info info;
  if (ok && dladdr(qnn_defaults_sym, &info) && info.dli_fname) {
    /* The Hexagon skeleton libraries ship next to the delegate. */
    strncpy(tfl.qnn_dir, info.dli_fname, sizeof(tfl.qnn_dir) - 1);
    char* slash = strrchr(tfl.qnn_dir, '/');
    if (slash) *slash = 0;
    else tfl.qnn_dir[0] = 0;
  }
  tfl.qnn = ok;
}

static pthread_once_t mpe_tfl_once = PTHREAD_ONCE_INIT;

int mpe_litert_supported(int kind) {
  pthread_once(&mpe_tfl_once, mpe_tfl_load);
  if (!tfl.core) return 0;
  if (kind == MPE_LITERT_QNN && !tfl.qnn) {
    pthread_mutex_lock(&mpe_qnn_lock);
    if (!tfl.qnn) mpe_qnn_load();
    pthread_mutex_unlock(&mpe_qnn_lock);
  }
  return kind == MPE_LITERT_GPU ? tfl.gpu : kind == MPE_LITERT_QNN ? tfl.qnn : 0;
}

static const int mpe_state_size[9] = {2 * 2 * MPE_BANDS, MPE_C * 2 * MPE_BANDS, MPE_C * 2 * MPE_BANDS,
                                      MPE_C * 2 * MPE_BANDS, MPE_C * 2 * MPE_BANDS, MPE_C * 2 * MPE_BANDS,
                                      MPE_C * 2 * MPE_BANDS, MPE_C * 2 * MPE_BANDS, MPE_NOTES * MPE_H};

typedef struct mpe_litert {
  int kind;
  void* bytes;
  TfLiteModel* model;
  TfLiteDelegate* delegate;
  TfLiteInterpreter* interp;
  TfLiteTensor* in[13]; /* x, s0..s8, nb, pb, e */
  const TfLiteTensor* out[10]; /* presence, s0_next..s8_next */
  mpe_constants k;
  float half[MPE_NOTES * MPE_D];
  float state[MPE_STATE];
  float next[MPE_STATE];
  /* GPU only: the delegate's GL context is current on one thread, and Dart isolates hop threads. */
  int owned;
  pthread_t owner;
  pthread_mutex_t mu;
  pthread_cond_t cv;
  void (*job)(void*);
  void* job_arg;
  unsigned long posted, done;
  int quit;
} mpe_litert;

static void* litert_owner_main(void* arg) {
  mpe_litert* t = (mpe_litert*)arg;
  pthread_mutex_lock(&t->mu);
  for (;;) {
    while (t->job == NULL && !t->quit) pthread_cond_wait(&t->cv, &t->mu);
    if (t->job == NULL) break;
    void (*job)(void*) = t->job;
    pthread_mutex_unlock(&t->mu);
    job(t->job_arg);
    pthread_mutex_lock(&t->mu);
    t->job = NULL;
    t->done++;
    pthread_cond_broadcast(&t->cv);
  }
  pthread_mutex_unlock(&t->mu);
  return NULL;
}

static void litert_run(mpe_litert* t, void (*job)(void*), void* arg) {
  if (!t->owned) {
    job(arg);
    return;
  }
  pthread_mutex_lock(&t->mu);
  while (t->job != NULL) pthread_cond_wait(&t->cv, &t->mu);
  t->job = job;
  t->job_arg = arg;
  unsigned long mine = ++t->posted;
  pthread_cond_broadcast(&t->cv);
  while (t->done < mine) pthread_cond_wait(&t->cv, &t->mu);
  pthread_mutex_unlock(&t->mu);
}

/* The TFLite form is channels-last ([2][300][Cin] per conv state, [300][2] for the input), which the GPU
   runs without transposes; the other backends share [Cin][2][300]. */
static void litert_layout(const float* from, float* to, int to_native) {
  for (int i = 0; i < 8; i++) {
    int cin = mpe_state_size[i] / (2 * MPE_BANDS);
    for (int c = 0; c < cin; c++)
      for (int k = 0; k < 2 * MPE_BANDS; k++) {
        size_t shared = (size_t)c * 2 * MPE_BANDS + (size_t)k, native = (size_t)k * cin + (size_t)c;
        if (to_native) to[native] = from[shared];
        else to[shared] = from[native];
      }
    from += mpe_state_size[i];
    to += mpe_state_size[i];
  }
  memcpy(to, from, sizeof(float) * (size_t)mpe_state_size[8]);
}

static int litert_step_here(mpe_litert* t, const float* x, float* logits) {
  /* Standardised here and the per-note biases fed as inputs: OpenGL takes only per-channel constants. */
  float xt[MPE_IN];
  for (int b = 0; b < MPE_BANDS; b++)
    for (int c = 0; c < 2; c++) {
      int f = c * MPE_BANDS + b;
      xt[2 * b + c] = (x[f] - t->k.mean[f]) / t->k.std[f];
    }
  int ok = tfl.copy_in(t->in[0], xt, sizeof(float) * MPE_IN) == TFL_OK;
  ok = ok && tfl.copy_in(t->in[10], t->k.note_bias, sizeof(t->k.note_bias)) == TFL_OK;
  ok = ok && tfl.copy_in(t->in[11], t->k.presence_bias, sizeof(t->k.presence_bias)) == TFL_OK;
  ok = ok && tfl.copy_in(t->in[12], t->half, sizeof(t->half)) == TFL_OK;
  const float* s = t->state;
  for (int i = 0; ok && i < 9; s += mpe_state_size[i], i++)
    ok = tfl.copy_in(t->in[i + 1], s, sizeof(float) * (size_t)mpe_state_size[i]) == TFL_OK;
  ok = ok && tfl.invoke(t->interp) == TFL_OK && tfl.copy_out(t->out[0], logits, sizeof(float) * MPE_OUT) == TFL_OK;
  float* n = t->next;
  for (int i = 0; ok && i < 9; n += mpe_state_size[i], i++)
    ok = tfl.copy_out(t->out[i + 1], n, sizeof(float) * (size_t)mpe_state_size[i]) == TFL_OK;
  if (ok) memcpy(t->state, t->next, sizeof(t->state));
  return ok;
}

typedef struct {
  mpe_litert* t;
  const float* x;
  float* logits;
  int ok;
} litert_step_job;

static void litert_step_run(void* arg) {
  litert_step_job* j = (litert_step_job*)arg;
  j->ok = litert_step_here(j->t, j->x, j->logits);
}

static int litert_step(void* ctx, const float* x, float* logits) {
  litert_step_job j = {(mpe_litert*)ctx, x, logits, 0};
  litert_run(j.t, litert_step_run, &j);
  return j.ok;
}

static void litert_get_state(void* ctx, float* state) { litert_layout(((mpe_litert*)ctx)->state, state, 0); }

static void litert_set_state(void* ctx, const float* state) { litert_layout(state, ((mpe_litert*)ctx)->state, 1); }

static void litert_release(void* arg) {
  mpe_litert* t = (mpe_litert*)arg;
  if (t->interp) tfl.destroy(t->interp);
  if (t->delegate) (t->kind == MPE_LITERT_GPU ? tfl.gpu_delete : tfl.qnn_delete)(t->delegate);
  t->interp = NULL;
  t->delegate = NULL;
}

static void litert_destroy(void* ctx) {
  mpe_litert* t = (mpe_litert*)ctx;
  if (t == NULL) return;
  litert_run(t, litert_release, t);
  if (t->owned) {
    pthread_mutex_lock(&t->mu);
    t->quit = 1;
    pthread_cond_broadcast(&t->cv);
    pthread_mutex_unlock(&t->mu);
    pthread_join(t->owner, NULL);
    pthread_cond_destroy(&t->cv);
    pthread_mutex_destroy(&t->mu);
  }
  if (t->model) tfl.model_delete(t->model);
  free(t->bytes);
  free(t);
}

/* Inputs by name (x, s0..s8, nb, pb, e), outputs in order (presence, then the state), each checked for size
   and type. e is the LayerNorm's exponent, -0.5 everywhere (see tool/export_mpe.py). */
static int litert_bind(mpe_litert* t) {
  if (tfl.input_count(t->interp) != 13 || tfl.output_count(t->interp) != 10) return 0;
  for (int i = 0; i < 13; i++) {
    TfLiteTensor* in = tfl.input(t->interp, i);
    const char* name = tfl.name(in);
    int slot = name == NULL                                                                ? -1
               : strcmp(name, "x") == 0                                                    ? 0
               : strcmp(name, "nb") == 0                                                   ? 10
               : strcmp(name, "pb") == 0                                                   ? 11
               : strcmp(name, "e") == 0                                                    ? 12
               : (name[0] == 's' && name[1] >= '0' && name[1] <= '8' && !name[2]) ? name[1] - '0' + 1
                                                                                   : -1;
    if (slot < 0 || t->in[slot]) return 0;
    t->in[slot] = in;
    if (i < 10) t->out[i] = tfl.output(t->interp, i);
  }
  if (tfl.type(t->in[10]) != TFL_FLOAT32 || tfl.bytes(t->in[10]) != sizeof(t->k.note_bias) ||
      tfl.type(t->in[11]) != TFL_FLOAT32 || tfl.bytes(t->in[11]) != sizeof(t->k.presence_bias) ||
      tfl.type(t->in[12]) != TFL_FLOAT32 || tfl.bytes(t->in[12]) != sizeof(t->half))
    return 0;
  for (int i = 0; i < MPE_NOTES * MPE_D; i++) t->half[i] = -0.5f;
  for (int i = 0; i < 10; i++) {
    size_t want = sizeof(float) * (size_t)(i == 0 ? MPE_IN : mpe_state_size[i - 1]);
    size_t got = sizeof(float) * (size_t)(i == 0 ? MPE_OUT : mpe_state_size[i - 1]);
    if (tfl.type(t->in[i]) != TFL_FLOAT32 || tfl.bytes(t->in[i]) != want || tfl.type(t->out[i]) != TFL_FLOAT32 ||
        tfl.bytes(t->out[i]) != got)
      return 0;
  }
  return 1;
}

typedef struct {
  mpe_litert* t;
  int ok;
} litert_build_job;

/* Delegate, interpreter and tensors; on the owner thread for the GPU. */
static void litert_build(void* arg) {
  litert_build_job* j = (litert_build_job*)arg;
  mpe_litert* t = j->t;
  if (t->kind == MPE_LITERT_GPU) {
    gpu_options o;
    memset(&o, 0, sizeof(o));
    o = ((gpu_defaults_fn)gpu_defaults_sym)();
    o.is_precision_loss_allowed = 0;
    o.inference_priority1 = GPU_PRIORITY_MAX_PRECISION;
    o.inference_priority2 = GPU_PRIORITY_MIN_LATENCY;
    t->delegate = tfl.gpu_create(&o);
  } else {
    qnn_options o;
    memset(&o, 0, sizeof(o));
    o = ((qnn_defaults_fn)qnn_defaults_sym)();
    o.backend_type = QNN_HTP;
    char backend[600];
    if (tfl.qnn_dir[0]) {
      o.skel_library_dir = tfl.qnn_dir;
      // The split's libraries sit outside the linker's search path, so name the HTP backend by its path.
      snprintf(backend, sizeof(backend), "%s/libQnnHtp.so", tfl.qnn_dir);
      o.library_path = backend;
    }
    t->delegate = tfl.qnn_create(&o);
  }
  int ok = t->delegate != NULL;
  if (ok) {
    TfLiteInterpreterOptions* opt = tfl.options_create();
    ok = opt != NULL;
    if (ok) {
      tfl.options_threads(opt, 1);
      tfl.options_delegate(opt, t->delegate);
      t->interp = tfl.create(t->model, opt);
      tfl.options_delete(opt);
    }
    ok = ok && t->interp != NULL && tfl.allocate(t->interp) == TFL_OK && litert_bind(t);
  }
  j->ok = ok;
}

int mpe_litert_open(mpe_backend* b, int kind, const void* model, size_t size, const void* weights, size_t wsize) {
  memset(b, 0, sizeof(*b));
  if (!mpe_litert_supported(kind) || model == NULL || size == 0) return 0;
  mpe_litert* t = (mpe_litert*)calloc(1, sizeof(mpe_litert));
  if (t == NULL) return 0;
  t->kind = kind;
  t->bytes = malloc(size);
  int ok = t->bytes != NULL && mpe_weights_constants(weights, wsize, &t->k);
  if (ok) {
    memcpy(t->bytes, model, size); /* LiteRT reads the buffer for the model's lifetime. */
    t->model = tfl.model_create(t->bytes, size);
    ok = t->model != NULL;
  }
  if (ok && kind == MPE_LITERT_GPU) {
    ok = pthread_mutex_init(&t->mu, NULL) == 0;
    if (ok && pthread_cond_init(&t->cv, NULL) != 0) {
      pthread_mutex_destroy(&t->mu);
      ok = 0;
    }
    if (ok && pthread_create(&t->owner, NULL, litert_owner_main, t) != 0) {
      pthread_cond_destroy(&t->cv);
      pthread_mutex_destroy(&t->mu);
      ok = 0;
    }
    t->owned = ok;
  }
  litert_build_job j = {t, ok};
  if (ok) litert_run(t, litert_build, &j);
  ok = j.ok;
  if (!ok) {
    litert_destroy(t);
    return 0;
  }
  b->kind = kind;
  b->ctx = t;
  b->step = litert_step;
  b->get_state = litert_get_state;
  b->set_state = litert_set_state;
  b->destroy = litert_destroy;
  return 1;
}
