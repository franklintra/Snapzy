//
//  ScrollingCaptureHUDWindow.swift
//  Snapzy
//
//  Floating control HUD for scrolling capture sessions.
//

import AppKit
import Combine
import SwiftUI

final class ScrollingCaptureHUDWindow: NSPanel {
  /// Explicit nonisolated deinit avoids back-deployed main-actor executor abort on macOS 13–15 (#668).
  nonisolated deinit {}

  private var anchorRect: CGRect
  private weak var model: ScrollingCaptureSessionModel?
  private var layoutObservation: AnyCancellable?
  private var lastMeasuredPhase: ScrollingCapturePhase?
  private var cachedSize: CGSize = .zero
  private lazy var layoutCoalescer = ScrollingCaptureDisplayUpdateCoalescer { [weak self] in
    self?.refreshContentSize()
  }

  init(
    anchorRect: CGRect,
    model: ScrollingCaptureSessionModel,
    onStart: @escaping () -> Void,
    onDone: @escaping () -> Void,
    onCancel: @escaping () -> Void,
    onToggleAutoScroll: @escaping () -> Void
  ) {
    self.anchorRect = anchorRect
    self.model = model

    super.init(
      contentRect: .zero,
      styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered,
      defer: false
    )

    isFloatingPanel = true
    level = .popUpMenu
    isOpaque = false
    backgroundColor = .clear
    CaptureChromeWindowRegistry.configure(self, role: .captureOverlay)
    hasShadow = true
    hidesOnDeactivate = false
    isReleasedWhenClosed = false
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
    appearance = ThemeManager.shared.nsAppearance
    contentView = NSHostingView(rootView: ScrollingCaptureHUDView(
      model: model,
      onStart: onStart,
      onDone: onDone,
      onCancel: onCancel,
      onToggleAutoScroll: onToggleAutoScroll
    ))

    // Fork: only these three change the HUD layout (buttons, tips card, Auto Scroll label), so
    // the many other model updates of a running capture never measure or move the window.
    layoutObservation = Publishers.CombineLatest3(
      model.$phase.map { $0 == .ready },
      model.$showsTips,
      model.$isAutoScrolling
    )
      .removeDuplicates { $0 == $1 }
      .dropFirst()
      .sink { [weak self] _ in
        DispatchQueue.main.async {
          // After close(), a late update would start a display link that nothing stops.
          guard let self, self.layoutObservation != nil else { return }
          self.lastMeasuredPhase = nil
          self.layoutCoalescer.schedule(from: self.contentView)
        }
      }

    refreshContentSize()
  }

  override func orderOut(_ sender: Any?) {
    layoutCoalescer.invalidate()
    super.orderOut(sender)
  }

  override func close() {
    layoutCoalescer.invalidate()
    layoutObservation?.cancel()
    layoutObservation = nil
    super.close()
    // Panels that were on screen have been seen to outlive `close()`. Drop the content so the
    // model and its preview images go regardless; deferred because the HUD closes from its own button.
    DispatchQueue.main.async { self.contentView = nil }
  }

  func updateAnchorRect(_ rect: CGRect) {
    guard anchorRect != rect else { return }
    anchorRect = rect
    layoutCoalescer.schedule(from: contentView)
  }

  func refreshContentSize() {
    guard let contentView else { return }

    let currentPhase = model?.phase
    let size: CGSize
    if lastMeasuredPhase == currentPhase, cachedSize.width > 0, cachedSize.height > 0 {
      size = cachedSize
    } else {
      let interval = ScrollingCaptureSignpost.begin(
        "Layout HUD",
        session: model?.sessionID ?? 0,
        revision: model?.previewRevision ?? model?.acceptedFrameCount ?? 0
      )
      defer { ScrollingCaptureSignpost.end(interval) }
      contentView.layoutSubtreeIfNeeded()
      size = Self.resolvedContentSize(for: contentView.fittingSize)
      cachedSize = size
      lastMeasuredPhase = currentPhase
    }

    let targetFrame = resolvedFrame(near: anchorRect, size: size)
    guard frame != targetFrame else { return }
    setFrame(targetFrame, display: false)
  }

  nonisolated static func resolvedContentSize(for fittingSize: CGSize) -> CGSize {
    CGSize(
      width: max(180, fittingSize.width.rounded(.up)),
      height: max(34, fittingSize.height.rounded(.up))
    )
  }

  private func resolvedFrame(near rect: CGRect, size: CGSize) -> CGRect {
    guard let screen = NSScreen.screens.first(where: { $0.frame.intersects(rect) }) ?? NSScreen.main else {
      return CGRect(origin: frame.origin, size: size)
    }

    let visible = screen.visibleFrame
    let x = min(max(visible.minX + 12, rect.midX - size.width / 2), visible.maxX - size.width - 12)
    let y = min(visible.maxY - size.height - 12, rect.maxY + 16)
    return CGRect(x: x.rounded(), y: y.rounded(), width: size.width, height: size.height)
  }

  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
}
