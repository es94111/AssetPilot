import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    let defaults = UserDefaults.standard
    // 只清除 App 舊版自行寫入的語系設定。
    if let bundleID = Bundle.main.bundleIdentifier,
       let preferences = defaults.persistentDomain(forName: bundleID),
       let language = preferences["assetpilot.appLanguage"] as? String {
      if preferences["AppleLanguages"] as? [String] == [language] {
        defaults.removeObject(forKey: "AppleLanguages")
      }
      defaults.removeObject(forKey: "assetpilot.appLanguage")
    }
    PushChannel.install()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  /// Apple 給了這支手機的權杖。
  override func application(
    _ application: UIApplication,
    didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
  ) {
    PushChannel.shared.registered(token: deviceToken)
    super.application(
      application, didRegisterForRemoteNotificationsWithDeviceToken: deviceToken)
  }

  override func application(
    _ application: UIApplication,
    didFailToRegisterForRemoteNotificationsWithError error: Error
  ) {
    PushChannel.shared.failed(error)
    super.application(
      application, didFailToRegisterForRemoteNotificationsWithError: error)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    let registry = engineBridge.pluginRegistry
    GeneratedPluginRegistrant.register(with: registry)
    AppGroupChannel.register(with: registry.registrar(forPlugin: "AppGroupChannel"))
    AccessibilityChannel.register(with: registry.registrar(forPlugin: "AccessibilityChannel"))
    AppleAuthChannel.register(with: registry.registrar(forPlugin: "AppleAuthChannel"))
    OfflineFileCryptoChannel.register(with: registry.registrar(forPlugin: "OfflineFileCryptoChannel"))
    WidgetReloadChannel.register(with: registry.registrar(forPlugin: "WidgetReloadChannel"))
    DeepLinkChannel.register(with: registry.registrar(forPlugin: "DeepLinkChannel"))
    PushChannel.register(with: registry.registrar(forPlugin: "PushChannel"))
    FileExchangeChannel.register(with: registry.registrar(forPlugin: "FileExchangeChannel"))
    if let registrar = registry.registrar(forPlugin: "DeviceZoneChannel") {
      // 這支手機在哪個時區，以及指定的時區現在和 UTC 差幾秒。Dart 端在 `lib/platform/device_zone.dart`。
      FlutterMethodChannel(name: "assetpilot/zone", binaryMessenger: registrar.messenger())
        .setMethodCallHandler { call, result in
          let asked = (call.arguments as? String).flatMap { TimeZone(identifier: $0) }
          var reply: [String: Any] = ["local": TimeZone.current.identifier]
          if let asked { reply["seconds"] = asked.secondsFromGMT() }
          result(reply)
        }
    }
    if let registrar = registry.registrar(forPlugin: "NotificationCaptureChannel") {
      NotificationCaptureChannel.register(with: registrar)
    }
  }

  /// 舊式（無場景）的 URL 回呼入口。
  ///
  /// 本專案使用 `UIScene`（`SceneDelegate`），正常情況下連結會走場景代理；
  /// 但系統仍可能以 AppDelegate 的方式送達（例如 App 尚未建立場景時）。
  /// 這裡統一交給 `DeepLinkChannel`，確保兩條路徑都不漏。
  override func application(
    _ app: UIApplication,
    open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    DeepLinkChannel.handle(url: url)
    return super.application(app, open: url, options: options)
  }
}

/// 提供 App Group container 路徑給 Flutter 層（platform/app_group_store.dart）。
///
/// Flutter 套件未直接暴露 App Group container API，因此在此以 platform channel
/// 提供解析結果。只有在 App 已加入 App Group entitlement 時才會成功；
/// 失敗時回傳 nil，由 Dart 端退回 App 私有目錄。
final class AppGroupChannel: NSObject, FlutterPlugin {
  private static let channelName = "assetpilot/app_group"
  private static let appGroupId = "group.com.assetpilot.assetpilot"

  static func register(with registrar: FlutterPluginRegistrar?) {
    guard let registrar else { return }
    let channel = FlutterMethodChannel(
      name: channelName,
      binaryMessenger: registrar.messenger()
    )
    let instance = AppGroupChannel()
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "containerPath":
      guard let url = FileManager.default.containerURL(
        forSecurityApplicationGroupIdentifier: AppGroupChannel.appGroupId
      ) else {
        result(nil)
        return
      }
      result(url.path)
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}

/// 告訴 Flutter 使用者有沒有開「減少透明度」（ui/platform.dart 的 ApTransparency）。
///
/// Flutter 只提供「提高對比」，沒有提供這一項；開啟時底部導覽改為不透明。
final class AccessibilityChannel: NSObject, FlutterPlugin {
  private static let channelName = "assetpilot/accessibility"

  static func register(with registrar: FlutterPluginRegistrar?) {
    guard let registrar else { return }
    let channel = FlutterMethodChannel(
      name: channelName,
      binaryMessenger: registrar.messenger()
    )
    registrar.addMethodCallDelegate(AccessibilityChannel(), channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "reduceTransparency":
      result(UIAccessibility.isReduceTransparencyEnabled)
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
