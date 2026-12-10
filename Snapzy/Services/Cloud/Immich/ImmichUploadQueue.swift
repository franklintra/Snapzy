//
//  ImmichUploadQueue.swift
//  Snapzy
//
//  Offline queue for Immich shares. When the server can't be reached, the share waits
//  here (persisted to disk, so it survives a quit), is retried when the network comes
//  back or after a backoff, and once it succeeds the link is copied and the user is told.
//  A cloud delete that failed waits here too: its Uploads record stays (marked as a
//  pending delete, with the error) until the link is really gone.
//

import AppKit
import Combine
import Foundation
import Network
import os.log

private let logger = Logger(subsystem: "Snapzy", category: "ImmichUploadQueue")

// MARK: - Job

nonisolated struct ImmichUploadJob: Codable, Identifiable, Equatable {
  let id: UUID
  /// The file in the capture folder; its bytes are what gets uploaded.
  let filePath: String
  let createdAt: Date
  var attempts: Int
  var nextAttemptAt: Date
  var lastError: String?
  /// True once a retry failed for a reason the network won't fix (file gone, key
  /// rejected). The job stays listed until the user retries or removes it.
  var isStalled: Bool
  /// Set on a pending delete: the cloud key to delete. Nil on a share.
  var deleteKey: String? = nil
  /// The Uploads record a pending delete removes once the cloud delete succeeds.
  var recordID: UUID? = nil

  var isDelete: Bool { deleteKey != nil }
  var fileURL: URL { URL(fileURLWithPath: filePath) }
  var fileName: String { fileURL.lastPathComponent }

  init(id: UUID = UUID(), fileURL: URL, createdAt: Date = Date(), lastError: String? = nil) {
    self.id = id
    self.filePath = fileURL.path
    self.createdAt = createdAt
    self.attempts = 0
    self.nextAttemptAt = createdAt
    self.lastError = lastError
    self.isStalled = false
  }

  /// A pending delete of an uploaded item. `filePath` only carries the name for display.
  init(id: UUID = UUID(), deleting record: CloudUploadRecord, createdAt: Date = Date(), lastError: String? = nil) {
    self.init(id: id, fileURL: URL(fileURLWithPath: record.fileName), createdAt: createdAt, lastError: lastError)
    self.deleteKey = record.key
    self.recordID = record.id
  }
}

// MARK: - Retry Policy

nonisolated enum ImmichUploadRetryPolicy {
  static let baseDelay: TimeInterval = 15
  static let maxDelay: TimeInterval = 15 * 60

  /// 15 s, 30 s, 1 min, 2 min … capped at 15 min.
  static func delay(afterAttempt attempt: Int) -> TimeInterval {
    let exponent = max(0, min(attempt - 1, 16))
    return min(baseDelay * pow(2, Double(exponent)), maxDelay)
  }

  /// True when the failure means "server unreachable", which a later retry can fix.
  static func isConnectivityError(_ error: Error) -> Bool {
    if let cloudError = error as? CloudError {
      switch cloudError {
      case .networkError(let underlying):
        return isConnectivityError(underlying)
      case .uploadFailed(let statusCode, _):
        // A reverse proxy in front of a stopped server.
        return [502, 503, 504].contains(statusCode)
      default:
        return false
      }
    }
    if let urlError = error as? URLError {
      switch urlError.code {
      case .notConnectedToInternet, .networkConnectionLost, .cannotConnectToHost,
        .cannotFindHost, .dnsLookupFailed, .timedOut, .internationalRoamingOff,
        .dataNotAllowed, .callIsActive, .resourceUnavailable:
        return true
      default:
        return false
      }
    }
    let nsError = error as NSError
    if nsError.domain == NSPOSIXErrorDomain {
      // ECONNREFUSED, ENETUNREACH, EHOSTUNREACH, ETIMEDOUT, ENETDOWN, EHOSTDOWN
      return [61, 51, 65, 60, 50, 64].contains(nsError.code)
    }
    return false
  }
}

// MARK: - Queue

@MainActor
final class ImmichUploadQueue: ObservableObject {
  static let shared = ImmichUploadQueue()

  @Published private(set) var jobs: [ImmichUploadJob] = []
  @Published private(set) var isProcessing = false

