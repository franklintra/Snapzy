//
//  RecordingSetupPanelView.swift
//  Snapzy
//
//  Fork: CleanShot X-style pre-record panel. Three dark rounded cards stacked in the middle of
//  the selected area: a settings card (options, W × H, capture mode, screenshot / mic, system
//  audio, camera, clicks, keystrokes), a record card (Record GIF, Record Video) and, for video,
//  a studio card.
//

import AppKit
import SwiftUI

struct RecordingSetupPanelView: View {
  @ObservedObject var state: RecordingToolbarState
  let onRecord: () -> Void
  let onCapture: () -> Void

  static let width: CGFloat = 330
  static let cardRadius: CGFloat = 18
  static let rowHeight: CGFloat = 52

  var body: some View {
    VStack(spacing: 14) {
      card {
        VStack(spacing: 0) {
          settingsRow
          cardDivider
          togglesRow
        }
      }

      card {
        VStack(spacing: 0) {
          recordRow(mode: .gif, icon: "gift", title: L10n.RecordingToolbar.outputGIF, shortcut: "⌥ ↩")
          cardDivider
          recordRow(mode: .video, icon: "video.fill", title: L10n.RecordingToolbar.outputVideo, shortcut: "↩")
        }
      }

      // Always laid out, so the window keeps one size; studio recording applies to video only.
      card { studioRow }
        .disabled(state.outputMode == .gif)
        .opacity(state.outputMode == .gif ? 0.5 : 1)
    }
    .frame(width: Self.width)
    .padding(10)
    .environment(\.colorScheme, .dark)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(L10n.RecordingToolbar.toolbarAccessibility)
  }

  // MARK: Rows

  private var settingsRow: some View {
    HStack(spacing: 0) {
      RecordingSetupOptionsCell(state: state)
        .frame(width: 56)
      cellDivider
      HStack(spacing: 6) {
        sizeField(Int(state.areaSize.width.rounded()))
        Text("×")
          .font(.system(size: 13))
          .foregroundColor(.white.opacity(0.5))
        sizeField(Int(state.areaSize.height.rounded()))
      }
      .frame(maxWidth: .infinity)
      cellDivider
      ToolbarCaptureAreaToggle(state: state)
        .padding(.horizontal, 6)
      cellDivider
      ToolbarIconButton(
        systemName: "camera",
        action: onCapture,
        accessibilityLabel: L10n.RecordingToolbar.captureScreenshot
      )
      .frame(width: 52)
    }
    .frame(height: Self.rowHeight)
  }

  private var togglesRow: some View {
    HStack(spacing: 0) {
      ToolbarMicToggleButton(state: state).frame(maxWidth: .infinity)
      cellDivider
      ToolbarSystemAudioToggleButton(state: state).frame(maxWidth: .infinity)
      cellDivider
      RecordingToolbarCameraToggleButton(state: state).frame(maxWidth: .infinity)
      cellDivider
      preferenceToggle(
        icon: "cursorarrow.click.2",
        title: L10n.RecordingToolbar.highlightClicks,
        isOn: state.highlightClicks
      ) {
        state.highlightClicks.toggle()
        UserDefaults.standard.set(state.highlightClicks, forKey: PreferencesKeys.recordingHighlightClicks)
      }
      cellDivider
      preferenceToggle(
        icon: "command.square",
        title: L10n.RecordingToolbar.showKeystrokes,
        isOn: state.showKeystrokes
      ) {
        state.showKeystrokes.toggle()
        UserDefaults.standard.set(state.showKeystrokes, forKey: PreferencesKeys.recordingShowKeystrokes)
      }
    }
    .frame(height: Self.rowHeight)
  }

  private func recordRow(mode: RecordingOutputMode, icon: String, title: String, shortcut: String) -> some View {
    RecordingSetupRowButton(isDisabled: state.isPreparingToRecord) {
      guard !state.isPreparingToRecord else { return }
      state.outputMode = mode
      UserDefaults.standard.set(mode.rawValue, forKey: PreferencesKeys.recordingOutputMode)
      onRecord()
    } label: {
      HStack(spacing: 12) {
        Image(systemName: icon)
          .font(.system(size: 15, weight: .medium))
          .frame(width: 24)
        Text("\(L10n.RecordingToolbar.record) \(title)")
          .font(.system(size: 15, weight: .medium))
        Spacer(minLength: 8)
        Text(shortcut)
          .font(.system(size: 13, weight: .medium))
          .foregroundColor(.white.opacity(0.45))
      }
    }
  }

