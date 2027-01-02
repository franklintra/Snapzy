//
//  SystemSoundPlayerTests.swift
//  SnapzyTests
//
//  Sounds start off the main thread, and fall back to a named system sound.
//

import Foundation
@testable import Snapzy
import XCTest

@MainActor
final class SystemSoundPlayerTests: XCTestCase {
  /// Collects the sounds a player starts, from its own queue.
  private nonisolated final class StartLog: @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [(url: URL, onMain: Bool)] = []

    func add(_ url: URL) {
      lock.lock()
      entries.append((url, Thread.isMainThread))
      lock.unlock()
    }

    var all: [(url: URL, onMain: Bool)] {
      lock.lock()
      defer { lock.unlock() }
      return entries
    }
  }

  func testCaptureSound_returnsBeforeTheSoundStarts() {
    let release = DispatchSemaphore(value: 0)
    let started = expectation(description: "sound started")
    let log = StartLog()
    let player = SystemSoundPlayer { url in
      // A slow CoreAudio start: with playback on the caller's thread this would time out.
      _ = release.wait(timeout: .now() + 5)
      log.add(url)
      started.fulfill()
      return true
    }

    player.playScreenshotCapture(fallbackName: "Glass")
    XCTAssertTrue(log.all.isEmpty, "The caller must not wait for the sound")

    release.signal()
    wait(for: [started], timeout: 5)
    XCTAssertEqual(log.all.map(\.onMain), [false])
  }

  func testCaptureSound_fallsBackToNamedSoundWhenItCannotStart() throws {
    let glass = try XCTUnwrap(SystemSoundPlayer.soundURL(named: "Glass"))
    let started = expectation(description: "fallback started")
    let log = StartLog()
    let player = SystemSoundPlayer { url in
      log.add(url)
      guard url == glass else { return false }
      started.fulfill()
      return true
    }

    player.playScreenshotCapture(fallbackName: "Glass")

    wait(for: [started], timeout: 5)
    XCTAssertEqual(log.all.last?.url, glass)
  }

  func testSoundURL_prefersTheFirstDirectory() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let user = root.appendingPathComponent("user")
    let system = root.appendingPathComponent("system")
    defer { try? FileManager.default.removeItem(at: root) }
    for directory in [user, system] {
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }
    try Data().write(to: system.appendingPathComponent("Pop.aiff"))

    XCTAssertEqual(
      SystemSoundPlayer.soundURL(named: "Pop", in: [user, system]),
      system.appendingPathComponent("Pop.aiff")
    )

    try Data().write(to: user.appendingPathComponent("Pop.wav"))
    XCTAssertEqual(
      SystemSoundPlayer.soundURL(named: "Pop", in: [user, system]),
      user.appendingPathComponent("Pop.wav")
    )
    XCTAssertNil(SystemSoundPlayer.soundURL(named: "Missing", in: [user, system]))
  }
}
