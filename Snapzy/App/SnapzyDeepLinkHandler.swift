//
//  SnapzyDeepLinkHandler.swift
//  Snapzy
//
//  Handles snapzy:// automation URLs for external launchers and workflows.
//

import AppKit
import Foundation

@MainActor
struct SnapzyDeepLinkHandler {
  private let screenCaptureViewModel: ScreenCaptureViewModel

  init(screenCaptureViewModel: ScreenCaptureViewModel) {
    self.screenCaptureViewModel = screenCaptureViewModel
  }

  /// `sender` comes from the URL event's code signature (`DeepLinkSender.from`).
  /// Anything else that calls this is treated as an unknown sender.
  func handle(_ url: URL, sender: DeepLinkSender = .other(appName: nil)) {
    guard UserDefaults.standard.object(forKey: PreferencesKeys.urlSchemeEnabled) as? Bool ?? true else {
      DiagnosticLogger.shared.log(
        .info,
        .action,
        "Ignored deeplink because URL scheme is disabled in preferences",
        context: ["url": url.absoluteString]
      )
      return
    }

    guard let action = SnapzyDeepLinkAction(url: url) else {
      DiagnosticLogger.shared.log(
        .warning,
        .action,
        "Ignored unsupported deeplink",
        context: [
          "scheme": url.scheme ?? "",
          "host": url.host ?? "",
          "path": url.path,
        ]
      )
      return
    }

    DiagnosticLogger.shared.log(
      .info,
      .action,
      "Handling deeplink",
      context: ["action": action.logName]
    )

    switch action {
    case .captureFullscreen:
      screenCaptureViewModel.captureFullscreen()
    case .captureArea:
      screenCaptureViewModel.captureArea()
    case .captureRepeatArea:
      screenCaptureViewModel.captureRepeatArea()
    case .captureDelayed:
      screenCaptureViewModel.captureDelayed()
    case .captureDelayedFullscreen:
      screenCaptureViewModel.captureDelayedFullscreen()
    case .captureApplication:
      screenCaptureViewModel.captureApplication()
    case .captureActiveWindow:
      screenCaptureViewModel.captureActiveWindow()
    case .captureAreaAnnotate:
      screenCaptureViewModel.captureAreaAnnotate()
    case .captureScrolling:
      screenCaptureViewModel.captureScrolling()
    case .captureOCR:
      screenCaptureViewModel.captureOCR()
    case .captureTranslate:
      screenCaptureViewModel.captureTranslate()
    case .captureSmartElement:
      SmartElementCaptureController.shared.startCapture()
    case .captureObjectCutout:
      screenCaptureViewModel.captureObjectCutout()
    case .recordScreen:
      screenCaptureViewModel.startRecordingFlow()
    case .recordApplication:
      screenCaptureViewModel.startApplicationRecordingFlow()
    case .openAnnotate:
      AnnotateManager.shared.openEmptyAnnotation()
      NSApp.activate(ignoringOtherApps: true)
    case .openAnnotateFile(let fileURL):
      // Opens a local image in the editor only: nothing is uploaded or sent anywhere.
      guard FileManager.default.isReadableFile(atPath: fileURL.path),
            NSImage(contentsOf: fileURL) != nil else {
        DiagnosticLogger.shared.log(.warning, .action, "Annotate deeplink file is not a readable image")
        AnnotateManager.shared.openEmptyAnnotation()
        NSApp.activate(ignoringOtherApps: true)
        return
      }
      AnnotateManager.shared.openAnnotation(url: fileURL)
      NSApp.activate(ignoringOtherApps: true)
    case .openCombine(let fileURLs):
      if fileURLs.count >= 2 {
        AnnotateManager.shared.openCombineImages(urls: fileURLs)
      } else {
        CombineImagesCoordinator.shared.presentPicker()
      }
      NSApp.activate(ignoringOtherApps: true)
    case .openVideoEditor:
      VideoEditorManager.shared.openEmptyEditor()
      NSApp.activate(ignoringOtherApps: true)
    case .openCloudUploads:
      if CloudUploadHistoryWindowController.shared.toggleWindow() {
        NSApp.activate(ignoringOtherApps: true)
      }
    case .openHistory:
      HistoryFloatingManager.shared.toggle()
    case .pickColor:
      screenCaptureViewModel.pickColor()
    case .measureScreen:
      screenCaptureViewModel.measureScreen()
    case .showShortcuts:
      ShortcutOverlayManager.shared.toggle()
    case .openSettings(let tab):
      AppStatusBarController.shared.openPreferencesWindow(tab: tab)
    case .runAutomation(let ref):
      runAutomation(ref, url: url)
    case .share(let files):
      // Any page or app can send this link, and Snapzy can read the whole home
      // folder: only OpenYoink shares without asking (audit finding).
      if DeepLinkConsent.needsConfirmation(action, from: sender) {
        guard Self.confirmShare(files, sender: sender) else {
          DiagnosticLogger.shared.log(.info, .action, "Share deeplink declined by the user", context: ["count": "\(files.count)"])
          return
        }
      }
      // OpenYoink waits for this to know Snapzy took the request (an older Snapzy
      // never posts it). No payload: other apps can observe it.
      Self.postShareReceived()
      // Media only (images, GIFs, videos): see ImmichShareCoordinator.isShareable.
      ImmichShareCoordinator.shared.shareFromDeepLink(paths: files)
    case .importAutomation(let remote):
      // Downloads (https, ≤ 256 KB) into the import sheet; nothing is added or enabled on its own.
      AutomationImportCoordinator.shared.open(remoteURL: remote)
      NSApp.activate(ignoringOtherApps: true)
    }
  }

