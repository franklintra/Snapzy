//
//  QuickAccessCardPlacementTests.swift
//  SnapzyTests
//
//  The Quick Access card sits where CleanShot X puts it: 40 pt from the side of
//  the screen and 21 pt from the top or bottom of the visible frame.
//

import CoreGraphics
import XCTest
@testable import Snapzy

final class QuickAccessCardPlacementTests: XCTestCase {
  private let visible = CGRect(x: 0, y: 79, width: 1728, height: 1005)
  private let panelSize = CGSize(
    width: QuickAccessLayout.cardWidth + QuickAccessLayout.containerPadding * 2,
    height: QuickAccessLayout.cardHeight + QuickAccessLayout.containerVerticalPadding
  )

  /// The single card's frame inside a panel placed at `origin`.
  private func cardFrame(panelOrigin origin: CGPoint) -> CGRect {
    CGRect(
      x: origin.x + QuickAccessLayout.containerPadding,
      y: origin.y + QuickAccessLayout.containerBottomPadding,
      width: QuickAccessLayout.cardWidth,
      height: QuickAccessLayout.cardHeight
    )
  }

  func testBottomLeftCardMatchesCleanShotMargins() {
    let card = cardFrame(panelOrigin: QuickAccessPosition.bottomLeft.panelOrigin(for: panelSize, in: visible))
    XCTAssertEqual(card.minX, visible.minX + 40)
    XCTAssertEqual(card.minY, visible.minY + 21)
  }

  func testRightAndTopCornersMirrorTheMargins() {
    let bottomRight = cardFrame(panelOrigin: QuickAccessPosition.bottomRight.panelOrigin(for: panelSize, in: visible))
    XCTAssertEqual(bottomRight.maxX, visible.maxX - 40)
    XCTAssertEqual(bottomRight.minY, visible.minY + 21)

    let topLeft = cardFrame(panelOrigin: QuickAccessPosition.topLeft.panelOrigin(for: panelSize, in: visible))
    XCTAssertEqual(topLeft.minX, visible.minX + 40)
    XCTAssertEqual(topLeft.maxY, visible.maxY - 21)
  }

  func testCardIsCleanShotSize() {
    XCTAssertEqual(QuickAccessLayout.cardWidth, 168)
    XCTAssertEqual(QuickAccessLayout.cardHeight, 120)
    XCTAssertEqual(QuickAccessLayout.cardSpacing, 10)
  }
}
