/// The `mpe_npu_qualcomm` deferred component: on Play an optional on-demand module
/// with Qualcomm's QNN runtime for the network on the Hexagon NPU. It has no
/// Dart of its own; loading it is what installs the native libraries.
library;

bool mpeNpuLoaded() => true;
