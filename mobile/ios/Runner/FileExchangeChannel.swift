import Flutter
import UIKit
import UniformTypeIdentifiers

/// 用系統的「檔案」畫面挑檔案和存檔案，以及用分享選單傳文字，都不需要任何權限。
///
/// 複製都交給系統和檔案搬移，不會把整個檔案讀進記憶體。
/// Dart 端在 `lib/platform/file_exchange.dart` 與 `share_text.dart`。
final class FileExchangeChannel: NSObject, FlutterPlugin, UIDocumentPickerDelegate,
  UIAdaptivePresentationControllerDelegate
{
  static let channelName = "assetpilot/files"

  /// 等著使用者選好的那一次。只在主執行緒使用。
  private enum Waiting {
    case pick(to: URL, FlutterResult)
    case save(FlutterResult)
  }

  private var waiting: Waiting?

  static func register(with registrar: FlutterPluginRegistrar?) {
    guard let registrar else { return }
    let channel = FlutterMethodChannel(
      name: channelName,
      binaryMessenger: registrar.messenger()
    )
    registrar.addMethodCallDelegate(FileExchangeChannel(), channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "pick":
      guard let to = args["to"] as? String else { return result(Self.failed("沒有檔案位置")) }
      let types = Self.types(for: args["extensions"] as? [String] ?? [])
      show(
        UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true),
        for: .pick(to: URL(fileURLWithPath: to), result), result)
    case "save":
      guard let from = args["from"] as? String else { return result(Self.failed("沒有檔案位置")) }
      show(
        UIDocumentPickerViewController(
          forExporting: [URL(fileURLWithPath: from)], asCopy: true),
        for: .save(result), result)
    case "share":
      guard let text = args["text"] as? String, let top = Self.topController() else {
        return result(false)
      }
      let sheet = UIActivityViewController(activityItems: [text], applicationActivities: nil)
      // iPad 的選單會指著這個位置。沒有給的話系統會讓 App 當掉。
      sheet.popoverPresentationController?.sourceView = top.view
      sheet.popoverPresentationController?.sourceRect =
        Self.rect(args["from"]) ?? CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 1, height: 1)
      top.present(sheet, animated: true)
      result(true)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// Dart 送來的 `[x, y, 寬, 高]`。
  static func rect(_ value: Any?) -> CGRect? {
    guard let at = value as? [Double], at.count == 4 else { return nil }
    return CGRect(x: at[0], y: at[1], width: at[2], height: at[3])
  }

  private func show(
    _ picker: UIDocumentPickerViewController, for next: Waiting, _ result: @escaping FlutterResult
  ) {
    guard waiting == nil else {
      return result(FlutterError(code: "busy", message: "上一個還沒選完", details: nil))
    }
    guard let top = Self.topController() else {
      return result(FlutterError(code: "no_screen", message: nil, details: nil))
    }
    waiting = next
    picker.delegate = self
    picker.allowsMultipleSelection = false
    top.present(picker, animated: true)
    // 往下滑關掉時也要回答，不然 Dart 會一直等。
    picker.presentationController?.delegate = self
  }

  func documentPicker(
    _ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]
  ) {
    guard let now = waiting else { return }
    guard let url = urls.first else { return cancel() }
    waiting = nil
    switch now {
    case .save(let result):
      result(true)
    case .pick(let to, let result):
      // 系統已經把檔案複製到 App 的暫存資料夾，搬過去就好。
      DispatchQueue.global(qos: .userInitiated).async {
        let reply: Any?
        do {
          try Self.move(url, to: to)
          reply = url.lastPathComponent
        } catch {
          reply = Self.failed(error.localizedDescription)
        }
        DispatchQueue.main.async { result(reply) }
      }
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    cancel()
  }

  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    cancel()
  }

  private func cancel() {
    guard let now = waiting else { return }
    waiting = nil
    switch now {
    case .save(let result): result(false)
    case .pick(_, let result): result(nil)
    }
  }

  private static func failed(_ message: String) -> FlutterError {
    FlutterError(code: "failed", message: message, details: nil)
  }

  static func move(_ from: URL, to: URL) throws {
    if FileManager.default.fileExists(atPath: to.path) {
      try FileManager.default.removeItem(at: to)
    }
    try FileManager.default.moveItem(at: from, to: to)
  }

  /// 系統不認得的副檔名（例如 `.apb`）只要有一個，就讓所有檔案都能選，不會選不到。
  static func types(for extensions: [String]) -> [UTType] {
    let known = extensions.compactMap { UTType(filenameExtension: $0) }.filter { !$0.isDynamic }
    return known.isEmpty || known.count < extensions.count ? [.data] : known
  }

  /// 現在最上面的畫面。App 裡可能已經開著別的系統視窗。
  private static func topController() -> UIViewController? {
    let windows = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap { $0.windows }
    var top = (windows.first { $0.isKeyWindow } ?? windows.first)?.rootViewController
    while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
    return top
  }
}
