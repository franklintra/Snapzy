//
//  CrashReportService.swift
//  Snapzy
//
//  Centralized problem report presentation logic.
//  Both the status bar menu and preferences call this single entry point.
//

import AppKit

enum CrashReportService {

  static let bugReportURL = URL(string: "https://snapzy.app/bug-report")!

  /// Fork: never offers the upstream bug-report web page (no phone-home path). Builds the
  /// diagnostic log archive locally and shows it in Finder; nothing leaves the Mac.
  /// Always returns `false`: no report page is opened.
  @MainActor
  @discardableResult
  static func presentAlert() -> Bool {
    revealLocalDiagnostics()
    return false
  }

  /// Shows the local log archive (or the log folder when the archive fails) in Finder.
  @MainActor
  static func revealLocalDiagnostics() {
    if let archiveURL = makeLogArchive() {
      NSWorkspace.shared.activateFileViewerSelecting([archiveURL])
    } else {
      NSWorkspace.shared.open(DiagnosticLogger.shared.logDirectoryURL)
    }
  }

  private static func makeLogArchive() -> URL? {
    do {
      return try ProblemReportLogArchive.makeArchive(
        from: DiagnosticLogger.shared.logDirectoryURL,
        reportURL: bugReportURL
      )
    } catch {
      DiagnosticLogger.shared.logError(.preferences, error, "Problem report log archive failed")
      return nil
    }
  }
}
