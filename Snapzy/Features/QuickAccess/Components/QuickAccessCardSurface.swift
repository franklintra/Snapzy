//
//  QuickAccessCardSurface.swift
//  Snapzy
//
//  The Quick Access card's chrome: rounded clip, backdrop, GPU-cached shadow
//  and hairline stroke. Shared by the stack card and its edge peek (#591) so
//  a collapsed card looks exactly like the card it came from.
//

import AppKit
import SwiftUI

struct QuickAccessCardSurface: ViewModifier {
  var cornerRadius: CGFloat = QuickAccessLayout.cardCornerRadius

  func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

    content
      .clipShape(shape)
      .contentShape(shape)
      // Fork: CleanShot X shows a checkerboard behind transparent captures.
      .background(QuickAccessCheckerboard().clipShape(shape))
      // GPU-cached drop shadow (furthest back). Replaces per-frame SwiftUI `.shadow()`
      // blur that lagged when many stacked cards recomposited during capture-area mode.
      .background(QuickAccessCardShadowView(cornerRadius: cornerRadius))
      // Fork: CleanShot X's 1 pt edge, measured as light grey (187) at 50 % over
      // the image.
      .overlay(shape.strokeBorder(Color(white: 0.733).opacity(0.5), lineWidth: 1))
  }
}

extension View {
  func quickAccessCardSurface(cornerRadius: CGFloat = QuickAccessLayout.cardCornerRadius) -> some View {
    modifier(QuickAccessCardSurface(cornerRadius: cornerRadius))
  }
}

/// Card thumbnail fill, identical crop to the stack card.
struct QuickAccessCardThumbnail: View {
  let image: NSImage
  let size: CGSize

  var body: some View {
    // Clipped scaled-to-fill images can still expose their hidden area to hit
    // testing, so the thumbnail stays decorative and the card owns interaction.
    Image(nsImage: image)
      .resizable()
      .aspectRatio(contentMode: .fill)
      .frame(width: size.width, height: size.height)
      .clipped()
      .contentShape(Rectangle())
      .allowsHitTesting(false)
  }
}

/// The 10 pt checkerboard CleanShot X draws behind a card's image, light or dark
/// with the system appearance.
struct QuickAccessCheckerboard: View {
  @Environment(\.colorScheme) private var colorScheme
  var squareSize: CGFloat = 10

  var body: some View {
    let isDark = colorScheme == .dark
    let base = isDark ? Color(white: 0.25) : Color.white
    let square = isDark ? Color(white: 0.357) : Color(white: 0.886)
    Canvas { context, size in
      context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(base))
      let columns = Int((size.width / squareSize).rounded(.up))
      let rows = Int((size.height / squareSize).rounded(.up))
      var squares = Path()
      for row in 0..<rows {
        for column in 0..<columns where (row + column) % 2 == 0 {
          squares.addRect(CGRect(
            x: CGFloat(column) * squareSize,
            y: CGFloat(row) * squareSize,
            width: squareSize,
            height: squareSize
          ))
        }
      }
      context.fill(squares, with: .color(square))
    }
    .allowsHitTesting(false)
  }
}
