#ifndef AI_PLUCK_H
#define AI_PLUCK_H

#include <stdint.h>

// Commuted-synthesis plucked strings. Styles: 0 steel-string acoustic, 1 nylon classical, 2 clean electric.
typedef struct ai_pluck ai_pluck;

ai_pluck* ai_pluck_create(int32_t sample_rate);
void ai_pluck_destroy(ai_pluck* p);
void ai_pluck_note_on(ai_pluck* p, int channel, int pitch, int velocity, int style);
void ai_pluck_note_off(ai_pluck* p, int channel, int pitch);
void ai_pluck_sustain(ai_pluck* p, int channel, int down);
void ai_pluck_channel_off(ai_pluck* p, int channel);
void ai_pluck_all_off(ai_pluck* p);
// Adds interleaved stereo into out.
void ai_pluck_render(ai_pluck* p, float* out, uint32_t n);
int ai_pluck_active(const ai_pluck* p);

#endif
