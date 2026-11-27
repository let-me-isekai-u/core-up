import AVFoundation
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  /// Retained so short workout cues are not deallocated mid-playback.
  private var corePlayers: [String: AVAudioPlayer] = [:]

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    // Core-Up: expose the device IANA time zone for Premium calendar dates.
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "CoreUpTimeZone") {
      let channel = FlutterMethodChannel(name: "coreup/timezone", binaryMessenger: registrar.messenger())
      channel.setMethodCallHandler { call, result in
        if call.method == "getLocalTimezone" {
          result(TimeZone.current.identifier)
        } else {
          result(FlutterMethodNotImplemented)
        }
      }
    }
    // Core-Up: bundled workout sound cues (no third-party audio package).
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "CoreUpSound") {
      let channel = FlutterMethodChannel(name: "coreup/sound", binaryMessenger: registrar.messenger())
      channel.setMethodCallHandler { [weak self] call, result in
        guard call.method == "play",
              let args = call.arguments as? [String: Any],
              let asset = args["asset"] as? String else {
          result(FlutterMethodNotImplemented)
          return
        }
        self?.playCoreSound(asset: asset, key: registrar.lookupKey(forAsset: asset))
        result(nil)
      }
    }
  }

  private func playCoreSound(asset: String, key: String) {
    guard let path = Bundle.main.path(forResource: key, ofType: nil) else { return }
    // .ambient follows the Ring/Silent switch and system volume, and mixes with music.
    try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default, options: [.mixWithOthers])
    let player: AVAudioPlayer
    if let cached = corePlayers[asset] {
      player = cached
    } else {
      guard let created = try? AVAudioPlayer(contentsOf: URL(fileURLWithPath: path)) else { return }
      created.prepareToPlay()
      corePlayers[asset] = created
      player = created
    }
    player.currentTime = 0
    player.play()
  }
}
