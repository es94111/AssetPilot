import Flutter
import UIKit
import UserNotifications

/// 手機通知：詢問權限、向 Apple 登記這支手機，以及處理點通知。
///
/// 伺服器直接把通知送到 Apple（APNs），App 不需要 Firebase。
/// Dart 端在 `lib/platform/push_service.dart`，伺服器端在 `server/internal/push/apns.go`。
///
/// 點通知會變成 `assetpilot://notification/<頁面>`，交給 `DeepLinkChannel`。
/// 冷啟動或還沒登入時，連結會留在那裡的佇列，和 Widget 的連結走同一條路。
final class PushChannel: NSObject, FlutterPlugin, UNUserNotificationCenterDelegate {
  static let channelName = "assetpilot/push"
  static let shared = PushChannel()

  /// 等著拿裝置權杖的人。只在主執行緒使用。
  private var waiting: [FlutterResult] = []

  /// 要在 App 啟動完成以前設定，冷啟動時點的那一則通知才收得到。
  static func install() {
    UNUserNotificationCenter.current().delegate = shared
  }

  static func register(with registrar: FlutterPluginRegistrar?) {
    guard let registrar else { return }
    let channel = FlutterMethodChannel(
      name: channelName,
      binaryMessenger: registrar.messenger()
    )
    registrar.addMethodCallDelegate(shared, channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "status":
      UNUserNotificationCenter.current().getNotificationSettings { settings in
        let status = PushChannel.name(of: settings.authorizationStatus)
        DispatchQueue.main.async { result(status) }
      }
    case "request":
      UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) {
        granted, _ in
        DispatchQueue.main.async { result(granted) }
      }
    case "register":
      waiting.append(result)
      // 結果由 AppDelegate 的兩個回呼送回來。
      UIApplication.shared.registerForRemoteNotifications()
    case "unregister":
      UIApplication.shared.unregisterForRemoteNotifications()
      UNUserNotificationCenter.current().removeAllDeliveredNotifications()
      result(nil)
    case "openSettings":
      if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
        UIApplication.shared.open(url)
      }
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// granted：會顯示。unknown：還沒問過。denied：使用者不要，只能到系統設定打開。
  static func name(of status: UNAuthorizationStatus) -> String {
    switch status {
    case .notDetermined: return "unknown"
    case .denied: return "denied"
    default: return "granted"
    }
  }

  // MARK: - AppDelegate 的回呼

  func registered(token: Data) {
    finish(token.map { String(format: "%02x", $0) }.joined())
  }

  func failed(_ error: Error) {
    finish(
      FlutterError(code: "REGISTER_FAILED", message: error.localizedDescription, details: nil)
    )
  }

  private func finish(_ value: Any) {
    let callbacks = waiting
    waiting.removeAll()
    for callback in callbacks { callback(value) }
  }

  // MARK: - UNUserNotificationCenterDelegate

  /// App 開著時也要看得到。
  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler([.banner, .list, .sound])
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    if response.actionIdentifier == UNNotificationDefaultActionIdentifier {
      let target = response.notification.request.content.userInfo["target"] as? String
      if let url = PushChannel.link(to: target) {
        DeepLinkChannel.handle(url: url)
      }
    }
    completionHandler()
  }

  /// 點下去要打開的頁面。只接受小寫英文，其他一律打開首頁。能打開哪些頁由 Dart 決定。
  static func link(to target: String?) -> URL? {
    var page = "home"
    if let target, target.range(of: "^[a-z]{1,30}$", options: .regularExpression) != nil {
      page = target
    }
    return URL(string: "assetpilot://notification/\(page)")
  }
}
