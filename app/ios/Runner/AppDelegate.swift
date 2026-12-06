import AVFoundation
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

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "PianoDevice") else { return }
    let channel = FlutterMethodChannel(name: "piano/device", binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { call, result in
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
