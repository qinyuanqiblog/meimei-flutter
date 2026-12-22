import AVFoundation
import Flutter
import MediaPlayer
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  /// Shared with SceneDelegate so brightness restore works under UIScene lifecycle.
  static var savedSystemBrightness: CGFloat?
  static var playerBrightnessOverride: CGFloat?

  private var hiddenVolumeView: MPVolumeView?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  /// Fallback when SceneDelegate is not used (older hosts).
  override func applicationWillResignActive(_ application: UIApplication) {
    AppDelegate.restoreSystemBrightnessIfNeeded()
    super.applicationWillResignActive(application)
  }

  override func applicationDidBecomeActive(_ application: UIApplication) {
    super.applicationDidBecomeActive(application)
    AppDelegate.reapplyPlayerBrightnessIfNeeded()
  }

  static func restoreSystemBrightnessIfNeeded() {
    if let saved = savedSystemBrightness {
      UIScreen.main.brightness = saved
    }
  }

  static func reapplyPlayerBrightnessIfNeeded() {
    if let override = playerBrightnessOverride {
      if savedSystemBrightness == nil {
        savedSystemBrightness = UIScreen.main.brightness
      }
      UIScreen.main.brightness = override
    }
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "MeimeiDeviceControl") {
      let channel = FlutterMethodChannel(
        name: "meimei/device_control",
        binaryMessenger: registrar.messenger()
      )
      channel.setMethodCallHandler { [weak self] call, result in
        guard let self = self else {
          result(nil)
          return
        }
        switch call.method {
        case "getVolume":
          let session = AVAudioSession.sharedInstance()
          try? session.setActive(true)
          result(Double(session.outputVolume))
        case "setVolume":
          let args = call.arguments as? [String: Any]
          let value = (args?["value"] as? NSNumber)?.doubleValue ?? 0.0
          self.setSystemVolume(Float(max(0.0, min(1.0, value))))
          result(nil)
        case "getBrightness":
          result(Double(UIScreen.main.brightness))
        case "setBrightness":
          let args = call.arguments as? [String: Any]
          let value = (args?["value"] as? NSNumber)?.doubleValue ?? 0.5
          let clamped = CGFloat(max(0.0, min(1.0, value)))
          if AppDelegate.savedSystemBrightness == nil {
            AppDelegate.savedSystemBrightness = UIScreen.main.brightness
          }
          AppDelegate.playerBrightnessOverride = clamped
          UIScreen.main.brightness = clamped
          result(nil)
        case "resetBrightness":
          if let saved = AppDelegate.savedSystemBrightness {
            UIScreen.main.brightness = saved
          }
          AppDelegate.savedSystemBrightness = nil
          AppDelegate.playerBrightnessOverride = nil
          result(nil)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }
  }

  private func ensureVolumeSlider() -> UISlider? {
    if hiddenVolumeView == nil {
      let volumeView = MPVolumeView(frame: CGRect(x: -1000, y: -1000, width: 1, height: 1))
      volumeView.alpha = 0.01
      if let scene = UIApplication.shared.connectedScenes
        .compactMap({ $0 as? UIWindowScene })
        .first,
        let keyWindow = scene.windows.first(where: { $0.isKeyWindow }) ?? scene.windows.first
      {
        keyWindow.addSubview(volumeView)
      }
      hiddenVolumeView = volumeView
    }
    return hiddenVolumeView?.subviews.compactMap { $0 as? UISlider }.first
  }

  private func setSystemVolume(_ value: Float) {
    DispatchQueue.main.async { [weak self] in
      guard let slider = self?.ensureVolumeSlider() else { return }
      slider.setValue(value, animated: false)
      slider.sendActions(for: .touchUpInside)
    }
  }
}
