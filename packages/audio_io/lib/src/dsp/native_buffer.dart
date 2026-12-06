import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

/// A growable native float buffer reused across FFI calls.
class NativeFloats {
  Pointer<Float> _ptr = nullptr;
  int _capacity = 0;

  Pointer<Float> ensure(int n) {
    if (n > _capacity) {
      if (_ptr != nullptr) calloc.free(_ptr);
      _capacity = n < 1024 ? 1024 : n;
      _ptr = calloc<Float>(_capacity);
    }
    return _ptr;
  }

  Pointer<Float> copyIn(Float32List samples) {
    final p = ensure(samples.length);
    p.asTypedList(samples.length).setAll(0, samples);
    return p;
  }

  Float32List view(int n) => ensure(n).asTypedList(n);

  void free() {
    if (_ptr != nullptr) calloc.free(_ptr);
    _ptr = nullptr;
    _capacity = 0;
  }
}

/// A growable native double buffer reused across FFI calls.
class NativeDoubles {
  Pointer<Double> _ptr = nullptr;
  int _capacity = 0;

  Pointer<Double> ensure(int n) {
    if (n > _capacity) {
      if (_ptr != nullptr) calloc.free(_ptr);
      _capacity = n < 1024 ? 1024 : n;
      _ptr = calloc<Double>(_capacity);
    }
    return _ptr;
  }

  Float64List view(int n) => ensure(n).asTypedList(n);

  void free() {
    if (_ptr != nullptr) calloc.free(_ptr);
    _ptr = nullptr;
    _capacity = 0;
  }
}