  private var studioRow: some View {
    HStack(spacing: 12) {
      Image(systemName: "movieclapper")
        .font(.system(size: 15, weight: .medium))
        .frame(width: 24)
      Text(L10n.RecordingToolbar.studioRecording)
        .font(.system(size: 15, weight: .medium))
      Spacer(minLength: 8)
      Toggle(
        "",
        isOn: Binding(
          get: { state.studioRecording },
          set: { newValue in
            state.studioRecording = newValue
            UserDefaults.standard.set(newValue, forKey: PreferencesKeys.recordingStudioMode)
          }
        )
      )
      .labelsHidden()
      .toggleStyle(.switch)
      .controlSize(.small)
    }
    .foregroundColor(.white)
    .padding(.horizontal, 18)
    .frame(height: Self.rowHeight)
    .help(L10n.RecordingToolbar.studioRecordingHelp)
  }

  // MARK: Pieces

  private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
    content()
      .background(RecordingHUDBackground())
      .clipShape(RoundedRectangle(cornerRadius: Self.cardRadius, style: .continuous))
      .overlay(
        RoundedRectangle(cornerRadius: Self.cardRadius, style: .continuous)
          .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
      )
      .shadow(color: .black.opacity(0.3), radius: 10, y: 4)
  }

  private var cardDivider: some View {
    Rectangle()
      .fill(Color.white.opacity(0.1))
      .frame(height: 1)
  }

  private var cellDivider: some View {
    Rectangle()
      .fill(Color.white.opacity(0.1))
      .frame(width: 1)
  }

  private func sizeField(_ value: Int) -> some View {
    Text("\(value)")
      .font(.system(size: 15, weight: .medium))
      .monospacedDigit()
      .foregroundColor(.white)
      .lineLimit(1)
      .frame(minWidth: 52)
      .padding(.horizontal, 6)
      .frame(height: 30)
      .background(
        RoundedRectangle(cornerRadius: 8, style: .continuous)
          .fill(Color.black.opacity(0.3))
      )
  }

  private func preferenceToggle(icon: String, title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: icon)
        .font(.system(size: ToolbarConstants.iconSize, weight: .medium))
        .foregroundColor(isOn ? .accentColor : .white.opacity(0.85))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .frame(maxWidth: .infinity)
    .help("\(title): \(isOn ? L10n.Common.on : L10n.Common.off)")
    .accessibilityLabel(title)
  }
}

/// The options cell: CleanShot's sliders icon, opening Snapzy's recording options.
private struct RecordingSetupOptionsCell: View {
  @ObservedObject var state: RecordingToolbarState
  @State private var showsPopover = false
  @State private var isHovered = false

  var body: some View {
    Button {
      showsPopover.toggle()
    } label: {
      ToolbarIconButtonLabel(systemName: "slider.vertical.3", isHovered: isHovered || showsPopover)
    }
    .buttonStyle(.plain)
    .onHover { isHovered = $0 }
    .popover(isPresented: $showsPopover, arrowEdge: .bottom) {
      ToolbarOptionsPopoverContent(state: state)
    }
    .accessibilityLabel(L10n.RecordingToolbar.recordingOptionsAccessibility)
  }
}

/// A full-width row button that lights up under the pointer, like CleanShot's record rows.
private struct RecordingSetupRowButton<Label: View>: View {
  let isDisabled: Bool
  let action: () -> Void
  @ViewBuilder let label: () -> Label
  @State private var isHovered = false

  var body: some View {
    Button(action: action) {
      label()
        .foregroundColor(.white.opacity(isDisabled ? 0.5 : 1))
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity, minHeight: RecordingSetupPanelView.rowHeight)
        .background(Color.white.opacity(isHovered && !isDisabled ? 0.1 : 0))
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { isHovered = $0 }
  }
}

/// Dark behind-window blur for one card of the panel.
private struct RecordingHUDBackground: NSViewRepresentable {
  func makeNSView(context: Context) -> NSVisualEffectView {
    let view = NSVisualEffectView()
    view.material = .hudWindow
    view.blendingMode = .behindWindow
    view.state = .active
    view.appearance = NSAppearance(named: .darkAqua)
    return view
  }

  func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
