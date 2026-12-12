/* Core ML backend: the step as an ML program (tool/export_mpe.py --coreml), state as explicit inputs and
   outputs, compute units left to Core ML (Neural Engine, GPU or CPU). Manual retain and release: the hook
   builds without ARC. */
#include "mpe.h"

#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#import <CoreML/CoreML.h>
#import <Foundation/Foundation.h>

static const int mpe_state_size[9] = {2 * 2 * MPE_BANDS, MPE_C * 2 * MPE_BANDS, MPE_C * 2 * MPE_BANDS,
                                      MPE_C * 2 * MPE_BANDS, MPE_C * 2 * MPE_BANDS, MPE_C * 2 * MPE_BANDS,
                                      MPE_C * 2 * MPE_BANDS, MPE_C * 2 * MPE_BANDS, MPE_NOTES * MPE_H};

typedef struct mpe_coreml {
  MLModel* model;
  MLDictionaryFeatureProvider* inputs;
  float x[MPE_IN];
  float state[MPE_STATE];
  float next[MPE_STATE];
} mpe_coreml;

int mpe_coreml_supported(void) {
  if (@available(macOS 13.0, iOS 16.0, *)) return 1;
  return 0;
}

static MLMultiArray* mpe_array(float* data, NSArray<NSNumber*>* shape) API_AVAILABLE(macos(13.0), ios(16.0)) {
  NSMutableArray<NSNumber*>* strides = [NSMutableArray arrayWithCapacity:shape.count];
  NSInteger s = 1;
  for (NSInteger i = (NSInteger)shape.count - 1; i >= 0; i--) {
    [strides insertObject:@(s) atIndex:0];
    s *= shape[(NSUInteger)i].integerValue;
  }
  return [[[MLMultiArray alloc] initWithDataPointer:data
                                              shape:shape
                                           dataType:MLMultiArrayDataTypeFloat32
                                            strides:strides
                                        deallocator:nil
                                              error:nil] autorelease];
}

/* Copies a float output of n values, whatever its strides, into out. */
static int mpe_copy_out(MLMultiArray* a, float* out, int n) API_AVAILABLE(macos(13.0), ios(16.0)) {
  if (a == nil || a.count != (NSInteger)n) return 0;
  __block int ok = 1;
  [a getBytesWithHandler:^(const void* bytes, NSInteger size) {
    (void)size;
    NSInteger rank = (NSInteger)a.shape.count, idx[8] = {0};
    if (rank > 8) {
      ok = 0;
      return;
    }
    for (int i = 0; i < n; i++) {
      NSInteger off = 0;
      for (NSInteger d = 0; d < rank; d++) off += idx[d] * a.strides[(NSUInteger)d].integerValue;
      if (a.dataType == MLMultiArrayDataTypeFloat32)
        out[i] = ((const float*)bytes)[off];
      else if (a.dataType == MLMultiArrayDataTypeFloat16)
        out[i] = (float)((const __fp16*)bytes)[off];
      else if (a.dataType == MLMultiArrayDataTypeDouble)
        out[i] = (float)((const double*)bytes)[off];
      else {
        ok = 0;
        return;
      }
      for (NSInteger d = rank - 1; d >= 0; d--) {
        if (++idx[d] < a.shape[(NSUInteger)d].integerValue) break;
        idx[d] = 0;
      }
    }
  }];
  return ok;
}

static int coreml_step(void* ctx, const float* x, float* logits) {
  if (@available(macOS 13.0, iOS 16.0, *)) {
    mpe_coreml* c = (mpe_coreml*)ctx;
    @autoreleasepool {
      memcpy(c->x, x, sizeof(c->x));
      NSError* error = nil;
      id<MLFeatureProvider> out = [c->model predictionFromFeatures:c->inputs error:&error];
      if (out == nil) return 0;
      float* s = c->next;
      for (int i = 0; i < 9; i++) {
        NSString* name = [NSString stringWithFormat:@"s%d_next", i];
        if (!mpe_copy_out([out featureValueForName:name].multiArrayValue, s, mpe_state_size[i])) return 0;
        s += mpe_state_size[i];
      }
      if (!mpe_copy_out([out featureValueForName:@"presence"].multiArrayValue, logits, MPE_OUT)) return 0;
      memcpy(c->state, c->next, sizeof(c->state));
      return 1;
    }
  }
  return 0;
}

static void coreml_get_state(void* ctx, float* state) { memcpy(state, ((mpe_coreml*)ctx)->state, sizeof(float) * MPE_STATE); }