  /// Asks before a share link from anyone but OpenYoink uploads files.
  /// Lists the files that would go out; nothing is uploaded unless confirmed.
  private static func confirmShare(_ files: [URL], sender: DeepLinkSender) -> Bool {
    let shareable = files.filter(ImmichShareCoordinator.isShareable)
    // Nothing would upload: let the share path report it without a prompt.
    guard !shareable.isEmpty else { return true }
    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.messageText = L10n.Immich.shareConfirmTitle
    let intro: String
    if case .other(let appName?) = sender {
      intro = L10n.Immich.shareConfirmApp(appName)
    } else {
      intro = L10n.Immich.shareConfirmUnknown
    }
    alert.informativeText = intro + "\n\n" + DeepLinkConsent.fileList(shareable)
    alert.addButton(withTitle: L10n.Immich.shareConfirmButton)
    alert.addButton(withTitle: L10n.Common.cancel)
    // Cancel is the default: Return must not publish anything.
    alert.buttons[0].keyEquivalent = ""
    alert.buttons[1].keyEquivalent = "\r"
    NSApp.activate(ignoringOtherApps: true)
    return alert.runModal() == .alertFirstButtonReturn
  }

  static let shareReceivedNotification = Notification.Name("com.franklintra.snapzy.share.received")

  /// Tells the app that sent a `snapzy://share` link that Snapzy accepted it,
  /// before the upload starts.
  static func postShareReceived() {
    DistributedNotificationCenter.default().postNotificationName(
      shareReceivedNotification,
      object: nil,
      userInfo: nil,
      deliverImmediately: true
    )
  }

  /// Runs only automations that allow other apps. Files are never taken from a
  /// URL: any page could otherwise upload a local file.
  private func runAutomation(_ ref: AutomationRef, url: URL) {
    if SnapzyDeepLinkAction.hasFileParameter(url) {
      DiagnosticLogger.shared.log(.warning, .action, "Automation deeplink file parameter ignored")
    }
    Task { @MainActor in
      let outcome = await AutomationLauncher.shared.launch(ref, invocation: .urlScheme)
      guard case .rejected(let rejection) = outcome else { return }
      AppToastManager.shared.show(message: rejection.localizedMessage, style: .warning)
    }
  }
}

enum SnapzyDeepLinkAction: Equatable {
  case captureFullscreen
  case captureArea
  case captureRepeatArea
  case captureDelayed
  case captureDelayedFullscreen
  case captureApplication
  case captureActiveWindow
  case captureAreaAnnotate
  case captureScrolling
  case captureOCR
  case captureTranslate
  case captureSmartElement
  case captureObjectCutout
  case recordScreen
  case recordApplication
  case openAnnotate
  /// `snapzy://open/annotate?file=<path>` (or `filepath=`) opens one local image.
  case openAnnotateFile(URL)
  case openCombine([URL])
  case openVideoEditor
  case openCloudUploads
  case openHistory
  case pickColor
  case measureScreen
  case showShortcuts
  case openSettings(PreferencesTab?)
  case runAutomation(AutomationRef)
  /// `snapzy://automation/import?url=https://…` (milestone 6).
  case importAutomation(URL)
  /// `snapzy://share?path=<percent-encoded absolute path>` (repeatable; `file=` also works).
  case share([URL])

