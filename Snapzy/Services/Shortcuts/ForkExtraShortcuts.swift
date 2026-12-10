//
//  ForkExtraShortcuts.swift
//  Snapzy (franklintra fork)
//
//  Global shortcuts that upstream Snapzy has no action for. They live in one
//  file so the fork rebases cleanly: KeyboardShortcutManager only calls
//  register / unregister / handle.
//

import Carbon.HIToolbox
import Foundation

@MainActor
enum ForkExtraShortcuts {
  /// Shift + Cmd + 0: capture text and copy it without line breaks
  /// (CleanShot X "Capture Text without line breaks").
  static let ocrWithoutLineBreaksHotkeyID = EventHotKeyID(signature: OSType(0x5A53_4B30), id: 900)  // "ZSK0"
  static let ocrWithoutLineBreaksShortcut = ShortcutConfig(
    keyCode: UInt32(kVK_ANSI_0),
    modifiers: UInt32(cmdKey | shiftKey)
  )

  /// Set to false with `defaults write` to free Shift + Cmd + 0.
  static let ocrWithoutLineBreaksEnabledKey = "fork.ocrWithoutLineBreaks.enabled"

  private static var hotkeyRefs: [EventHotKeyRef] = []

  static func register() {
    unregister()
    let enabled = UserDefaults.standard.object(forKey: ocrWithoutLineBreaksEnabledKey) as? Bool ?? true
    guard enabled else { return }

    var ref: EventHotKeyRef?
    let status = RegisterEventHotKey(
      ocrWithoutLineBreaksShortcut.keyCode,
      ocrWithoutLineBreaksShortcut.modifiers,
      ocrWithoutLineBreaksHotkeyID,
      GetApplicationEventTarget(),
      0,
      &ref
    )
    if status == noErr, let ref {
      hotkeyRefs.append(ref)
    } else {
      DiagnosticLogger.shared.log(
        .warning,
        .action,
        "Fork shortcut not registered: ocr-without-line-breaks",
        context: ["status": "\(status)"]
      )
    }
  }

  static func unregister() {
    for ref in hotkeyRefs {
      UnregisterEventHotKey(ref)
    }
    hotkeyRefs.removeAll()
  }

  /// Returns true when `id` belongs to a fork shortcut (handled or not).
  static func handle(id: UInt32, delegate: KeyboardShortcutDelegate?) -> Bool {
    guard id == ocrWithoutLineBreaksHotkeyID.id else { return false }
    DiagnosticLogger.shared.log(.info, .action, "Shortcut triggered: ocr-without-line-breaks")
    guard let viewModel = delegate as? ScreenCaptureViewModel else {
      DiagnosticLogger.shared.log(.warning, .action, "Shortcut ocr-without-line-breaks ignored: no capture view model")
      return true
    }
    viewModel.captureOCRWithoutLineBreaks()
    return true
  }
}
