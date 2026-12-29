import AuthenticationServices
import CryptoKit
import Flutter
import XCTest

@testable import Runner

/// Sign in with Apple 原生通道的測試。
///
/// App 傳給 Apple 的 nonce 是 SHA-256 十六進位字串，Go 會用同樣格式驗證。
class AppleAuthChannelTests: XCTestCase {

  func test保留Apple授權直到回呼並允許重試() throws {
    weak var activeController: ASAuthorizationController?
    var authorizationCount = 0
    let channel = AppleAuthChannel { controller in
      activeController = controller
      authorizationCount += 1
    }
    let call = FlutterMethodCall(
      methodName: "signIn",
      arguments: ["clientId": "com.assetpilot.assetpilot", "nonce": "nonce"]
    )
    var firstResults: [String?] = []

    autoreleasepool {
      channel.handle(call) { firstResults.append(($0 as? FlutterError)?.code) }
    }

    let controller = try XCTUnwrap(activeController)
    let delegate = try XCTUnwrap(controller.delegate as? AppleAuthDelegate)
    XCTAssertTrue(firstResults.isEmpty)
    channel.handle(call) { XCTAssertEqual(($0 as? FlutterError)?.code, "failed") }
    XCTAssertEqual(authorizationCount, 1)

    delegate.authorizationController(
      controller: controller, didCompleteWithError: ASAuthorizationError(.canceled))
    XCTAssertEqual(firstResults, ["cancelled"])

    var retryResults: [String?] = []
    channel.handle(call) { retryResults.append(($0 as? FlutterError)?.code) }
    XCTAssertEqual(authorizationCount, 2)
    XCTAssertTrue(retryResults.isEmpty)

    let retryController = try XCTUnwrap(activeController)
    let retryDelegate = try XCTUnwrap(retryController.delegate as? AppleAuthDelegate)
    retryDelegate.authorizationController(
      controller: retryController, didCompleteWithError: ASAuthorizationError(.failed))
    XCTAssertEqual(retryResults, ["failed"])
  }

  func testSHA256Hex產生標準小寫十六進位字串() {
    let hash = AppleAuthChannel.sha256Hex("hello")

    XCTAssertEqual(hash.count, 64, "SHA-256 應為 32 bytes＝64 個十六進位字元")
    XCTAssertEqual(hash, hash.lowercased(), "雜湊值必須為小寫")
    XCTAssertTrue(
      hash.allSatisfy { $0.isHexDigit },
      "雜湊值只能包含十六進位字元"
    )
  }

  func testSHA256Hex與標準函式庫一致() {
    // 用 CryptoKit 獨立算一次，確保實作沒有偏差。
    let input = "assetpilot-nonce-12345"
    let expected = SHA256.hash(data: Data(input.utf8))
      .map { String(format: "%02x", $0) }
      .joined()

    XCTAssertEqual(AppleAuthChannel.sha256Hex(input), expected)
  }

  func testSHA256Hex對相同輸入產生相同結果() {
    // nonce 雜湊必須是確定性的：同一次登入流程中，重複呼叫要得到相同值。
    let input = "deterministic-nonce"
    XCTAssertEqual(
      AppleAuthChannel.sha256Hex(input),
      AppleAuthChannel.sha256Hex(input)
    )
  }

  func testSHA256Hex對不同輸入產生不同結果() {
    XCTAssertNotEqual(
      AppleAuthChannel.sha256Hex("nonce-a"),
      AppleAuthChannel.sha256Hex("nonce-b")
    )
  }

  func testSHA256Hex可處理空字串() {
    // 空字串的 SHA-256 是已知常數；雜湊函式不該因此拋錯。
    XCTAssertEqual(
      AppleAuthChannel.sha256Hex(""),
      "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
    )
  }
}
