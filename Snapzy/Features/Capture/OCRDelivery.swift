//
//  OCRDelivery.swift
//  Snapzy
//
//  How an OCR capture reports a slow run and hands over a late result.
//

import AppKit

/// What text recognition produced for one capture. "Failed" must never be shown as "no text".
enum OCRTextOutcome {
  case recognized(String)
  case noText
  case failed(Error)

  var text: String? {
    if case .recognized(let text) = self { return text }
    return nil
  }

  var failure: Error? {
    if case .failed(let error) = self { return error }
    return nil
  }
}

/// Fork: joins recognized lines into one line, like CleanShot X with "Keep line breaks" off.
nonisolated enum OCRLineJoiner {
  static var keepsLineBreaksByDefault: Bool {
    UserDefaults.standard.object(forKey: PreferencesKeys.ocrKeepLineBreaks) as? Bool ?? true
  }

  static func apply(to text: String?, keepLineBreaks: Bool) -> String? {
    guard let text, !keepLineBreaks else { return text }
    return join(text)
  }

  /// Each line is trimmed and lines are joined with one space; empty lines are dropped.
  static func join(_ text: String) -> String {
    text
      .components(separatedBy: .newlines)
      .map { $0.trimmingCharacters(in: .whitespaces) }
      .filter { !$0.isEmpty }
      .joined(separator: " ")
  }
}

/// Rules for results that arrive after the user has likely moved on.
nonisolated enum OCRDeliveryPolicy {
  /// Recognition running longer than this is announced as slow.
  static let slowThreshold: TimeInterval = 3
  /// Past this, a translation waits for a click instead of popping up.
  static let unattendedThreshold: TimeInterval = 10

  /// A late result must not replace something the user copied while waiting.
  /// Quick runs always write: the capture is still what the user is doing.
  static func shouldHoldClipboard(
    elapsed: TimeInterval,
    changeCountAtStart: Int,
    currentChangeCount: Int
  ) -> Bool {
    elapsed >= slowThreshold && currentChangeCount != changeCountAtStart
  }

  static func shouldHoldTranslation(elapsed: TimeInterval) -> Bool {
    elapsed >= unattendedThreshold
  }
}

/// Tells the user why one OCR capture is taking long, whether or not the menu bar
/// spinner is visible.
@MainActor
final class OCRSlowRunNotice {
  private let progressToast: AppToastHandle?
  private var ownToast: AppToastHandle?
  private var timer: Task<Void, Never>?
  private var isSlow = false
  private var usesBuiltInEngine = true

  /// - Parameter progressToast: the capture's existing progress toast, reused when present.
  init(progressToast: AppToastHandle?) {
    self.progressToast = progressToast
  }

  /// Message for a repeated shortcut press, or nil while the run is not slow yet.
  var repeatTriggerMessage: String? {
    isSlow && usesBuiltInEngine ? L10n.OCR.stillPreparing : nil
  }

  func start() {
    usesBuiltInEngine = OCRModelResolver().resolveStoredSelection().selection == .builtIn
    timer = Task { [weak self] in
      try? await Task.sleep(nanoseconds: UInt64(OCRDeliveryPolicy.slowThreshold * 1_000_000_000))
      guard !Task.isCancelled else { return }
      self?.announce()
    }
  }

  /// Recognition finished: stop waiting, but leave any toast for the result to replace.
  func stop() {
    timer?.cancel()
    timer = nil
  }

  /// Removes the slow toast unless another toast has already replaced it.
  func dismiss() {
    stop()
    if let ownToast {
      AppToastManager.shared.dismiss(ownToast)
      self.ownToast = nil
    }
  }

  private func announce() {
    isSlow = true
    DiagnosticLogger.shared.log(.info, .ocr, "OCR capture is slow", context: OCRDiagnostics.runtimeContext())
    let message = usesBuiltInEngine ? L10n.OCR.preparingModel : L10n.OCR.takingLonger
    if let progressToast {
      AppToastManager.shared.update(
        progressToast,
        message: message,
        style: .info,
        duration: nil,
        variant: .compact,
        iconMode: .spinner
      )
    } else {
      ownToast = AppToastManager.shared.show(
        message: message,
        style: .info,
        duration: nil,
        variant: .compact,
        iconMode: .spinner
      )
    }
  }
}