  init?(url: URL) {
    guard url.scheme?.lowercased() == "snapzy" else { return nil }

    let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
    let host = url.host?.lowercased()
    let pathParts = url.path.split(separator: "/").map { $0.lowercased() }
    let parts = ([host] + pathParts).compactMap { $0 }
    let command = parts.joined(separator: "/")

    switch command {
    case "capture/fullscreen", "capture-screen", "capture-fullscreen", "fullscreen", "screenshot/fullscreen":
      self = .captureFullscreen
    case "capture/area", "capture-area", "area", "screenshot/area":
      self = .captureArea
    case "capture/repeat-area", "repeat-area", "capture-repeat-area", "screenshot/repeat-area":
      self = .captureRepeatArea
    case "capture/delayed", "delayed-capture", "capture-delayed", "screenshot/delayed":
      self = Self.delayedCaptureAction(from: components)
    case "capture/delayed-fullscreen", "delayed-fullscreen", "capture-delayed-fullscreen",
      "screenshot/delayed-fullscreen":
      self = .captureDelayedFullscreen
    case "capture/application", "capture/window", "application-capture", "window-capture", "screenshot/window":
      self = .captureApplication
    case "capture/active-window", "capture/focused-window", "active-window-capture",
      "active-window", "screenshot/active-window":
      self = .captureActiveWindow
    case "capture/area-annotate", "capture-area-annotate", "area-annotate", "screenshot/area-annotate":
      self = .captureAreaAnnotate
    case "capture/scrolling", "scrolling-capture", "capture-scrolling", "scrolling", "screenshot/scrolling":
      self = .captureScrolling
    case "capture/ocr", "capture/text", "capture-text", "ocr", "text":
      self = .captureOCR
    case "capture/translate", "translate", "capture-translate", "translate-text":
      self = .captureTranslate
    case "capture/smart-element", "smart-element", "capture-smart-element", "smart":
      self = .captureSmartElement
    case "capture/object-cutout", "object-cutout", "capture-object-cutout", "cutout":
      self = .captureObjectCutout
    case "record/screen", "record-screen", "screen-recording", "recording", "record":
      self = .recordScreen
    case "record/application", "record/window", "application-recording", "window-recording", "recording/window":
      self = .recordApplication
    case "open/annotate", "annotate", "open-annotate":
      // `?file=` (or CleanShot's `?filepath=`) opens that image instead of an empty editor.
      if let fileURL = Self.annotateFileURL(from: components) {
        self = .openAnnotateFile(fileURL)
      } else {
        self = .openAnnotate
      }
    case "open/combine", "combine", "combine-images", "open-combine":
      self = .openCombine(Self.combineFileURLs(from: components))
    case "open/video-editor", "video-editor", "edit-video", "open-video-editor":
      self = .openVideoEditor
    case "open/cloud-uploads", "cloud-uploads", "uploads", "open-uploads":
      self = .openCloudUploads
    case "share", "share/file", "share-file":
      let files = Self.shareFileURLs(from: components)
      guard !files.isEmpty else { return nil }
      self = .share(files)
    case "open/history", "history", "capture-history":
      self = .openHistory
    case "tools/pick-color", "pick-color", "color-picker":
      self = .pickColor
    case "tools/measure", "tools/ruler", "measure", "ruler", "screen-ruler", "measure-screen":
      self = .measureScreen
    case "show/shortcuts", "shortcuts", "keyboard-shortcuts", "show-shortcuts":
      self = .showShortcuts
    case "automation/run", "automations/run", "workflow/run":
      guard let ref = Self.automationRef(from: components) else { return nil }
      self = .runAutomation(ref)
    case "automation/import", "automations/import":
      guard let raw = components?.queryItems?.first(where: { $0.name == "url" })?.value,
            let remote = URL(string: raw), remote.scheme?.lowercased() == "https"
      else { return nil }
      self = .importAutomation(remote)
    case "automations", "automation", "workflows":
      self = .openSettings(.automations)
    case "settings", "preferences":
      self = .openSettings(Self.preferencesTab(from: components, pathParts: pathParts))
    case let value where value.hasPrefix("settings/"):
      self = .openSettings(Self.preferencesTab(from: components, pathParts: pathParts))
    case let value where value.hasPrefix("preferences/"):
      self = .openSettings(Self.preferencesTab(from: components, pathParts: pathParts))
    default:
      return nil
    }
  }

  var logName: String {
    switch self {
    case .captureFullscreen: return "captureFullscreen"
    case .captureArea: return "captureArea"
    case .captureRepeatArea: return "captureRepeatArea"
    case .captureDelayed: return "captureDelayed"
    case .captureDelayedFullscreen: return "captureDelayedFullscreen"
    case .captureApplication: return "captureApplication"
    case .captureActiveWindow: return "captureActiveWindow"
    case .captureAreaAnnotate: return "captureAreaAnnotate"
    case .captureScrolling: return "captureScrolling"
    case .captureOCR: return "captureOCR"
    case .captureTranslate: return "captureTranslate"
    case .captureSmartElement: return "captureSmartElement"
    case .captureObjectCutout: return "captureObjectCutout"
    case .recordScreen: return "recordScreen"
    case .recordApplication: return "recordApplication"
    case .openAnnotate: return "openAnnotate"
    case .openAnnotateFile: return "openAnnotateFile"
    case .openCombine(let fileURLs): return "openCombine(\(fileURLs.count))"
    case .openVideoEditor: return "openVideoEditor"
    case .openCloudUploads: return "openCloudUploads"
    case .openHistory: return "openHistory"
    case .pickColor: return "pickColor"
    case .measureScreen: return "measureScreen"
    case .showShortcuts: return "showShortcuts"
    case .openSettings(let tab): return "openSettings(\(String(describing: tab)))"
    case .runAutomation: return "runAutomation"
    case .importAutomation: return "importAutomation"
    case .share(let files): return "share(\(files.count))"
    }
  }

