import AVFoundation
import CoreMIDI
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  // The plugin's id starts with the CoreMIDI device reference: "<device>:<entity>[:<port>]".
  static func midiHardware(_ id: String?) -> String? {
    guard let first = id?.split(separator: ":").first, let ref = MIDIDeviceRef(first) else { return nil }
    var vendorProduct: Int32 = 0
    guard MIDIObjectGetIntegerProperty(ref, kMIDIPropertyUSBVendorProduct, &vendorProduct) == noErr,
      vendorProduct != 0
    else { return nil }
    let vp = UInt32(bitPattern: vendorProduct)
    var type = String(format: "usb:%04x:%04x", vp >> 16, vp & 0xFFFF)
    var location: Int32 = 0
    if MIDIObjectGetIntegerProperty(ref, kMIDIPropertyUSBLocationID, &location) == noErr, location != 0 {
      type += String(format: "@%08x", UInt32(bitPattern: location))
    }
    return type
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "PianoDevice") else { return }
    let channel = FlutterMethodChannel(name: "piano/device", binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { call, result in
      if call.method == "midiHardware" {
        result(AppDelegate.midiHardware(call.arguments as? String))
        return
      }
      guard call.method == "info" else {
        result(FlutterMethodNotImplemented)
        return
      }
      let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
      let headphones = outputs.contains { $0.portType == .headphones || $0.portType == .usbAudio }
      let bluetooth = outputs.contains {
        $0.portType == .bluetoothA2DP || $0.portType == .bluetoothLE || $0.portType == .bluetoothHFP
      }
      let scale = Double(UIScreen.main.scale)
      // Points per inch: about 132 on iPads, 163 on iPhones.
      let pointsPerInch = UIDevice.current.userInterfaceIdiom == .pad ? 132.0 : 163.0
      result([
        "tv": false,
        "touch": true,
        "microphone": true,
        "xdpi": pointsPerInch * scale,
        "density": scale,
        "headphones": headphones,
        "bluetoothAudio": bluetooth,
      ])
    }
  }
}
