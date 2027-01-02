//
//  BackgroundFileWriter.swift
//  Snapzy
//
//  Writes edited capture files off the main thread, in order.
//

import Foundation

/// Runs slow file writes (encode, then replace the file) one at a time on a background queue.
///
/// Until such a write lands, the file still holds the pixels from before the edit, for instance
/// from before a redaction. So nothing in the app may read, move or delete a capture file in the
/// meantime: `SandboxFileAccessManager.beginAccessingURL` calls `waitForPendingWrites()`, and the
/// app waits before it quits. The main thread therefore only blocks when it needs the file.
@MainActor
final class BackgroundFileWriter {
  static let shared = BackgroundFileWriter()

  private nonisolated final class PendingWrite: @unchecked Sendable {
    let completion: @MainActor (Bool) -> Void
    /// Set on the writer queue; read on main only after the write is done.
    var didWrite = false

    init(completion: @escaping @MainActor (Bool) -> Void) {
      self.completion = completion
    }
  }

  private let queue = DispatchQueue(label: "com.trongduong.snapzy.background-file-writer", qos: .userInitiated)
  private var pendingWrites: [PendingWrite] = []

  init() {}

  /// Explicit and nonisolated for the same reason as in `SandboxFileAccessManager`.
  nonisolated deinit {}

  /// - Parameters:
  ///   - write: runs on the background queue, and returns whether the file was written. It must
  ///     never wait for the main thread, which may be waiting for it.
  ///   - completion: runs on main, in the order of the writes.
  func enqueue(
    write: @escaping @Sendable () -> Bool,
    completion: @escaping @MainActor (Bool) -> Void
  ) {
    let pendingWrite = PendingWrite(completion: completion)
    pendingWrites.append(pendingWrite)
    queue.async {
      pendingWrite.didWrite = write()
      DispatchQueue.main.async {
        MainActor.assumeIsolated {
          self.complete(pendingWrite)
        }
      }
    }
  }

  /// Blocks until every file enqueued so far is on disk. Completions still run later.
  func waitForPendingWrites() {
    guard !pendingWrites.isEmpty else { return }
    queue.sync {}
  }

  /// Blocks like `waitForPendingWrites()` and runs the completions now. For app termination.
  func finishPendingWrites() {
    waitForPendingWrites()
    for pendingWrite in pendingWrites {
      complete(pendingWrite)
    }
  }

  private func complete(_ pendingWrite: PendingWrite) {
    guard let index = pendingWrites.firstIndex(where: { $0 === pendingWrite }) else { return }
    pendingWrites.remove(at: index)
    pendingWrite.completion(pendingWrite.didWrite)
  }
}
