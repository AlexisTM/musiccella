import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:midi_io/midi_io.dart';

import 'midi_hardware.dart';

const _channel = MethodChannel('piano/device');

/// USBDEVFS_RESET, _IO('U', 20): the device drops off the bus and comes back, like a replug.
const _usbdevfsReset = 0x5514;
const _oRdwr = 2;

final _libc = DynamicLibrary.process();
final _ioctl = _libc
    .lookupFunction<Int32 Function(Int32, UnsignedLong, VarArgs<(Int32,)>), int Function(int, int, int)>('ioctl');
final _open = _libc
    .lookupFunction<Int32 Function(Pointer<Utf8>, Int32, VarArgs<(Int32,)>), int Function(Pointer<Utf8>, int, int)>(
      'open',
    );
final _close = _libc.lookupFunction<Int32 Function(Int32), int Function(int)>('close');
// Bionic names it __errno, glibc __errno_location.
final _errnoPtr =
    (_libc.providesSymbol('__errno_location') ? _libc.lookup('__errno_location') : _libc.lookup('__errno'))
        .cast<NativeFunction<Pointer<Int32> Function()>>()
        .asFunction<Pointer<Int32> Function()>();

String _errno() {
  final e = _errnoPtr().value;
  return switch (e) {
    1 => 'EPERM, not permitted',
    13 => 'EACCES, no permission',
    16 => 'EBUSY, busy',
    19 => 'ENODEV, gone',
    25 => 'ENOTTY, not a USB device',
    _ => 'error $e',
  };
}

/// Resets a USB MIDI keyboard as unplugging it would, and says what happened.
typedef UsbReset = Future<String> Function(MidiDeviceInfo device, void Function(int attempt, int of) progress);

final usbResetProvider = Provider<UsbReset>((ref) => resetMidiUsb);

String _cameBack(MidiDeviceInfo device, int tries) =>
    '${device.name} reconnected after ${tries == 1 ? '1 reset' : '$tries resets'}.';

Future<String> resetMidiUsb(MidiDeviceInfo device, void Function(int attempt, int of) progress) async {
  if (device.link != MidiLink.usb) return '${device.name} is not a USB keyboard.';
  if (Platform.isAndroid) {
    // A reset alone leaves the glitch; the kernel re-enumerating the keyboard, as a replug
    // does, clears it, and a glitched keyboard makes it do so after one of a few resets.
    for (var attempt = 1; attempt <= 8; attempt++) {
      progress(attempt, 8);
      final int fd;
      try {
        fd = await _channel.invokeMethod<int>('midiUsbOpen', device.id) ?? -1;
      } on PlatformException catch (e) {
        if (e.code == 'nousb' && attempt > 1) return _cameBack(device, attempt - 1);
        return 'Could not reset ${device.name}: ${e.message}';
      }
      final failed = _ioctl(fd, _usbdevfsReset, 0) < 0 ? _errno() : null;
      await _channel.invokeMethod<int>('midiUsbClose', device.id);
      if (failed != null && failed.startsWith('ENODEV')) return _cameBack(device, attempt);
      if (failed != null) return 'Android refused the reset ($failed). Unplug and plug it back instead.';
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    return 'Reset ${device.name} 8 times but it did not reconnect. Unplug and plug it back instead.';
  }
  if (Platform.isLinux) {
    final node = linuxUsbNode(device.id);
    if (node == null) return 'Could not find the USB device behind ${device.name}.';
    final path = node.toNativeUtf8();
    final fd = _open(path, _oRdwr, 0);
    final opened = fd < 0 ? _errno() : null;
    malloc.free(path);
    if (opened != null) return 'No access to $node ($opened). A udev rule can allow it.';
    try {
      return _ioctl(fd, _usbdevfsReset, 0) < 0
          ? 'The reset was refused (${_errno()}).'
          : 'Reset sent to ${device.name}; it reconnects in a moment.';
    } finally {
      _close(fd);
    }
  }
  return 'Resetting a USB keyboard is not available here. Unplug it and plug it back.';
}
