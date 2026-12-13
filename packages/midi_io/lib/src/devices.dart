import 'package:score_model/score_model.dart';

enum MidiLink { usb, ble, network, virtual }

/// A MIDI device as the app sees it. [hasInput] means the app can receive
/// from it, [hasOutput] means the app can send to it.
class MidiDeviceInfo {
  const MidiDeviceInfo({
    required this.id,
    required this.name,
    required this.link,
    this.hasInput = true,
    this.hasOutput = true,
    this.hardware,
  });

  final String id;
  final String name;
  final MidiLink link;
  final bool hasInput;
  final bool hasOutput;

  /// What and where the device is when the platform tells, like `usb:04d9:b574@1-5`
  /// (vendor:product at a USB port); null when it does not.
  final String? hardware;

  /// What remembers the device: the same one on the same port keeps its settings,
  /// another with the same name does not.
  String get key => hardware == null ? name : '$name @ $hardware';

  MidiDeviceInfo copyWith({String? id, String? hardware}) => MidiDeviceInfo(
    id: id ?? this.id,
    name: name,
    link: link,
    hasInput: hasInput,
    hasOutput: hasOutput,
    hardware: hardware ?? this.hardware,
  );

  @override
  bool operator ==(Object other) =>
      other is MidiDeviceInfo &&
      other.id == id &&
      other.name == name &&
      other.link == link &&
      other.hasInput == hasInput &&
      other.hasOutput == hasOutput &&
      other.hardware == hardware;

  @override
  int get hashCode => Object.hash(id, name, link, hasInput, hasOutput, hardware);

  @override
  String toString() => 'MidiDeviceInfo($id, $name, ${link.name}, in: $hasInput, out: $hasOutput, $hardware)';
}

/// What an open connection delivers (7.2).
class MidiPortCapabilities {
  const MidiPortCapabilities({required this.timestampedIn, required this.timestampedOut, required this.echoesInput});

  /// Received events carry platform time; false means arrival time is used.
  final bool timestampedIn;

  /// Sends are handed to the platform with their due time; false means they
  /// are fired from a lookahead timer.
  final bool timestampedOut;

  /// The device sends back what it receives, so the loop guard is active.
  final bool echoesInput;

  InputCapabilities get input => InputCapabilities.midi.copyWith(timestamped: timestampedIn);

  MidiPortCapabilities copyWith({bool? timestampedIn, bool? timestampedOut, bool? echoesInput}) => MidiPortCapabilities(
    timestampedIn: timestampedIn ?? this.timestampedIn,
    timestampedOut: timestampedOut ?? this.timestampedOut,
    echoesInput: echoesInput ?? this.echoesInput,
  );

  @override
  bool operator ==(Object other) =>
      other is MidiPortCapabilities &&
      other.timestampedIn == timestampedIn &&
      other.timestampedOut == timestampedOut &&
      other.echoesInput == echoesInput;

  @override
  int get hashCode => Object.hash(timestampedIn, timestampedOut, echoesInput);

  @override
  String toString() => 'MidiPortCapabilities(in: $timestampedIn, out: $timestampedOut, echoes: $echoesInput)';
}

enum MidiBleStatus {
  /// Not started.
  idle,

  /// Scanning for BLE MIDI devices.
  scanning,

  /// Bluetooth is switched off.
  off,

  /// The user refused the Bluetooth permission.
  unauthorized,

  /// No Bluetooth on this device, or the BLE transport failed to start.
  unavailable,
}
