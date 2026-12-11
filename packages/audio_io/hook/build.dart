import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;
    final os = input.config.code.targetOS;
    final apple = os == OS.iOS || os == OS.macOS;
    final builder = CBuilder.library(
      name: 'audio_io',
      assetName: 'src/native/bindings.dart',
      sources: [
        'src/engine.c',
        'src/pluck.c',
        'src/wind.c',
        'src/dsp.c',
        'src/spectrum.c',
        'src/tsf_impl.c',
        if (apple) ...[
          'src/miniaudio_impl.m',
          'src/platform_apple.m',
        ] else ...[
          'src/miniaudio_impl.c',
          'src/platform.c',
        ],
      ],
      includes: ['src', 'src/third_party/miniaudio', 'src/third_party/tsf', 'src/third_party/stb_vorbis'],
      flags: [
        '-fvisibility=hidden',
        '-ffunction-sections',
        '-fdata-sections',
        '-w',
        if (apple) '-Wl,-dead_strip' else '-Wl,--gc-sections',
      ],
      libraries: [
        if (os == OS.android) ...['m', 'dl', 'log'],
        if (os == OS.linux) ...['m', 'dl', 'pthread'],
      ],
      frameworks: [
        if (apple) ...['Foundation', 'CoreFoundation', 'CoreAudio', 'AudioToolbox'],
        if (os == OS.iOS) 'AVFoundation',
      ],
      language: apple ? Language.objectiveC : Language.c,
    );
    await builder.run(input: input, output: output);
  });
}
