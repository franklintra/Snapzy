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
      // Fork: CleanShot X style, a light rounded button with dark text and a fixed width.
      Text(label)
        .font(.system(size: 13, weight: .medium))
        .foregroundColor(.black.opacity(isEnabled ? 0.85 : 0.45))
        .lineLimit(1)
        .frame(minWidth: 64)
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(
          RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(buttonBackgroundColor)
            .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
        )
    }
    .buttonStyle(.plain)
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
      return Color.white.opacity(0.6)
    }
    return isHovering ? Color.white : Color.white.opacity(0.9)
  }
}
