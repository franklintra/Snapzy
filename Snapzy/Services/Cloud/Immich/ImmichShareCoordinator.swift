//
//  ImmichShareCoordinator.swift
//  Snapzy
//
//  One-click sharing of files that are not a fresh capture: History items (one or many),
//  the clipboard, and `snapzy://share?path=…` from other apps. Each file is kept in the
//  capture folder and History, shared through the normal upload path (Immich, offline
//  queue included), and the links land on the clipboard, one per line.
//

import AppKit
import Foundation
import UniformTypeIdentifiers

@MainActor
final class ImmichShareCoordinator {
  static let shared = ImmichShareCoordinator()

  /// Media Immich stores: images, GIFs, and videos. Anything else is refused, so a link
  /// from another app can never publish a document or a key file.
  nonisolated static let shareableExtensions: Set<String> = [
    "png", "jpg", "jpeg", "heic", "heif", "webp", "avif", "gif", "tif", "tiff", "bmp",
    "mov", "mp4", "m4v",
  ]

  nonisolated static func isShareable(_ url: URL) -> Bool {
    url.isFileURL && shareableExtensions.contains(url.pathExtension.lowercased())
  }

  private var isSharing = false

  // MARK: Entry Points

  /// Shares files; History items pass `addToHistory: false` since they are already there.
  func share(fileURLs: [URL], addToHistory: Bool = true) async {
    guard CloudManager.shared.isConfigured else {
      AppToastManager.shared.show(message: L10n.CloudOperation.notConfigured, style: .warning)
      return
    }
    let files = fileURLs.filter(Self.isShareable)
    guard !files.isEmpty else {
      AppToastManager.shared.show(message: L10n.Immich.nothingToShare, style: .warning)
      return
    }

    var links: [String] = []
    var queued = 0
    var failures: [String] = []

    for file in files {
      do {
        let inFolder = try keepInCaptureFolder(file, addToHistory: addToHistory)
        let result = try await CloudShareService.shared.upload(fileURL: inFolder)
        links.append(result.publicURL.absoluteString)
      } catch CloudError.queuedOffline {
        queued += 1
      } catch {
        failures.append(error.localizedDescription)
        DiagnosticLogger.shared.logError(.cloud, error, "Immich share failed", context: ["fileName": file.lastPathComponent])
      }
    }

    if !links.isEmpty {
      ClipboardHelper.copyText(links.joined(separator: "\n"))
      SoundManager.play("Pop")
      AppToastManager.shared.show(
        message: links.count == 1 ? L10n.Immich.linkCopied : L10n.Immich.linksCopied(links.count),
        style: .success,
        duration: 1.8
      )
    }
    if queued > 0 {
      AppToastManager.shared.show(message: L10n.Immich.queuedOffline, style: .warning, duration: 4)
    }
    if let failure = failures.first {
      AppToastManager.shared.show(message: failure, style: .error, duration: 4)
    }
  }

  /// Shares what the clipboard holds: media file URLs, or image data saved as a PNG
  /// into the capture folder first.
  func shareClipboard(_ pasteboard: NSPasteboard = .general) {
    guard !isSharing else { return }
    let fileURLs = (pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? [])
      .filter(Self.isShareable)

    let files: [URL]
    if !fileURLs.isEmpty {
      files = fileURLs
    } else if let image = NSImage(pasteboard: pasteboard), let saved = saveClipboardImage(image) {
      files = [saved]
    } else {
      AppToastManager.shared.show(message: L10n.Immich.clipboardEmpty, style: .warning)
      return
    }

    isSharing = true
    Task {
      await share(fileURLs: files)
      isSharing = false
    }
  }

  /// `snapzy://share?path=/abs/path` (repeatable; `file=` is accepted too).
  func shareFromDeepLink(paths: [URL]) {
    let refused = paths.filter { !Self.isShareable($0) }
    if !refused.isEmpty {
      DiagnosticLogger.shared.log(.warning, .action, "Share deeplink refused non-media files", context: ["count": "\(refused.count)"])
      AppToastManager.shared.show(message: L10n.Immich.nothingToShare, style: .warning)
    }
    let files = paths.filter(Self.isShareable)
    guard !files.isEmpty else { return }
    Task { await share(fileURLs: files) }
  }

  // MARK: Steps

  /// The file inside the capture folder, recorded in History like a capture.
  private func keepInCaptureFolder(_ file: URL, addToHistory: Bool) throws -> URL {
    let access = SandboxFileAccessManager.shared.beginAccessingURL(file)
    defer { access.stop() }
    let inFolder = try ImmichCaptureFolder.fileInFolder(
      file,
      folder: SandboxFileAccessManager.shared.exportLocationURL
    )
    if addToHistory, !CaptureHistoryStore.shared.hasRecord(forFilePath: inFolder.path) {
      let isVideo = ["mov", "mp4", "m4v", "gif"].contains(inFolder.pathExtension.lowercased())
      Task {
        if isVideo {
          await PostCaptureActionHandler.shared.addVideoToHistory(url: inFolder)
        } else {
          await PostCaptureActionHandler.shared.addScreenshotToHistory(url: inFolder)
        }
      }
    }
    return inFolder
  }

  private func saveClipboardImage(_ image: NSImage) -> URL? {
    guard let tiff = image.tiffRepresentation,
      let bitmap = NSBitmapImageRep(data: tiff),
      let png = bitmap.representation(using: .png, properties: [:])
    else {
      return nil
    }
    let folder = SandboxFileAccessManager.shared.exportLocationURL
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
    let base = "Clipboard \(formatter.string(from: Date()))"
    do {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      var url = folder.appendingPathComponent("\(base).png")
      var attempt = 2
      while FileManager.default.fileExists(atPath: url.path) {
        url = folder.appendingPathComponent("\(base)-\(attempt).png")
        attempt += 1
      }
      try png.write(to: url, options: .atomic)
      return url
    } catch {
      DiagnosticLogger.shared.logError(.cloud, error, "Clipboard image save failed")
      AppToastManager.shared.show(message: error.localizedDescription, style: .error)
      return nil
    }
  }
}
