import XCTest

@testable import Runner

/// 深層連結佇列的原生端單元測試。
///
/// 這組測試對應 `docs/ios-app-development-plan.md` 第 5.4 節
/// （Siri／捷徑深層連結）的連結交接規則。重點驗證三件事：
///
/// 1. 冷啟動時抵達的連結（Dart 端尚未監聽）不會遺失。
/// 2. 記帳入口與登入回呼可以「依 host 分取」，互不搶走對方的連結。
/// 3. 同一筆連結取出後即移除，不會被重複投遞（避免產生兩筆交易）。
class DeepLinkQueueTests: XCTestCase {

  private var queue = DeepLinkQueue()

  override func setUp() {
    super.setUp()
    queue = DeepLinkQueue()
  }

  // MARK: - 基本行為

  func testDart端尚未監聽時連結會留在待處理佇列() {
    queue.record("assetpilot://transaction/new?amount=120", hasListener: false)

    XCTAssertEqual(queue.pending.count, 1)
    XCTAssertEqual(
      queue.takePending(hosts: nil),
      "assetpilot://transaction/new?amount=120"
    )
  }

  func testDart端已在監聽時連結不進待處理佇列() {
    // 已即時投遞的連結不該再排隊，否則 Dart 端會收到兩次。
    queue.record("assetpilot://transaction/new?amount=120", hasListener: true)

    XCTAssertTrue(queue.pending.isEmpty)
    XCTAssertEqual(
      queue.latest(hosts: nil),
      "assetpilot://transaction/new?amount=120"
    )
  }

  func test取出後連結即從佇列移除() {
    queue.record("assetpilot://transaction/new", hasListener: false)

    XCTAssertNotNil(queue.takePending(hosts: nil))
    XCTAssertNil(queue.takePending(hosts: nil))
    XCTAssertTrue(queue.pending.isEmpty)
  }

  func test空佇列取回回傳nil() {
    XCTAssertNil(queue.takePending(hosts: nil))
    XCTAssertNil(queue.latest(hosts: nil))
  }

  // MARK: - 收哪些連結（和 `test/invite_link_test.dart` 同一組網址）

  private let token = String(repeating: "a1", count: 32)
  private let page = "https://asset.shao.one/settings/ledgers"

  func test信裡的網址換成App自己的格式() {
    for link in [
      "\(page)?invite=\(token)",
      "\(page)?invite=\(token)&utm_source=mail",
      "\(page)?fbclid=x&invite=\(token)#top",
      "\(page)?invited=1&invite=\(token)",
      "HTTPS://Asset.Shao.One/settings/ledgers?invite=\(token)",
      "https://asset.shao.one:443/settings/ledgers?invite=\(token)"
    ] {
      XCTAssertEqual(
        DeepLinkQueue.accepted(URL(string: link)!),
        "assetpilot://ledger/invite?token=\(token)",
        link
      )
    }
  }

  func test擁有者自己傳的網址沒有權杖() {
    for query in [
      "invited=1", "invited=1&openExternalBrowser=1", "openExternalBrowser=1&invited=1&fbclid=x"
    ] {
      let link = DeepLinkQueue.accepted(URL(string: "\(page)?\(query)")!)
      XCTAssertEqual(link, "assetpilot://ledger/invites", query)
      // 換好以後和記帳入口一樣，可以依 host 取回。
      XCTAssertEqual(DeepLinkQueue.host(of: link ?? ""), "ledger")
    }
  }

  func test被切斷的邀請碼也打開但內容不帶進來() {
    for cut in ["a1b2", "\(token)0", "../../x", "%E4%BD%A0"] {
      XCTAssertEqual(
        DeepLinkQueue.accepted(URL(string: "\(page)?invite=\(cut)")!),
        "assetpilot://ledger/invite?token=broken",
        cut
      )
    }
  }

  func testApp自己的格式不分大小寫() {
    XCTAssertEqual(
      DeepLinkQueue.accepted(URL(string: "AssetPilot://ledger/invites")!), "AssetPilot://ledger/invites")
  }

  func test其他網址一律不收() {
    for link in [
      "http://asset.shao.one/settings/ledgers?invite=\(token)",
      "http://asset.shao.one/settings/ledgers?invited=1",
      "https://asset.shao.one.evil.example/settings/ledgers?invite=\(token)",
      "https://evil.example/settings/ledgers?invite=\(token)",
      "https://evil.example/settings/ledgers?invited=1",
      "https://www.asset.shao.one/settings/ledgers?invite=\(token)",
      "https://asset.shao.one@evil.example/settings/ledgers?invite=\(token)",
      "https://user@asset.shao.one/settings/ledgers?invited=1",
      "https://asset.shao.one:8443/settings/ledgers?invite=\(token)",
      page,
      "\(page)?invite=",
      "\(page)?token=\(token)",
      "\(page)?invite=\(token)&invite=x",
      "\(page)?invited=",
      "\(page)?invited=0",
      "\(page)?invited=true",
      "\(page)?invited=1&invited=1",
      "\(page)/x?invite=\(token)",
      "\(page)x?invited=1",
      "https://asset.shao.one/settings%2Fledgers?invited=1",
      "\(page)?invited=1&a=%FF",
      "https://asset.shao.one/settings/account?invited=1",
      "https://asset.shao.one/transaction/new?amount=1",
      "https://transaction/new?amount=1",
      "https://ledger/invite?token=\(token)",
      "https://ledger/invites",
      "intent://asset.shao.one/settings/ledgers?invite=\(token)"
    ] {
      XCTAssertNil(DeepLinkQueue.accepted(URL(string: link)!), link)
    }
  }

