import UniformTypeIdentifiers
import XCTest

@testable import Runner

/// 挑檔案時可以選哪些種類，以及把系統複製好的檔案搬進指定的位置。
class FileExchangeChannelTests: XCTestCase {

  func test認得的副檔名只列出那些種類() {
    XCTAssertEqual(FileExchangeChannel.types(for: ["csv", "zip"]), [.commaSeparatedText, .zip])
  }

  func test有不認得的副檔名時全部都能選() {
    XCTAssertEqual(FileExchangeChannel.types(for: ["apb-assetpilot-test", "csv"]), [.data])
    XCTAssertEqual(FileExchangeChannel.types(for: []), [.data])
  }

  func test搬移會蓋掉原本的檔案() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let from = folder.appendingPathComponent("a.csv")
    let to = folder.appendingPathComponent("picked")
    try Data("新的".utf8).write(to: from)
    try Data("舊的".utf8).write(to: to)
    try FileExchangeChannel.move(from, to: to)
    XCTAssertEqual(try Data(contentsOf: to), Data("新的".utf8))
    XCTAssertFalse(FileManager.default.fileExists(atPath: from.path))
  }
}