  /// Uploads one queued file without queueing it again. Replaced in tests.
  var uploader: (URL) async throws -> CloudUploadResult = { url in
    try await CloudManager.shared.upload(fileURL: url, queueWhenOffline: false)
  }
  /// Deletes one cloud object without queueing it again. Replaced in tests.
  var deleter: (String) async throws -> Void = { key in
    try await CloudManager.shared.deleteRemoteObject(key: key)
  }
  /// Called after a pending delete succeeds: drops the Uploads record. Replaced in tests.
  var onDeleted: (ImmichUploadJob) -> Void = { job in
    guard let recordID = job.recordID else { return }
    CloudManager.shared.finishPendingDelete(recordID: recordID)
  }
  /// Called after a queued share succeeds. Replaced in tests.
  var onCompleted: (ImmichUploadJob, CloudUploadResult) -> Void = { job, result in
    ImmichUploadQueue.announce(result: result, fileName: job.fileName)
  }
  var now: () -> Date = Date.init

  private let storeURL: URL
  private var monitor: NWPathMonitor?
  private var wakeTask: Task<Void, Never>?
  private var started = false

  nonisolated deinit {}

  init(storeURL: URL? = nil) {
    self.storeURL = storeURL ?? Self.defaultStoreURL
    jobs = Self.load(from: self.storeURL)
  }

  static var defaultStoreURL: URL {
    let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
    return appSupport
      .appendingPathComponent("Snapzy", isDirectory: true)
      .appendingPathComponent("immich-upload-queue.json")
  }

  /// Starts watching the network and retries what is due. Safe to call more than once.
  func start() {
    guard !started else { return }
    started = true

    let monitor = NWPathMonitor()
    monitor.pathUpdateHandler = Self.makePathHandler()
    monitor.start(queue: DispatchQueue(label: "com.snapzy.immich-queue.network"))
    self.monitor = monitor

    if !jobs.isEmpty {
      logger.info("Immich queue resumed with \(self.jobs.count) job(s)")
    }
    Task { await processDue() }
  }

  /// Built outside the main actor: NWPathMonitor calls it on its own queue.
  private nonisolated static func makePathHandler() -> @Sendable (NWPath) -> Void {
    { path in
      guard path.status == .satisfied else { return }
      Task { @MainActor in
        ImmichUploadQueue.shared.networkDidBecomeAvailable()
      }
    }
  }

  // MARK: Editing

  func enqueue(fileURL: URL, error: Error) {
    if let index = jobs.firstIndex(where: { $0.filePath == fileURL.path }) {
      // The same file shared twice while offline: one upload, one link.
      jobs[index].lastError = error.localizedDescription
      jobs[index].isStalled = false
    } else {
      var job = ImmichUploadJob(fileURL: fileURL, createdAt: now(), lastError: error.localizedDescription)
      job.attempts = 1
      job.nextAttemptAt = now().addingTimeInterval(ImmichUploadRetryPolicy.delay(afterAttempt: 1))
      jobs.append(job)
    }
    save()
    DiagnosticLogger.shared.log(
      .warning,
      .cloud,
      "Immich share queued; server unreachable",
      context: ["fileName": fileURL.lastPathComponent, "queued": "\(jobs.count)"]
    )
    scheduleWake()
  }

  /// Keeps a failed cloud delete until it succeeds. A connectivity failure retries on
  /// its own; any other failure waits for Retry, with the error shown.
  func enqueueDelete(record: CloudUploadRecord, error: Error) {
    let retriesAlone = ImmichUploadRetryPolicy.isConnectivityError(error)
    if let index = jobs.firstIndex(where: { $0.recordID == record.id }) {
      jobs[index].lastError = error.localizedDescription
      jobs[index].isStalled = !retriesAlone
    } else {
      var job = ImmichUploadJob(deleting: record, createdAt: now(), lastError: error.localizedDescription)
      job.attempts = 1
      job.nextAttemptAt = now().addingTimeInterval(ImmichUploadRetryPolicy.delay(afterAttempt: 1))
      job.isStalled = !retriesAlone
      jobs.append(job)
    }
    save()
    DiagnosticLogger.shared.log(
      .warning,
      .cloud,
      "Cloud delete pending; record kept",
      context: ["fileName": record.fileName, "retriesAlone": "\(retriesAlone)"]
    )
    scheduleWake()
  }

  /// The pending delete of an Uploads record, if any.
  func pendingDelete(recordID: UUID) -> ImmichUploadJob? {
    jobs.first { $0.recordID == recordID }
  }

  func retry(id: UUID) {
    guard let index = jobs.firstIndex(where: { $0.id == id }) else { return }
    jobs[index].isStalled = false
    jobs[index].nextAttemptAt = now()
    save()
    Task { await processDue() }
  }

