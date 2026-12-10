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

  /// Vertical spacing between cards
  static let cardSpacing: CGFloat = 8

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
