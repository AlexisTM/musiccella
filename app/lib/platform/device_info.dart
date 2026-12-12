import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum FormFactor { phone, tablet, tv }

class DeviceInfo {
  const DeviceInfo({
    required this.tv,
    required this.touch,
    required this.microphone,
    required this.logicalPixelsPerInch,
    required this.headphones,
    required this.bluetoothAudio,
    this.qualcommNpu = false,
  });

  static const desktop = DeviceInfo(
    tv: false,
    touch: true,
    microphone: true,
    logicalPixelsPerInch: 96,
    headphones: false,
    bluetoothAudio: false,
  );

  final bool tv;
  final bool touch;
  final bool microphone;
  final double logicalPixelsPerInch;
  final bool headphones;
  final bool bluetoothAudio;

  /// An arm64 Snapdragon, whose Hexagon NPU the optional QNN download can use.
  final bool qualcommNpu;

  double mmFromLogical(double px) => px / logicalPixelsPerInch * 25.4;

  /// Shortest side decides phone vs tablet, like Android's sw600dp.
  FormFactor formFactor(Size logicalSize) {
    if (tv) return FormFactor.tv;
    return logicalSize.shortestSide >= 600 ? FormFactor.tablet : FormFactor.phone;
  }

  static const _channel = MethodChannel('piano/device');

  /// Desktop runs pretend to be this device: `--dart-define=FORM_FACTOR=phone|tablet|tv`.
  static const _simulated = String.fromEnvironment('FORM_FACTOR');

  /// What a desktop build behaves like. Phone and tablet differ only by window
  /// size; TV has no touch and no mic, like a real one.
  static DeviceInfo simulated(String formFactor) => switch (formFactor) {
    'tv' => const DeviceInfo(
      tv: true,
      touch: false,
      microphone: false,
      logicalPixelsPerInch: 160,
      headphones: false,
      bluetoothAudio: false,
    ),
    'phone' || 'tablet' => const DeviceInfo(
      tv: false,
      touch: true,
      microphone: true,
      logicalPixelsPerInch: 160,
      headphones: false,
      bluetoothAudio: false,
    ),
    _ => desktop,
  };

  static Future<DeviceInfo> load() async {
    if (kIsWeb || !(defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS)) {
      return simulated(_simulated);
    }
    try {
      final m = await _channel.invokeMapMethod<String, Object?>('info') ?? const {};
      var xdpi = (m['xdpi'] as num?)?.toDouble() ?? 160;
      if (!(xdpi > 0)) xdpi = 160;
      var density = (m['density'] as num?)?.toDouble() ?? 1;
      if (!(density > 0)) density = 1;
      return DeviceInfo(
        tv: m['tv'] as bool? ?? false,
        touch: m['touch'] as bool? ?? true,
        microphone: m['microphone'] as bool? ?? true,
        logicalPixelsPerInch: xdpi / density,
        headphones: m['headphones'] as bool? ?? false,
        bluetoothAudio: m['bluetoothAudio'] as bool? ?? false,
        qualcommNpu: m['qualcommNpu'] as bool? ?? false,
      );
    } catch (_) {
      // OEM builds can send odd types; a bad reading must not block startup.
      return simulated('phone');
    }
  }
}
