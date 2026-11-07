import AudioToolbox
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

    // iOS-реализация канала звука сканера (на Android — ToneGenerator в MainActivity).
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "KassaSoundPlugin") {
      let channel = FlutterMethodChannel(
        name: "kassa/sound",
        binaryMessenger: registrar.messenger()
      )
      channel.setMethodCallHandler { call, result in
        guard call.method == "playBeep" else {
          result(FlutterMethodNotImplemented)
          return
        }
        AudioServicesPlaySystemSound(1104)
        result(true)
      }
    }
  }
}
