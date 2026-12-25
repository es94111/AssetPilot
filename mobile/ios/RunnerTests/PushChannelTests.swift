import UserNotifications
import XCTest

@testable import Runner

/// 點通知要打開哪一頁，以及怎麼把權限狀態告訴 Dart。
class PushChannelTests: XCTestCase {

  func test只接受單純的頁面名稱() {
    XCTAssertEqual(PushChannel.link(to: "accounts")?.absoluteString, "assetpilot://notification/accounts")
    for bad in [nil, "", "../ledger", "a?token=x", "Accounts", "https://example.com"] as [String?] {
      XCTAssertEqual(PushChannel.link(to: bad)?.absoluteString, "assetpilot://notification/home")
    }
  }

  func test權限狀態() {
    XCTAssertEqual(PushChannel.name(of: .notDetermined), "unknown")
    XCTAssertEqual(PushChannel.name(of: .denied), "denied")
    XCTAssertEqual(PushChannel.name(of: .authorized), "granted")
    XCTAssertEqual(PushChannel.name(of: .provisional), "granted")
  }

  func test點通知的連結會交給深層連結佇列() throws {
    DeepLinkChannel.resetForTesting()
    DeepLinkChannel.handle(url: try XCTUnwrap(PushChannel.link(to: "budget")))
    XCTAssertEqual(DeepLinkChannel.receivedLinksForTesting, ["assetpilot://notification/budget"])
    XCTAssertEqual(DeepLinkChannel.pendingCountForTesting, 1)
    DeepLinkChannel.resetForTesting()
  }
}
