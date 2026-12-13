#ifndef AI_PIANO_H
#define AI_PIANO_H

#include <stdint.h>

// Synthesized pianos. Styles: 0 tine electric (FM), 1 soft felt upright, 2 bright honky-tonk upright (both additive).
typedef struct ai_piano ai_piano;

ai_piano* ai_piano_create(int32_t sample_rate);
void ai_piano_destroy(ai_piano* p);
void ai_piano_note_on(ai_piano* p, int channel, int pitch, int velocity, int style);
void ai_piano_note_off(ai_piano* p, int channel, int pitch);
void ai_piano_sustain(ai_piano* p, int channel, int down);
void ai_piano_channel_off(ai_piano* p, int channel);
void ai_piano_all_off(ai_piano* p);
// Adds interleaved stereo into out.
void ai_piano_render(ai_piano* p, float* out, uint32_t n);

#endif
