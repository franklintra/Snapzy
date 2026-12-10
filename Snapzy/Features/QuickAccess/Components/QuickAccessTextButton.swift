//
//  QuickAccessTextButton.swift
//  Snapzy
//
//  Text-based action button for quick access screenshot cards
//

import SwiftUI

/// Text-based action button with hover effect for card overlays
struct QuickAccessTextButton: View {
  let label: String
  let action: () -> Void

  @Environment(\.isEnabled) private var isEnabled
  @State private var isHovering = false

  var body: some View {
    Button(action: action) {
      // Fork: CleanShot X's pill, 29 pt tall, light grey with dark 13 pt text; "Copy" comes
      // out 54 pt wide and "Save" 52 pt, as in CleanShot.
      Text(label)
        .font(.system(size: 13, weight: .medium))
        .foregroundColor(.black.opacity(isEnabled ? 0.88 : 0.45))
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, 11)
        .frame(height: QuickAccessLayout.centerButtonHeight)
        .background(Capsule(style: .continuous).fill(buttonBackgroundColor))
        .contentShape(Capsule())
    }
    .buttonStyle(QuickAccessPressStyle())
    .onHover { hovering in
      guard isEnabled else {
        isHovering = false
        return
      }
      withAnimation(.easeInOut(duration: 0.15)) {
        isHovering = hovering
      }
    }
  }

  private var buttonBackgroundColor: Color {
    guard isEnabled else {
      return Color(white: 0.835).opacity(0.6)
    }
    return isHovering ? Color(white: 0.93) : Color(white: 0.835)
  }
}

/// Fork: pressed CleanShot buttons darken a little.
struct QuickAccessPressStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .brightness(configuration.isPressed ? -0.12 : 0)
  }
}
