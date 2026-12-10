//
//  FileRevealer.swift
//  Snapzy
//
//  Shows files in Finder with scoped access. One entry point for History,
//  Quick Access and automation "Reveal" steps.
//

import AppKit
import Foundation

@MainActor
enum FileRevealer {
  static func reveal(_ urls: [URL]) {
    let existing = urls.filter { FileManager.default.fileExists(atPath: $0.path) }
    guard !existing.isEmpty else {
      DiagnosticLogger.shared.log(.warning, .action, "Reveal in Finder skipped; file missing")
      return
    }
    let accesses = existing.map { SandboxFileAccessManager.shared.beginAccessingURL($0) }
    defer { accesses.forEach { $0.stop() } }
    NSWorkspace.shared.activateFileViewerSelecting(existing)
  }

  /// Opens a file in the system's default app for its type (Preview for images,
  /// QuickTime for videos), like CleanShot X's Open.
  static func openWithDefaultApp(_ url: URL) {
    guard FileManager.default.fileExists(atPath: url.path) else {
      DiagnosticLogger.shared.log(.warning, .action, "Open skipped; file missing")
      return
    }
    let access = SandboxFileAccessManager.shared.beginAccessingURL(url)
    NSWorkspace.shared.open(url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
      access.stop()
      if let error {
        Task { @MainActor in
          DiagnosticLogger.shared.logError(.action, error, "Open with default app failed")
        }
      }
    }
  }
}
