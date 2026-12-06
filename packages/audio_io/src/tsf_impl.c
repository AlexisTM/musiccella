#define STB_VORBIS_NO_STDIO
#define STB_VORBIS_NO_PUSHDATA_API
#include "stb_vorbis.c"

#define TSF_IMPLEMENTATION
#include "tsf.h"

#include "audio_io.h"

#include <string.h>

int ai_tsf_preset_info(tsf* f, int index, int* bank, int* program, char* name, int name_cap) {
  if (f == NULL || index < 0 || index >= f->presetNum) return 0;
  *bank = f->presets[index].bank;
  *program = f->presets[index].preset;
  if (name != NULL && name_cap > 0) {
    int n = 0;
    while (n < 20 && n < name_cap - 1 && f->presets[index].presetName[n] != 0) {
      name[n] = f->presets[index].presetName[n];
      n++;
    }
    name[n] = 0;
  }
  return 1;
}
