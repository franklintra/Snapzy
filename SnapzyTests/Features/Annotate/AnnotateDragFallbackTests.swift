//
//  AnnotateDragFallbackTests.swift
//  SnapzyTests
//
//  The file staged for Drag to App is prepared in the background after an edit.
//

import AppKit
import SwiftUI
import XCTest
@testable import Snapzy

@MainActor
final class AnnotateDragFallbackTests: XCTestCase {
  // See AnnotateRenderSnapshotTests: deinitializing the state can crash the test host.
  private static var retainedStates: [AnnotateState] = []

  func testFallbackBecomesReadyAfterEditsPause() async throws {
    let state = AnnotateState()
    Self.retainedStates.append(state)
    let cgImage = try XCTUnwrap(TestImageFactory.solidColor(width: 120, height: 80))
    state.loadImage(NSImage(cgImage: cgImage, size: NSSize(width: 120, height: 80)))

    let view = DragHandleNSView(state: state)
    for offset in 0 ..< 3 {
      state.annotations.append(
        AnnotationItem(
          type: .rectangle,
          bounds: CGRect(x: 10 + offset, y: 10, width: 40, height: 30),
          properties: AnnotationProperties(strokeColor: .red, strokeWidth: 3)
        )
      )
      view.updateState(state)
      XCTAssertEqual(state.dragToAppPreparationState, .preparing)
    }

    let deadline = Date().addingTimeInterval(10)
    while state.dragToAppPreparationState != .ready, Date() < deadline {
      try await Task.sleep(nanoseconds: 20_000_000)
    }
    XCTAssertEqual(state.dragToAppPreparationState, .ready)
    withExtendedLifetime(view) {}
  }
}
