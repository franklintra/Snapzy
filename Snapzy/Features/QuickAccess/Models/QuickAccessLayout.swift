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

  /// Padding around the card stack, room for the card shadow (radius 12 + y-offset 6).
  /// With the panel's 16 pt screen margin the card sits 40 pt from the screen edge,
  /// where CleanShot X puts it.
  static let containerPadding: CGFloat = 24

  // MARK: - Depth Stacking (CleanShot X style)

  /// Scale reduction per card in stack (each card 5% smaller than previous)
  static let depthScaleStep: CGFloat = 0.05

  /// Vertical offset per card in stack (cards stack upward)
  static let depthOffsetStep: CGFloat = -8

  /// Parallax push distance when hovering a card
  static let depthParallaxPush: CGFloat = 4

  /// Opacity of the oldest (bottom) card in stack
  static let maxDepthOpacity: CGFloat = 0.7

  /// Scale increase when card is hovered
  static let hoverScaleBoost: CGFloat = 1.02
}
