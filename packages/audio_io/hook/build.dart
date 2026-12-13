import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;
    final os = input.config.code.targetOS;
    final apple = os == OS.iOS || os == OS.macOS;
    final windows = os == OS.windows;
    final gles = os == OS.android || os == OS.linux;
    final builder = CBuilder.library(
      name: 'audio_io',
      assetName: 'src/native/bindings.dart',
      sources: [
        'src/engine.c',
        'src/pluck.c',
        'src/wind.c',
        'src/piano.c',
        'src/dsp.c',
        'src/third_party/pffft/pffft.c',
        'src/third_party/pffft/pffft_common.c',
        'src/spectrum.c',
        'src/mpe.c',
        'src/mpe_cpu.c',
        'src/tsf_impl.c',
        if (apple) ...[
          'src/miniaudio_impl.m',
          'src/platform_apple.m',
          'src/mpe_coreml.m',
        ] else ...[
          'src/miniaudio_impl.c',
          'src/platform.c',
        ],
        if (os == OS.android) 'src/mpe_android.c',
        if (gles) 'src/mpe_gles.c',
      ],
      defines: {if (gles) 'MPE_WITH_GLES': null},
      includes: [
        'src',
        'src/third_party/miniaudio',
        'src/third_party/tsf',
        'src/third_party/stb_vorbis',
        'src/third_party/pffft',
      ],
      flags: [
        if (windows)
          '/w'
        else ...[
          '-fvisibility=hidden',
          // Nothing reads errno, and without this sqrtf and friends do not vectorize.
          '-fno-math-errno',
          '-ffunction-sections',
          '-fdata-sections',
          '-w',
          if (apple) '-Wl,-dead_strip' else '-Wl,--gc-sections',
        ],
      ],
      libraries: [
        if (os == OS.android) ...['m', 'dl', 'log'],
        if (os == OS.linux) ...['m', 'dl', 'pthread'],
      ],
      frameworks: [
        if (apple) ...['Foundation', 'CoreFoundation', 'CoreAudio', 'AudioToolbox', 'CoreML'],
        if (os == OS.iOS) 'AVFoundation',
      ],
      language: apple ? Language.objectiveC : Language.c,
    );
    await builder.run(input: input, output: output);
  });
}
