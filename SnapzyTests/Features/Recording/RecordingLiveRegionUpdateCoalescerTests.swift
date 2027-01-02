//
//  RecordingLiveRegionUpdateCoalescerTests.swift
//  SnapzyTests
//
//  Issue #900: live drags must apply at most once per display frame without losing the
//  gesture's final rect.
//

import AppKit
import XCTest
@testable import Snapzy

@MainActor
final class RecordingLiveRegionUpdateCoalescerTests: XCTestCase {
  private let start = CGRect(x: 200, y: 200, width: 735, height: 420)

  func testCoalescerAppliesFirstRectAtOnceAndFlushesTheNewest() throws {
    guard #available(macOS 14.0, *) else { throw XCTSkip("display-link path needs macOS 14") }
    var applied: [CGRect] = []
    let coalescer = RecordingLiveRegionUpdateCoalescer { applied.append($0) }
    defer { coalescer.invalidate() }
    let view = NSView(frame: CGRect(x: 0, y: 0, width: 10, height: 10))

    let a = start
    let b = start.offsetBy(dx: 5, dy: 0)
    let c = start.offsetBy(dx: 10, dy: 0)
    coalescer.submit(a, from: view)
    XCTAssertEqual(applied, [a], "first update of a frame applies with no added latency")

    coalescer.submit(b, from: view)
    coalescer.submit(c, from: view)
    XCTAssertEqual(applied, [a], "later updates in the same frame wait for the next tick")

    coalescer.flush()
    XCTAssertEqual(applied, [a, c], "gesture end lands only the newest rect")

    coalescer.flush()
    XCTAssertEqual(applied, [a, c], "nothing pending after a flush")
  }

  func testCoalescerDiscardDropsPendingRect() throws {
    guard #available(macOS 14.0, *) else { throw XCTSkip("display-link path needs macOS 14") }
    var applied: [CGRect] = []
    let coalescer = RecordingLiveRegionUpdateCoalescer { applied.append($0) }
    defer { coalescer.invalidate() }
    let view = NSView(frame: CGRect(x: 0, y: 0, width: 10, height: 10))

    coalescer.submit(start, from: view)
    coalescer.submit(start.offsetBy(dx: 1, dy: 0), from: view)
    coalescer.discardPending()
    coalescer.flush()

    XCTAssertEqual(applied, [start])
  }

  func testCoalescerWithoutDisplayLinkThrottlesTo60HzAndKeepsTheNewest() {
    var applied: [CGRect] = []
    let coalescer = RecordingLiveRegionUpdateCoalescer { applied.append($0) }
    defer { coalescer.invalidate() }
    let last = start.offsetBy(dx: 3, dy: 0)

    coalescer.submit(start, from: nil)
    XCTAssertEqual(applied, [start], "first update applies with no added latency")

    coalescer.submit(start.offsetBy(dx: 1, dy: 0), from: nil)
    coalescer.submit(last, from: nil)
    XCTAssertEqual(applied, [start], "updates inside the 60 Hz window wait")

    let drained = expectation(description: "throttle window elapsed")
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { drained.fulfill() }
    wait(for: [drained], timeout: 1)
    XCTAssertEqual(applied, [start, last], "the window ends with the newest rect")
  }
}
