#ifndef AI_MA_CONFIG_H
#define AI_MA_CONFIG_H

/* Every file that includes miniaudio.h must see the same options: the device
   struct layout depends on them. */
#define MA_NO_DECODING
#define MA_NO_ENCODING
#define MA_NO_RESOURCE_MANAGER
#define MA_NO_NODE_GRAPH
#define MA_NO_ENGINE
#define MA_NO_GENERATION
#if defined(__APPLE__)
#define MA_NO_RUNTIME_LINKING
#endif

#endif
