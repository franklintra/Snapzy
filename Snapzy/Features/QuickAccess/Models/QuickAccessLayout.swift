//
//  QuickAccessLayout.swift
//  Snapzy
//
//  Centralized layout constants for QuickAccess panel
//

import Foundation

/// Centralized layout constants for QuickAccess panel
/// Single source of truth for dimensions used by Manager and StackView
enum QuickAccessLayout {
  /// Base width of panel content area (matches card container width).
  /// Fork: CleanShot X's card is 168 x 120 pt at the default overlay size.
  static let cardWidth: CGFloat = 168

  /// Base height of each card slot in the panel
  static let cardHeight: CGFloat = 120

  /// Scaled card width based on user overlay scale setting
  static func scaledCardWidth(_ scale: CGFloat) -> CGFloat { cardWidth * scale }

  /// Scaled card height based on user overlay scale setting
  static func scaledCardHeight(_ scale: CGFloat) -> CGFloat { cardHeight * scale }

  /// Vertical spacing between cards. Fork: CleanShot X leaves 10 pt between cards.
  static let cardSpacing: CGFloat = 10

  /// Fork: CleanShot X's card corner (continuous), measured on its 168 x 120 card.
  static let cardCornerRadius: CGFloat = 15

  // MARK: - Hover (CleanShot X Quick Access Overlay)

  /// Blur of the thumbnail under the hover controls, in points at scale 1.
  static let hoverBlurRadius: CGFloat = 10
  /// Black dim over the blurred thumbnail.
  static let hoverDimOpacity: Double = 0.6
  /// Corner buttons: 22 pt circles, 5 pt from the card edges.
  static let cornerButtonSize: CGFloat = 22
  static let cornerButtonInset: CGFloat = 5
  /// Centre buttons: 29 pt tall pills, 8 pt apart.
  static let centerButtonHeight: CGFloat = 29
  static let centerButtonSpacing: CGFloat = 8
  /// Drag-out image width as a share of the card width.
  static let dragImageWidthRatio: CGFloat = 0.76

  /// Padding beside and above the card stack, room for the card's shadows.
  static let containerPadding: CGFloat = 40
  /// Padding below the stack. Fork: CleanShot X's shadow falls about 56 pt below
  /// the card.
  static let containerBottomPadding: CGFloat = 64
  static var containerVerticalPadding: CGFloat { containerPadding + containerBottomPadding }

  /// Fork: where CleanShot X puts the card: 40 pt from the side of the screen and
  /// 21 pt from the top or bottom of the visible frame (above the Dock).
  static let cardScreenMarginX: CGFloat = 40
  static let cardScreenMarginY: CGFloat = 21

  /// The panel's offset from the visible frame, so the card lands on those margins.
  /// Negative vertically: the transparent shadow room may overlap the Dock.
  static let panelScreenInsetX: CGFloat = cardScreenMarginX - containerPadding
  static let panelScreenInsetBottom: CGFloat = cardScreenMarginY - containerBottomPadding
  static let panelScreenInsetTop: CGFloat = cardScreenMarginY - containerPadding

  /// Fork: CleanShot X slides each new card in from 24 pt toward the screen edge
  /// while it fades in, with a small overshoot.
  static let entranceOffset: CGFloat = 24
}
