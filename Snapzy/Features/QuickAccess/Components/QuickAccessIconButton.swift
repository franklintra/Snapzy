//
//  QuickAccessIconButton.swift
//  Snapzy
//
//  Reusable icon button with hover effect and cursor state for quick access cards
//

import AppKit
import SwiftUI

/// Icon button with hover effect and pointer cursor for card action buttons
struct QuickAccessIconButton: View {
  let icon: String
  let action: () -> Void
  var helpText: String? = nil

  @Environment(\.isEnabled) private var isEnabled
  @State private var isHovering = false
  @State private var isPressed = false

  var body: some View {
    Button(action: {
      guard isEnabled else { return }
      // Immediate visual feedback before action
      withAnimation(.easeOut(duration: 0.05)) {
        isPressed = true
      }
      // Execute action immediately
      action()
      // Reset press state
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
        isPressed = false
      }
    }) {
      // Fork: CleanShot X's corner button, a flat 22 pt light grey circle with a small
      // black glyph.
      Image(systemName: icon)
        .font(.system(size: glyphSize, weight: .bold))
        .foregroundColor(.black.opacity(isEnabled ? 0.9 : 0.4))
        .frame(width: QuickAccessLayout.cornerButtonSize, height: QuickAccessLayout.cornerButtonSize)
        .background(Circle().fill(buttonBackgroundColor))
        .contentShape(Circle())
    }
    .buttonStyle(.plain)
    .onHover { hovering in
      guard isEnabled else {
        isHovering = false
        NSCursor.arrow.set()
        return
      }
      withAnimation(.easeInOut(duration: 0.1)) {
        isHovering = hovering
      }
      if hovering {
        NSCursor.pointingHand.set()
      } else {
        NSCursor.arrow.set()
      }
    }
    .if(helpText != nil) { view in
      view.help(helpText!)
    }
  }

  /// CleanShot X's glyphs: the close cross is 8 pt and the cloud about 12 x 8 pt.
  private var glyphSize: CGFloat {
    if icon == "xmark" { return 8 }
    if icon.hasPrefix("icloud") { return 9 }
    return 10
  }

  private var buttonBackgroundColor: Color {
    if !isEnabled {
      return Color(white: 0.835).opacity(0.55)
    } else if isPressed {
      return Color(white: 0.72)
    } else if isHovering {
      return Color(white: 0.93)
    } else {
      return Color(white: 0.835)
    }
  }
}
