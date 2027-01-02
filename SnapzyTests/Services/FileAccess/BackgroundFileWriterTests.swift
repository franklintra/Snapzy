//
//  BackgroundFileWriterTests.swift
//  SnapzyTests
//
//  The file must hold the edited pixels before anything in the app can use it.
//

import AppKit
import XCTest
@testable import Snapzy

@MainActor
final class BackgroundFileWriterTests: XCTestCase {
  private var directory: URL!

  override func setUp() async throws {
    try await super.setUp()
    directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("SnapzyTests_BackgroundFileWriter_\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  }

  override func tearDown() async throws {
    try? FileManager.default.removeItem(at: directory)
    try await super.tearDown()
  }

  private nonisolated static func slowWrite(_ text: String, to url: URL) -> Bool {
    Thread.sleep(forTimeInterval: 0.05)
    return (try? Data(text.utf8).write(to: url, options: .atomic)) != nil
  }

  func testWaitBlocksUntilTheFileIsWritten() throws {
    let writer = BackgroundFileWriter()
    let url = directory.appendingPathComponent("capture.png")
    writer.enqueue(write: { Self.slowWrite("edited", to: url) }, completion: { _ in })

    writer.waitForPendingWrites()

    XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "edited")
  }

  func testLastSaveWins() throws {
    let writer = BackgroundFileWriter()
    let url = directory.appendingPathComponent("capture.png")
    writer.enqueue(write: { Self.slowWrite("first", to: url) }, completion: { _ in })
    writer.enqueue(write: { (try? Data("second".utf8).write(to: url)) != nil }, completion: { _ in })

    writer.waitForPendingWrites()

    XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "second")
  }

  func testCompletionsRunOnceInOrderAndReportFailure() async throws {
    let writer = BackgroundFileWriter()
    var results: [String] = []
    let lastCompletion = expectation(description: "last completion")
    writer.enqueue(write: { true }, completion: { results.append("first \($0)") })
    writer.enqueue(write: { false }, completion: { results.append("second \($0)") })

    writer.finishPendingWrites()
    XCTAssertEqual(results, ["first true", "second false"])

    writer.enqueue(write: { true }, completion: { _ in
      results.append("third")
      lastCompletion.fulfill()
    })
    await fulfillment(of: [lastCompletion], timeout: 2)
    XCTAssertEqual(results, ["first true", "second false", "third"])
  }

  func testScopedAccessWaitsForThePendingWrite() throws {
    let url = directory.appendingPathComponent("capture.png")
    BackgroundFileWriter.shared.enqueue(write: { Self.slowWrite("redacted", to: url) }, completion: { _ in })

    let access = SandboxFileAccessManager.shared.beginAccessingURL(url)
    defer { access.stop() }

    XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "redacted")
  }

  func testEncodeAndWriteMatchesTheMainThreadEncoding() throws {
    let cgImage = try XCTUnwrap(TestImageFactory.solidColor(width: 60, height: 40))
    let image = NSImage(cgImage: cgImage, size: NSSize(width: 30, height: 20))
    let url = directory.appendingPathComponent("capture.png")

    XCTAssertTrue(AnnotateExporter.encodeAndWrite(image, to: url))

    XCTAssertEqual(try Data(contentsOf: url), AnnotateExporter.imageData(from: image, for: "png"))
  }
}
