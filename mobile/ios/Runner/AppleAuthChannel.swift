import AuthenticationServices
import CryptoKit
import Flutter
import UIKit

/// Sign in with Apple 的原生實作。
///
/// 使用 `ASAuthorizationAppleIDProvider` 取得身分令牌（identity token）與
/// 使用者姓名，再透過 platform channel 交給 Flutter 層。
///
/// 伺服器端會驗證令牌的簽章、iss、aud、exp 與 nonce，
/// 原生層不做身分判定。
final class AppleAuthChannel: NSObject, FlutterPlugin {
  private static let channelName = "assetpilot/apple_auth"
  private let performAuthorization: (ASAuthorizationController) -> Void
  private var activeAuthorization: (controller: ASAuthorizationController, delegate: AppleAuthDelegate)?

  init(performAuthorization: @escaping (ASAuthorizationController) -> Void = { $0.performRequests() }) {
    self.performAuthorization = performAuthorization
    super.init()
  }

  static func register(with registrar: FlutterPluginRegistrar?) {
    guard let registrar else { return }
    let channel = FlutterMethodChannel(
      name: channelName,
      binaryMessenger: registrar.messenger()
    )
    let instance = AppleAuthChannel()
    registrar.addMethodCallDelegate(instance, channel: channel)
    registrar.register(AppleSignInButtonFactory(messenger: registrar.messenger()),
                       withId: "assetpilot/apple_sign_in_button")
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "signIn":
      signIn(call: call, result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func signIn(call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard let args = call.arguments as? [String: Any] else {
      result(FlutterError(code: "failed", message: "missing arguments", details: nil))
      return
    }
    let clientId = (args["clientId"] as? String) ?? ""
    let nonce = (args["nonce"] as? String) ?? ""
    guard !clientId.isEmpty else {
      result(FlutterError(code: "not_supported", message: "missing client id", details: nil))
      return
    }
    guard activeAuthorization == nil else {
      result(FlutterError(code: "failed", message: "Apple 授權正在進行中", details: nil))
      return
    }

    let request = ASAuthorizationAppleIDProvider().createRequest()
    request.requestedScopes = [.fullName, .email]
    if !nonce.isEmpty {
      // Go 會用相同的 SHA-256 十六進位值驗證 identity token 的 nonce。
      request.nonce = AppleAuthChannel.sha256Hex(nonce)
    }

    let controller = ASAuthorizationController(authorizationRequests: [request])
    let delegate = AppleAuthDelegate(request: request)
    controller.delegate = delegate
    controller.presentationContextProvider = delegate
    // ASAuthorizationController 對 delegate 與 presentationContextProvider 只保留弱參照。
    activeAuthorization = (controller, delegate)
    delegate.completion = { [weak self, weak delegate] outcome in
      guard let self, let delegate, self.activeAuthorization?.delegate === delegate else { return }
      self.activeAuthorization = nil
      switch outcome {
      case .success(let credential):
        guard let token = credential.identityToken,
              let tokenString = String(data: token, encoding: .utf8),
              let code = credential.authorizationCode,
              let codeString = String(data: code, encoding: .utf8) else {
          result(FlutterError(code: "failed", message: "missing Apple credential", details: nil))
          return
        }
        var payload: [String: Any] = [
          "identityToken": tokenString, "authorizationCode": codeString,
        ]
        if let fullName = credential.fullName {
          // Apple 只在首次授權時提供姓名；之後以「姓 名」或「名」組裝。
          // givenName／familyName 皆為選填，故先攤平 nil 再去除空白項。
          let composed = [fullName.givenName, fullName.familyName]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
          if !composed.isEmpty {
            payload["fullName"] = composed
          }
        }
        result(payload)
      case .cancelled:
        result(FlutterError(code: "cancelled", message: "user cancelled", details: nil))
      case .failed(let error):
        result(FlutterError(code: "failed", message: error.localizedDescription, details: nil))
      }
    }
    performAuthorization(controller)
  }

  /// SHA-256 十六進位字串。Apple 要求 nonce 以 SHA256 雜湊傳遞。
  static func sha256Hex(_ input: String) -> String {
    let digest = SHA256.hash(data: Data(input.utf8))
    return digest.map { String(format: "%02x", $0) }.joined()
  }
}

/// 持有原生授權流程的 delegate，並在完成後回呼 Flutter。
final class AppleAuthDelegate: NSObject, ASAuthorizationControllerDelegate,
  ASAuthorizationControllerPresentationContextProviding
{
  enum Outcome {
    case success(ASAuthorizationAppleIDCredential)
    case cancelled
    case failed(Error)
  }

  private let request: ASAuthorizationAppleIDRequest
  var completion: ((Outcome) -> Void)?

  init(request: ASAuthorizationAppleIDRequest) {
    self.request = request
  }

  func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
    return UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap { $0.windows }
      .first { $0.isKeyWindow } ?? ASPresentationAnchor()
  }

  func authorizationController(
    controller: ASAuthorizationController,
    didCompleteWithAuthorization authorization: ASAuthorization
  ) {
    guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential else {
      completion?(.failed(AppleAuthError.missingCredential))
      return
    }
    completion?(.success(credential))
  }

  func authorizationController(
    controller: ASAuthorizationController,
    didCompleteWithError error: Error
  ) {
    if let authError = error as? ASAuthorizationError,
      authError.code == .canceled {
      completion?(.cancelled)
      return
    }
    completion?(.failed(error))
  }
}

enum AppleAuthError: LocalizedError {
  case missingCredential

  var errorDescription: String? {
    switch self {
    case .missingCredential:
      return "Apple 授權未回傳身分憑證"
    }
  }
}

/// 以系統提供的樣式及無障礙標籤呈現 Apple 登入。
private final class AppleSignInButtonFactory: NSObject, FlutterPlatformViewFactory {
  let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
  }

  func create(withFrame frame: CGRect, viewIdentifier id: Int64, arguments args: Any?)
      -> FlutterPlatformView {
    AppleSignInButtonView(frame: frame, id: id, messenger: messenger)
  }
}

private final class AppleSignInButtonView: NSObject, FlutterPlatformView {
  let button = ASAuthorizationAppleIDButton(type: .signIn, style: .black)
  let channel: FlutterMethodChannel

  init(frame: CGRect, id: Int64, messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(
      name: "assetpilot/apple_sign_in_button/\(id)", binaryMessenger: messenger)
    super.init()
    button.frame = frame
    button.cornerRadius = 16
    button.addTarget(self, action: #selector(pressed), for: .touchUpInside)
  }

  func view() -> UIView { button }

  @objc private func pressed() { channel.invokeMethod("pressed", arguments: nil) }
}