static void coreml_set_state(void* ctx, const float* state) {
  memcpy(((mpe_coreml*)ctx)->state, state, sizeof(float) * MPE_STATE);
}

static void coreml_destroy(void* ctx) {
  mpe_coreml* c = (mpe_coreml*)ctx;
  if (c == NULL) return;
  [c->inputs release];
  [c->model release];
  free(c);
}

/* Writes the files of a jit_mpe_s.mlpack into dir/jit_mpe_s.mlpackage. */
static NSURL* mpe_unpack(const unsigned char* b, size_t size, NSString* dir) {
  if (size < 8 || memcmp(b, "MPEP", 4) != 0) return nil;
  uint32_t count;
  memcpy(&count, b + 4, 4);
  size_t at = 8;
  NSString* root = [dir stringByAppendingPathComponent:@"jit_mpe_s.mlpackage"];
  NSFileManager* fm = [NSFileManager defaultManager];
  [fm removeItemAtPath:root error:nil];
  for (uint32_t i = 0; i < count; i++) {
    uint32_t n;
    uint64_t len;
    if (at + 4 > size) return nil;
    memcpy(&n, b + at, 4);
    at += 4;
    if (at + n + 8 > size) return nil;
    NSString* name = [[[NSString alloc] initWithBytes:b + at length:n encoding:NSUTF8StringEncoding] autorelease];
    at += n;
    memcpy(&len, b + at, 8);
    at += 8;
    if (name == nil || [name containsString:@".."] || at + len > size) return nil;
    NSString* path = [root stringByAppendingPathComponent:name];
    if (![fm createDirectoryAtPath:[path stringByDeletingLastPathComponent]
            withIntermediateDirectories:YES
                             attributes:nil
                                  error:nil])
      return nil;
    if (![[NSData dataWithBytesNoCopy:(void*)(b + at) length:(NSUInteger)len freeWhenDone:NO] writeToFile:path
                                                                                             atomically:NO])
      return nil;
    at += len;
  }
  return [NSURL fileURLWithPath:root];
}

int mpe_coreml_open(mpe_backend* b, const void* model, size_t size) {
  memset(b, 0, sizeof(*b));
  if (!mpe_coreml_supported()) return 0;
  if (@available(macOS 13.0, iOS 16.0, *)) {
    @autoreleasepool {
      NSString* dir = [NSTemporaryDirectory()
          stringByAppendingPathComponent:[NSString stringWithFormat:@"audio_io_mpe_%d_%p", getpid(), (void*)b]];
      NSURL* pkg = mpe_unpack((const unsigned char*)model, size, dir);
      NSError* error = nil;
      NSURL* compiled = pkg ? [MLModel compileModelAtURL:pkg error:&error] : nil;
      MLModelConfiguration* config = [[[MLModelConfiguration alloc] init] autorelease];
      config.computeUnits = MLComputeUnitsAll;
      MLModel* ml = compiled ? [MLModel modelWithContentsOfURL:compiled configuration:config error:&error] : nil;
      NSFileManager* fm = [NSFileManager defaultManager];
      [fm removeItemAtPath:dir error:nil];
      if (compiled) [fm removeItemAtURL:compiled error:nil];
      if (ml == nil) return 0;
      mpe_coreml* c = (mpe_coreml*)calloc(1, sizeof(mpe_coreml));
      if (c == NULL) return 0;
      c->model = [ml retain];
      NSMutableDictionary<NSString*, id>* in = [NSMutableDictionary dictionary];
      in[@"x"] = mpe_array(c->x, @[ @2, @MPE_BANDS ]);
      float* s = c->state;
      for (int i = 0; i < 9; i++) {
        NSArray<NSNumber*>* shape = i == 8 ? @[ @MPE_NOTES, @MPE_H ] : @[ @(i == 0 ? 2 : MPE_C), @2, @MPE_BANDS ];
        in[[NSString stringWithFormat:@"s%d", i]] = mpe_array(s, shape);
        s += mpe_state_size[i];
      }
      c->inputs = [[MLDictionaryFeatureProvider alloc] initWithDictionary:in error:&error];
      if (c->inputs == nil) {
        coreml_destroy(c);
        return 0;
      }
      b->kind = MPE_COREML;
      b->ctx = c;
      b->step = coreml_step;
      b->get_state = coreml_get_state;
      b->set_state = coreml_set_state;
      b->destroy = coreml_destroy;
      return 1;
    }
  }
  return 0;
}
