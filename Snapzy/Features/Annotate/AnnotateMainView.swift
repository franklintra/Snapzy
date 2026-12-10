//
//  AnnotateMainView.swift
//  Snapzy
//
//  Main container view for annotation window
//

import SwiftUI

/// Main container for annotation window layout
struct AnnotateMainView: View {
  @StateObject var state: AnnotateState
  let eventRouter: AnnotateWindowEventRouter
  @ObservedObject private var themeManager = ThemeManager.shared

  var body: some View {
    VStack(spacing: 0) {
      // Hide toolbar in preview mode
      if state.editorMode != .preview {
        // Fork: CleanShot X's bars are a light grey band with white controls on it.
        AnnotateToolbarView(state: state)
          .padding(.top, 0) // Add top padding for traffic lights
          .background(AnnotateChrome.barBackground)

        // Fork: no second row. The style lives in the top bar's colour and stroke pills,
        // as in CleanShot X.
        Divider()
          .background(Color(nsColor: .separatorColor))
      }

      HStack(spacing: 0) {
        AnnotateCanvasView(state: state, eventRouter: eventRouter)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .contentShape(Rectangle()) // Constrain hit-test area to frame bounds
          .clipped() // Prevent canvas content from overlapping toolbar/bottombar

        // Fork: the background panel sits on the right, as in CleanShot X.
        if state.showSidebar && state.editorMode != .preview {
          Divider()
            .background(Color.white.opacity(0.1))

          AnnotateSidebarView(state: state)
            .equatable()
            .frame(width: 240)
            .transition(.move(edge: .trailing))
        }
      }

      Divider()
        .background(Color(nsColor: .separatorColor))

      AnnotateBottomBarView(state: state, eventRouter: eventRouter)
        .background(AnnotateChrome.barBackground)
    }
    .preferredColorScheme(themeManager.systemAppearance)
    .ignoresSafeArea(.all, edges: .top) // Extend background behind title bar
    .animation(.easeInOut(duration: 0.14), value: state.showsQuickPropertiesBar)
    .modifier(AnnotateAppleTranslationHost(state: state))
  }
}

/// Fork: CleanShot X's editor bars are a light grey band (white controls sit on it).
enum AnnotateChrome {
  static let barBackground = Color(nsColor: NSColor(name: nil) { appearance in
    appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      ? NSColor(white: 0.17, alpha: 1)
      : NSColor(white: 0.95, alpha: 1)
  })
}
