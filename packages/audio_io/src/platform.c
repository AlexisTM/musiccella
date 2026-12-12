#include "platform.h"

#include <time.h>

#if defined(__ANDROID__)
#include <dlfcn.h>
#include <pthread.h>

static void ai_aaudio_preload(void);
#endif

int64_t ai_platform_monotonic_ns(void) {
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return (int64_t)ts.tv_sec * 1000000000LL + ts.tv_nsec;
}

void ai_platform_session(int record, int sample_rate) {
  (void)record;
  (void)sample_rate;
#if defined(__ANDROID__)
  ai_aaudio_preload();
#endif
}

int ai_platform_latencies(int64_t* output_ns, int64_t* input_ns, int64_t* io_buffer_ns) {
  *output_ns = 0;
  *input_ns = 0;
  *io_buffer_ns = 0;
  return 0;
}

#if defined(__ANDROID__)

typedef int32_t (*ai_pfn_timestamp)(void*, clockid_t, int64_t*, int64_t*);
typedef int64_t (*ai_pfn_frames)(void*);
typedef int32_t (*ai_pfn_xruns)(void*);

static pthread_once_t g_aaudio_once = PTHREAD_ONCE_INIT;
static ai_pfn_timestamp g_get_timestamp;
static ai_pfn_frames g_frames_written;
static ai_pfn_frames g_frames_read;
static ai_pfn_xruns g_xruns;

static void ai_aaudio_load(void) {
  void* lib = dlopen("libaaudio.so", RTLD_NOW | RTLD_LOCAL);
  if (lib == NULL) return;
  g_get_timestamp = (ai_pfn_timestamp)dlsym(lib, "AAudioStream_getTimestamp");
  g_frames_written = (ai_pfn_frames)dlsym(lib, "AAudioStream_getFramesWritten");
  g_frames_read = (ai_pfn_frames)dlsym(lib, "AAudioStream_getFramesRead");
  g_xruns = (ai_pfn_xruns)dlsym(lib, "AAudioStream_getXRunCount");
}

int32_t ai_aaudio_xruns(void* stream) {
  pthread_once(&g_aaudio_once, ai_aaudio_load);
  if (stream == NULL || g_xruns == NULL) return -1;
  return g_xruns(stream);
}

// Keeps dlopen off the audio thread.
static void ai_aaudio_preload(void) { pthread_once(&g_aaudio_once, ai_aaudio_load); }

int ai_aaudio_timestamp(void* stream, int64_t* frame, int64_t* time_ns) {
  pthread_once(&g_aaudio_once, ai_aaudio_load);
  if (stream == NULL || g_get_timestamp == NULL) return 0;
  return g_get_timestamp(stream, CLOCK_MONOTONIC, frame, time_ns) == 0;
}

int64_t ai_aaudio_frames_written(void* stream) {
  pthread_once(&g_aaudio_once, ai_aaudio_load);
  if (stream == NULL || g_frames_written == NULL) return -1;
  return g_frames_written(stream);
}

int64_t ai_aaudio_frames_read(void* stream) {
  pthread_once(&g_aaudio_once, ai_aaudio_load);
  if (stream == NULL || g_frames_read == NULL) return -1;
  return g_frames_read(stream);
}

#else

int ai_aaudio_timestamp(void* stream, int64_t* frame, int64_t* time_ns) {
  (void)stream;
  (void)frame;
  (void)time_ns;
  return 0;
}

int64_t ai_aaudio_frames_written(void* stream) {
  (void)stream;
  return -1;
}

int64_t ai_aaudio_frames_read(void* stream) {
  (void)stream;
  return -1;
}

int32_t ai_aaudio_xruns(void* stream) {
  (void)stream;
  return -1;
}

#endif
