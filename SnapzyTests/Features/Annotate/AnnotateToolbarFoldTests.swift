//
//  AnnotateToolbarFoldTests.swift
//  SnapzyTests
//
//  The top bar folds its least important tools first, so Pixelate stays visible down to the
//  editor's minimum width.
//

import XCTest
@testable import Snapzy

@MainActor
final class AnnotateToolbarFoldTests: XCTestCase {
  private let items = AnnotateToolbarCollapsibleItem.standardItems

  func testEverythingFitsShowsCleanShotsElevenTools() {
    let visible = AnnotateToolbarCollapseLayout.visibleItems(items, count: 11)
    XCTAssertEqual(visible, AnnotationToolType.drawableTools.prefix(11).map(AnnotateToolbarCollapsibleItem.tool))
  }

  func testPixelateIsTheLastToolToFold() {
    for count in 1...11 {
      let visible = AnnotateToolbarCollapseLayout.visibleItems(items, count: count)
      XCTAssertEqual(visible.count, count)
      XCTAssertTrue(visible.contains(.tool(.blur)), "Pixelate folded at \(count) slots")
    }
  }

  func testLeastImportantToolsFoldFirstAndBarOrderStays() {
    let visible = AnnotateToolbarCollapseLayout.visibleItems(items, count: 8)
    XCTAssertFalse(visible.contains(.tool(.spotlight)))
    XCTAssertFalse(visible.contains(.tool(.counter)))
    XCTAssertFalse(visible.contains(.tool(.pencil)))
    XCTAssertEqual(
      visible,
      [.rectangle, .filledRectangle, .oval, .line, .arrow, .text, .blur, .highlighter].map(AnnotateToolbarCollapsibleItem.tool)
    )
  }

  func testCutOutAlwaysLivesInMore() {
    let visible = AnnotateToolbarCollapseLayout.visibleItems(items, count: 11)
    XCTAssertFalse(visible.contains(.cutOut))
    XCTAssertTrue(items.contains(.cutOut))
  }
}
