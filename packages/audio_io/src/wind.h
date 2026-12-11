#ifndef AI_WIND_H
#define AI_WIND_H

#include <stdint.h>

// A soprano recorder. Styles: 0 wooden, 1 plastic.
typedef struct ai_wind ai_wind;

ai_wind* ai_wind_create(int32_t sample_rate);
void ai_wind_destroy(ai_wind* w);
void ai_wind_note_on(ai_wind* w, int channel, int pitch, int velocity, int style);
void ai_wind_note_off(ai_wind* w, int channel, int pitch);
void ai_wind_channel_off(ai_wind* w, int channel);
void ai_wind_all_off(ai_wind* w);
// Adds interleaved stereo into out.
void ai_wind_render(ai_wind* w, float* out, uint32_t n);
int ai_wind_active(const ai_wind* w);

#endif
