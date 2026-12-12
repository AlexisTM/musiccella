#ifndef AI_PLATFORM_H
#define AI_PLATFORM_H

#include <stdint.h>

int64_t ai_platform_monotonic_ns(void);

/* Audio session setup before devices open: playback only, or play and record. */
void ai_platform_session(int record, int sample_rate);

/* Platform reported latencies in ns. Returns 0 when the platform reports none. */
int ai_platform_latencies(int64_t* output_ns, int64_t* input_ns, int64_t* io_buffer_ns);

/* AAudio stream queries resolved with dlsym; return 0 when unavailable. */
int ai_aaudio_timestamp(void* stream, int64_t* frame, int64_t* time_ns);
int64_t ai_aaudio_frames_written(void* stream);
// Underruns AAudio counted on the stream; -1 elsewhere.
int32_t ai_aaudio_xruns(void* stream);
int64_t ai_aaudio_frames_read(void* stream);

#endif