  func retryAll() {
    for index in jobs.indices {
      jobs[index].isStalled = false
      jobs[index].nextAttemptAt = now()
    }
    save()
    Task { await processDue() }
  }

  func remove(id: UUID) {
    jobs.removeAll { $0.id == id }
    save()
    scheduleWake()
  }

  // MARK: Processing

  private func networkDidBecomeAvailable() {
    guard jobs.contains(where: { !$0.isStalled }) else { return }
    for index in jobs.indices where !jobs[index].isStalled {
      jobs[index].nextAttemptAt = min(jobs[index].nextAttemptAt, now())
    }
    Task { await processDue() }
  }

  /// Tries every due job, oldest first. Stops at the first connectivity failure, since
  /// the others would fail the same way, and pushes them all back together.
  func processDue() async {
    guard !isProcessing else { return }
    isProcessing = true
    defer {
      isProcessing = false
      scheduleWake()
    }

    let dueIDs = jobs
      .filter { !$0.isStalled && $0.nextAttemptAt <= now() }
      .sorted { $0.createdAt < $1.createdAt }
      .map(\.id)

    for id in dueIDs {
      guard let job = jobs.first(where: { $0.id == id }) else { continue }
      do {
        if let key = job.deleteKey {
          try await deleter(key)
          jobs.removeAll { $0.id == id }
          save()
          DiagnosticLogger.shared.log(.info, .cloud, "Pending cloud delete completed", context: ["fileName": job.fileName])
          onDeleted(job)
          continue
        }
        guard FileManager.default.fileExists(atPath: job.filePath) else {
          throw CloudError.fileNotFound(job.fileURL)
        }
        let result = try await uploader(job.fileURL)
        jobs.removeAll { $0.id == id }
        save()
        logger.info("Immich queued share sent")
        DiagnosticLogger.shared.log(.info, .cloud, "Immich queued share completed", context: ["fileName": job.fileName])
        onCompleted(job, result)
      } catch {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { continue }
        jobs[index].attempts += 1
        jobs[index].lastError = error.localizedDescription
        if ImmichUploadRetryPolicy.isConnectivityError(error) {
          let next = now().addingTimeInterval(ImmichUploadRetryPolicy.delay(afterAttempt: jobs[index].attempts))
          for other in jobs.indices where !jobs[other].isStalled {
            jobs[other].nextAttemptAt = max(jobs[other].nextAttemptAt, next)
          }
          save()
          return
        }
        jobs[index].isStalled = true
        save()
        DiagnosticLogger.shared.logError(
          .cloud,
          error,
          job.isDelete ? "Pending cloud delete stopped; needs the user" : "Immich queued share stopped; needs the user",
          context: ["fileName": job.fileName]
        )
      }
    }
  }

  private func scheduleWake() {
    wakeTask?.cancel()
    guard let next = jobs.filter({ !$0.isStalled }).map(\.nextAttemptAt).min() else {
      wakeTask = nil
      return
    }
    let delay = max(1, next.timeIntervalSince(now()))
    wakeTask = Task { [weak self] in
      try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
      guard !Task.isCancelled else { return }
      await self?.processDue()
    }
  }

  // MARK: Feedback

  /// Copies the link and says so, the same feedback as an immediate share.
  static func announce(result: CloudUploadResult, fileName: String) {
    ClipboardHelper.copyText(result.publicURL.absoluteString)
    SoundManager.play("Pop")
    Task {
      let delivered = await SystemNotificationService.shared.post(
        title: L10n.Immich.linkCopied,
        body: L10n.Immich.queuedShareSent(fileName)
      )
      if !delivered {
        AppToastManager.shared.show(message: L10n.Immich.linkCopied, style: .success)
      }
    }
  }

  // MARK: Persistence

  private func save() {
    do {
      try FileManager.default.createDirectory(
        at: storeURL.deletingLastPathComponent(),
        withIntermediateDirectories: true
      )
      let encoder = JSONEncoder()
      encoder.dateEncodingStrategy = .iso8601
      encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
      try encoder.encode(jobs).write(to: storeURL, options: .atomic)
    } catch {
      DiagnosticLogger.shared.logError(.cloud, error, "Immich queue save failed")
    }
  }

  static func load(from url: URL) -> [ImmichUploadJob] {
    guard let data = try? Data(contentsOf: url) else { return [] }
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return (try? decoder.decode([ImmichUploadJob].self, from: data)) ?? []
  }
}
