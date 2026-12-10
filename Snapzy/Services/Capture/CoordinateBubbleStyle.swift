//
//  CoordinateBubbleStyle.swift
//  Snapzy
//
//  Shared visual style for the small coordinate "bubble" tooltips shown during area
//  selection — used by both `AreaSelectionOverlayView` (plain area screenshot) and
//  `InlineAreaMagnifierHostView` (screenshot-and-annotate's coordinate bubble). Kept in one
//  place so the two entry points can't drift out of sync with each other. Matches Snapzy's
//  existing, near-native presentation (transparent background, dark text, a hairline white
//  shadow for legibility) per maintainer feedback on #466 to stay close to the built-in macOS
//  screenshot tool's look, rather than the solid dark pill this used to be.
//

import AppKit

// Fork: CleanShot X shows the size as one line of white text on a dark pill.
enum CoordinateBubbleStyle {
  static let font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
  static let textColor = NSColor.white
  static let backgroundColor = NSColor.black.withAlphaComponent(0.72)
  static let cornerRadius: CGFloat = 5
  static let horizontalInset: CGFloat = 6
  static let verticalInset: CGFloat = 3
  static let shadowColor = NSColor.black
  static let shadowOffset = CGSize.zero
  static let shadowRadius: CGFloat = 0
  static let shadowOpacity: Float = 0
}
