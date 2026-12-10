//
//  ScrollingCaptureHUDView.swift
//  Snapzy
//
//  SwiftUI content for the scrolling capture control HUD.
//  Chrome-free: the capsule glass buttons float on their own so the HUD never reads
//  as a second panel next to the preview rail.
//

import SwiftUI

struct ScrollingCaptureHUDView: View {
  @ObservedObject var model: ScrollingCaptureSessionModel
  let onStart: () -> Void
  let onDone: () -> Void
  let onCancel: () -> Void
  let onToggleAutoScroll: () -> Void

  var body: some View {
    VStack(spacing: 8) {
      if model.showsTips && model.phase == .ready {
        tipsCard
          .transition(.opacity)
      }
      actionButtons
        .fixedSize(horizontal: true, vertical: false)
    }
    .animation(LiquidGlassTokens.settleSpring, value: model.phase)
    .animation(.easeOut(duration: 0.15), value: model.showsTips)
  }

  // MARK: - Tips

  /// Fork: CleanShot X puts a "?" beside Start Capture that explains what breaks a
  /// scrolling capture.
  private var tipsCard: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(L10n.ScrollingCapture.tipsTitle)
        .font(.system(size: 12, weight: .semibold))
      ForEach([
        L10n.ScrollingCapture.tipsSelection,
        L10n.ScrollingCapture.tipsSpeed,
        L10n.ScrollingCapture.tipsUp,
      ], id: \.self) { tip in
        HStack(alignment: .firstTextBaseline, spacing: 6) {
          Text("•")
          Text(tip).fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
      }
    }
    .padding(12)
    .frame(width: 300, alignment: .leading)
    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
  }

  // MARK: - Actions

  @ViewBuilder
  private var actionButtons: some View {
    switch model.phase {
    case .ready:
      // Fork: CleanShot X's controls carry glyphs: × Cancel, ? tips, ↓ Start Capture.
      HStack(spacing: 8) {
        Button(action: onCancel) {
          Label(L10n.Common.cancel, systemImage: "xmark")
        }
        .buttonStyle(.liquidGlass(emphasis: .secondary, capsule: true))

        Button {
          model.showsTips.toggle()
        } label: {
          Image(systemName: "questionmark")
            .font(.system(size: 11, weight: .bold))
            .accessibilityLabel(L10n.ScrollingCapture.tipsButton)
        }
        .buttonStyle(.liquidGlass(emphasis: model.showsTips ? .primary : .secondary, capsule: true))
        .help(L10n.ScrollingCapture.tipsButton)

        Button(action: onStart) {
          Label(L10n.ScrollingCapture.startCapture, systemImage: "arrow.down")
        }
        .buttonStyle(.liquidGlass(emphasis: .primary, capsule: true))
        .disabled(!model.canStartCapture)
      }
      .liquidGlassGroup(spacing: 8)

    case .capturing, .finalizing, .saving:
      HStack(spacing: 8) {
        Button(action: onCancel) {
          Label(L10n.Common.cancel, systemImage: "xmark")
        }
        .buttonStyle(.liquidGlass(emphasis: .secondary, capsule: true))
        .disabled(!model.canCancelSession)

        Button(action: onToggleAutoScroll) {
          Label(
            model.isAutoScrolling ? L10n.ScrollingCapture.stopAutoScroll : L10n.ScrollingCapture.autoScroll,
            // CleanShot X: auto-scroll arrows, and a pause glyph while it runs.
            systemImage: model.isAutoScrolling ? "pause.fill" : "arrow.down.to.line"
          )
          .lineLimit(1)
          .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(.liquidGlass(
          emphasis: model.isAutoScrolling ? .primary : .secondary,
          capsule: true
        ))
        .disabled(!model.canToggleAutoScroll)

        Button(action: onDone) {
          Label(L10n.Common.done, systemImage: "checkmark")
        }
        .buttonStyle(.liquidGlass(emphasis: .primary, capsule: true))
        .disabled(!model.canFinishCapture)
      }
      .liquidGlassGroup(spacing: 8)
    }
  }
}
