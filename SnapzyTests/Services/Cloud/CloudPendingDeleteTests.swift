//
//  CloudPendingDeleteTests.swift
//  SnapzyTests
//
//  A cloud delete that fails must keep its Uploads record (the link may still be live),
//  wait in the offline queue, and drop the record only once the delete succeeds.
//

import Foundation
import XCTest
@testable import Snapzy

@MainActor
final class CloudPendingDeleteTests: XCTestCase {
  private var storeURL: URL!

  override func setUp() async throws {
    storeURL = FileManager.default.temporaryDirectory
      .appendingPathComponent("pending-delete-\(UUID().uuidString).json")
  }

  override func tearDown() async throws {
    try? FileManager.default.removeItem(at: storeURL)
  }

  private func record(_ name: String, provider: CloudProviderType = .immich) -> CloudUploadRecord {
    CloudUploadRecord(
      id: UUID(),
      fileName: name,
      publicURL: URL(string: "https://share.example.org/share/\(name)")!,
      key: "key-\(name)",
      fileSize: 79,
      uploadedAt: Date(),
      providerType: provider,
      expireTime: .permanent,
      contentType: "image/png"
    )
  }

  func testBulkDeleteKeepsRecordsWhoseDeleteFailed() async {
    let gone = record("gone.png")
    let failing = record("failing.png")
    let noAPI = record("imgbb.png", provider: .imgbb)

    let outcome = await CloudBulkDelete.run(records: [gone, failing, noAPI]) { record in
      if record.id == failing.id { throw URLError(.networkConnectionLost) }
    }

    XCTAssertEqual(outcome.removed.map(\.id), [gone.id, noAPI.id])
    XCTAssertEqual(outcome.failed.map(\.record.id), [failing.id])
  }

  func testFailedDeleteWaitsAndRetriesUntilTheLinkIsGone() async {
    var clock = Date(timeIntervalSince1970: 1_000_000)
    let queue = ImmichUploadQueue(storeURL: storeURL)
    queue.now = { clock }
    var serverReachable = false
    var deletedKeys: [String] = []
    var droppedRecords: [UUID] = []
    queue.deleter = { key in
      guard serverReachable else { throw CloudError.networkError(URLError(.networkConnectionLost)) }
      deletedKeys.append(key)
    }
    queue.onDeleted = { job in droppedRecords.append(job.recordID!) }

    let item = record("e2e.png")
    queue.enqueueDelete(record: item, error: CloudError.networkError(URLError(.networkConnectionLost)))

    let pending = queue.pendingDelete(recordID: item.id)
    XCTAssertNotNil(pending)
    XCTAssertEqual(pending?.deleteKey, item.key)
    XCTAssertEqual(pending?.isStalled, false, "a connectivity failure retries on its own")
    XCTAssertNotNil(pending?.lastError, "the error is kept for the Uploads window")

    // Survives a quit.
    XCTAssertEqual(ImmichUploadQueue.load(from: storeURL).first?.recordID, item.id)

    // Still offline when the retry is due: nothing is dropped.
    clock = clock.addingTimeInterval(ImmichUploadRetryPolicy.delay(afterAttempt: 1) + 1)
    await queue.processDue()
    XCTAssertTrue(droppedRecords.isEmpty)
    XCTAssertNotNil(queue.pendingDelete(recordID: item.id))

    // Back online: the link is deleted, then the record goes.
    serverReachable = true
    clock = clock.addingTimeInterval(ImmichUploadRetryPolicy.maxDelay + 1)
    await queue.processDue()
    XCTAssertEqual(deletedKeys, [item.key])
    XCTAssertEqual(droppedRecords, [item.id])
    XCTAssertNil(queue.pendingDelete(recordID: item.id))
  }

  func testOtherFailuresWaitForTheUserWithTheError() async {
    let queue = ImmichUploadQueue(storeURL: storeURL)
    var droppedRecords: [UUID] = []
    queue.deleter = { _ in XCTFail("a stalled delete must not run on its own") }
    queue.onDeleted = { job in droppedRecords.append(job.recordID!) }

    let item = record("denied.png")
    queue.enqueueDelete(record: item, error: CloudError.uploadFailed(statusCode: 401, message: "Unauthorized"))
    await queue.processDue()

    XCTAssertEqual(queue.pendingDelete(recordID: item.id)?.isStalled, true)
    XCTAssertTrue(droppedRecords.isEmpty)
  }

  func testOldQueueFilesStillLoad() throws {
    let json = #"[{"id":"7C9E6679-7425-40DE-944B-E07FC1F90AE7","filePath":"/tmp/a.png","createdAt":"2026-12-10T10:00:00Z","attempts":1,"nextAttemptAt":"2026-12-10T10:00:15Z","isStalled":false}]"#
    try Data(json.utf8).write(to: storeURL)
    let jobs = ImmichUploadQueue.load(from: storeURL)
    XCTAssertEqual(jobs.count, 1)
    XCTAssertFalse(jobs[0].isDelete)
  }
}