  // MARK: - 依 host 分取

  func test依Host過濾只取回對應類別的連結() {
    queue.record("assetpilot://google-callback?code=abc", hasListener: false)
    queue.record("assetpilot://transaction/new?amount=50", hasListener: false)
    queue.record("assetpilot://auth-ticket?code=xyz", hasListener: false)

    // 記帳入口只取 transaction／ledger，不會把登入回呼一起取走。
    XCTAssertEqual(
      queue.takePending(hosts: ["transaction", "ledger"]),
      "assetpilot://transaction/new?amount=50"
    )
    // 登入流程各自取自己的那一種回呼。
    XCTAssertEqual(
      queue.takePending(hosts: ["google-callback"]),
      "assetpilot://google-callback?code=abc"
    )
    XCTAssertEqual(
      queue.takePending(hosts: ["auth-ticket"]),
      "assetpilot://auth-ticket?code=xyz"
    )
    XCTAssertTrue(queue.pending.isEmpty)
  }

  func test過濾條件不符時不取走任何連結() {
    queue.record("assetpilot://google-callback?code=abc", hasListener: false)

    // 記帳入口不該取走登入回呼，連結必須留在佇列裡等登入流程來取。
    XCTAssertNil(queue.takePending(hosts: ["transaction", "ledger"]))
    XCTAssertEqual(queue.pending.count, 1)
  }

  func testHistory不受取回影響() {
    // latest() 是「讀取」而非「取走」：OAuth 流程需要在開啟瀏覽器前後
    // 各比對一次，才能分辨本次新產生的回呼與上次殘留的舊回呼。
    queue.record("assetpilot://google-callback?code=first", hasListener: false)
    _ = queue.takePending(hosts: ["google-callback"])

    XCTAssertEqual(
      queue.latest(hosts: ["google-callback"]),
      "assetpilot://google-callback?code=first"
    )
  }

  func testHistory依Host取最近一筆相符的連結() {
    queue.record("assetpilot://google-callback?code=first", hasListener: false)
    queue.record("assetpilot://auth-ticket?code=second", hasListener: false)
    queue.record("assetpilot://google-callback?code=third", hasListener: false)

    XCTAssertEqual(
      queue.latest(hosts: ["google-callback"]),
      "assetpilot://google-callback?code=third"
    )
    XCTAssertEqual(
      queue.latest(hosts: ["auth-ticket"]),
      "assetpilot://auth-ticket?code=second"
    )
  }

  // MARK: - 補送與歷史上限

  func test訂閱時補送所有待處理連結() {
    // Dart 端訂閱事件通道的那一刻，原生層要把冷啟動期間收到的連結補送出去，
    // 否則冷啟動喚醒 App 的那一筆連結會遺失。
    queue.record("assetpilot://transaction/new?amount=1", hasListener: false)
    queue.record("assetpilot://transaction/new?amount=2", hasListener: false)

    let drained = queue.drainPending()

    XCTAssertEqual(drained.count, 2)
    XCTAssertEqual(drained.first, "assetpilot://transaction/new?amount=1")
    XCTAssertTrue(queue.pending.isEmpty)
  }

  func test補送後佇列清空不會重複補送() {
    queue.record("assetpilot://transaction/new?amount=1", hasListener: false)

    XCTAssertEqual(queue.drainPending().count, 1)
    XCTAssertTrue(queue.drainPending().isEmpty)
  }

  func test歷史記錄不超過上限() {
    queue.historyLimit = 3
    for index in 0..<5 {
      queue.record("assetpilot://transaction/new?amount=\(index)", hasListener: true)
    }

    XCTAssertEqual(queue.recent.count, 3)
    // 保留的是「最近」的三筆。
    XCTAssertEqual(
      queue.latest(hosts: nil),
      "assetpilot://transaction/new?amount=4"
    )
  }

  // MARK: - host 解析

  func test解析連結的Host() {
    XCTAssertEqual(
      DeepLinkQueue.host(of: "assetpilot://transaction/new"),
      "transaction"
    )
    XCTAssertEqual(
      DeepLinkQueue.host(of: "assetpilot://google-callback?code=abc"),
      "google-callback"
    )
    XCTAssertEqual(DeepLinkQueue.host(of: "not a url"), "")
  }
}