  /// `?id=<uuid>` wins over `?name=<name>`.
  private static func automationRef(from components: URLComponents?) -> AutomationRef? {
    let items = components?.queryItems ?? []
    func value(_ name: String) -> String? {
      let raw = items.first(where: { $0.name.lowercased() == name })?
        .value?
        .trimmingCharacters(in: .whitespacesAndNewlines)
      return raw?.isEmpty == false ? raw : nil
    }
    if let id = value("id") {
      return UUID(uuidString: id).map(AutomationRef.id) ?? .name(id)
    }
    return value("name").map(AutomationRef.name)
  }

  static func hasFileParameter(_ url: URL) -> Bool {
    URLComponents(url: url, resolvingAgainstBaseURL: false)?
      .queryItems?
      .contains { $0.name.lowercased() == "file" } ?? false
  }

  /// `snapzy://capture/delayed?mode=fullscreen` captures the whole display.
  /// Any other mode, including a missing query, keeps area selection.
  private static func delayedCaptureAction(from components: URLComponents?) -> SnapzyDeepLinkAction {
    let mode = components?.queryItems?
      .first(where: { $0.name.lowercased() == "mode" })?
      .value?
      .lowercased()
    return mode == "fullscreen" ? .captureDelayedFullscreen : .captureDelayed
  }

  private static func annotateFileURL(from components: URLComponents?) -> URL? {
    guard let value = components?.queryItems?
      .first(where: { ["file", "filepath"].contains($0.name.lowercased()) })?
      .value?
      .trimmingCharacters(in: .whitespacesAndNewlines),
      !value.isEmpty else { return nil }
    if let url = URL(string: value), url.isFileURL {
      return url.standardizedFileURL
    }
    return URL(fileURLWithPath: (value as NSString).expandingTildeInPath).standardizedFileURL
  }

  private static func shareFileURLs(from components: URLComponents?) -> [URL] {
    components?.queryItems?
      .filter { ["path", "file"].contains($0.name.lowercased()) }
      .compactMap { item in
        guard let value = item.value, !value.isEmpty else { return nil }
        if let url = URL(string: value), url.isFileURL {
          return url.standardizedFileURL
        }
        let expanded = (value as NSString).expandingTildeInPath
        guard expanded.hasPrefix("/") else { return nil }
        return URL(fileURLWithPath: expanded).standardizedFileURL
      } ?? []
  }

  private static func combineFileURLs(from components: URLComponents?) -> [URL] {
    components?.queryItems?
      .filter { $0.name.lowercased() == "file" }
      .compactMap { item in
        guard let value = item.value, !value.isEmpty else { return nil }
        if let url = URL(string: value), url.isFileURL {
          return url.standardizedFileURL
        }
        return URL(fileURLWithPath: (value as NSString).expandingTildeInPath).standardizedFileURL
      } ?? []
  }

  private static func preferencesTab(from components: URLComponents?, pathParts: [String]) -> PreferencesTab? {
    let queryTab = components?.queryItems?
      .first(where: { $0.name.lowercased() == "tab" })?
      .value?
      .lowercased()

    let pathTab = pathParts.first
    return preferencesTab(named: queryTab ?? pathTab)
  }

  private static func preferencesTab(named name: String?) -> PreferencesTab? {
    switch name {
    case "general":
      return .general
    case "menubar", "menu-bar":
      return .menuBar
    case "capture", "screenshots", "screenshot":
      return .capture
    case "annotate", "annotation", "annotations":
      return .annotate
    case "ai", "ask", "ask-ai":
      return .ai
    case "translate", "translation", "translations":
      return .translate
    case "quick-access", "quickaccess":
      return .quickAccess
    case "history":
      return .history
    case "shortcuts", "keyboard-shortcuts":
      return .shortcuts
    case "automations", "automation", "workflows":
      return .automations
    case "permissions", "privacy":
      return .permissions
    case "command-line", "commandline", "cli":
      return .commandLine
    case "cloud", "uploads":
      return .cloud
    case "advanced", "configuration", "config", "toml":
      return .advanced
    case "about":
      return .about
    default:
      return nil
    }
  }
}
