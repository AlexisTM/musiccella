#include "platform.h"

#include <TargetConditionals.h>
#include <mach/mach_time.h>

#import <Foundation/Foundation.h>
#if TARGET_OS_IOS
#import <AVFoundation/AVFoundation.h>
#endif

int64_t ai_platform_monotonic_ns(void) {
  static mach_timebase_info_data_t timebase;
  if (timebase.denom == 0) mach_timebase_info(&timebase);
  __uint128_t ticks = mach_absolute_time();
  return (int64_t)(ticks * timebase.numer / timebase.denom);
}

void ai_platform_session(int record, int sample_rate) {
#if TARGET_OS_IOS
  @autoreleasepool {
    AVAudioSession* session = [AVAudioSession sharedInstance];
    NSError* error = nil;
    if (record) {
      // Measurement mode turns off the input processing (AGC, noise suppression) that eats sustained notes.
      [session setCategory:AVAudioSessionCategoryPlayAndRecord
                      mode:AVAudioSessionModeMeasurement
                   options:AVAudioSessionCategoryOptionDefaultToSpeaker |
                           AVAudioSessionCategoryOptionAllowBluetoothA2DP
                     error:&error];
    } else {
      [session setCategory:AVAudioSessionCategoryPlayback mode:AVAudioSessionModeDefault options:0 error:&error];
    }
    [session setPreferredSampleRate:(double)sample_rate error:&error];
    [session setPreferredIOBufferDuration:0.005 error:&error];
    [session setActive:YES error:&error];
  }
#else
  (void)record;
  (void)sample_rate;
#endif
}

int ai_platform_latencies(int64_t* output_ns, int64_t* input_ns, int64_t* io_buffer_ns) {
#if TARGET_OS_IOS
  @autoreleasepool {
    AVAudioSession* session = [AVAudioSession sharedInstance];
    *output_ns = (int64_t)(session.outputLatency * 1e9);
    *input_ns = (int64_t)(session.inputLatency * 1e9);
    *io_buffer_ns = (int64_t)(session.IOBufferDuration * 1e9);
  }
  return 1;
#else
  *output_ns = 0;
  *input_ns = 0;
  *io_buffer_ns = 0;
  return 0;
#endif
}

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
