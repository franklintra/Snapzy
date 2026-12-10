//
//  ImmichCloudProviderTests.swift
//  SnapzyTests
//
//  Immich share provider, offline queue, and capture-folder tests. Every request goes to
//  MockURLSession; nothing reaches a server.
//

import Foundation
import XCTest
@testable import Snapzy

final class ImmichCloudProviderTests: XCTestCase {

  private let baseURL = URL(string: "http://immich.test:2283/api")!
  private let publicURL = URL(string: "https://share.example")!
  private let assetID = "11111111-1111-4111-8111-111111111111"
  private let otherAssetID = "22222222-2222-4222-8222-222222222222"
  private let linkID = "33333333-3333-4333-8333-333333333333"
  private let albumID = "44444444-4444-4444-8444-444444444444"
  private var tempDirectory: URL!

  override func setUpWithError() throws {
    tempDirectory = FileManager.default.temporaryDirectory
      .appendingPathComponent("ImmichCloudProviderTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
  }

  override func tearDownWithError() throws {
    try? FileManager.default.removeItem(at: tempDirectory)
  }

  // MARK: - Upload

  func testUpload_createsArchivedAssetAddsToCachedAlbumAndBuildsShareURL() async throws {
    let session = MockURLSession { [assetID, linkID] request in
      switch (request.httpMethod ?? "", request.url?.path ?? "") {
      case ("POST", "/api/assets"):
        return Self.json(201, #"{"id":"\#(assetID)","status":"created"}"#)
      case ("PUT", let path) where path.hasPrefix("/api/albums/"):
        return Self.json(200, #"[{"id":"\#(assetID)","success":true}]"#)
      case ("POST", "/api/shared-links"):
        return Self.json(201, #"{"id":"\#(linkID)","key":"AbC-dEf_123","type":"INDIVIDUAL"}"#)
      default:
        return Self.json(500, #"{"message":"unexpected"}"#)
      }
    }
    let file = try makeFile(named: "Capture 1.png", bytes: Data([1, 2, 3, 4]))

    let result = try await makeProvider(session: session, albumCache: .inMemory(albumID)).upload(
      fileURL: file,
      contentType: "image/png",
      expireTime: .permanent,
      existingKey: nil,
      progress: { _ in }
    )

    XCTAssertEqual(result.publicURL.absoluteString, "https://share.example/share/AbC-dEf_123")
    XCTAssertEqual(result.key, "\(assetID)/\(linkID)")
    XCTAssertEqual(result.fileSize, 4)

    let requests = session.requests
    XCTAssertEqual(requests.map { "\($0.httpMethod!) \($0.url!.path)" }, [
      "POST /api/assets",
      "PUT /api/albums/\(albumID)/assets",
      "POST /api/shared-links",
    ])

    let upload = requests[0]
    XCTAssertEqual(upload.value(forHTTPHeaderField: "x-api-key"), "test-key")
    XCTAssertEqual(upload.value(forHTTPHeaderField: "x-immich-checksum"), ImmichCloudProvider.sha1Hex(Data([1, 2, 3, 4])))
    XCTAssertTrue(upload.value(forHTTPHeaderField: "Content-Type")?.hasPrefix("multipart/form-data; boundary=") ?? false)
    let body = String(decoding: try XCTUnwrap(upload.httpBody), as: UTF8.self)
    XCTAssertTrue(body.contains("name=\"visibility\"\r\n\r\narchive\r\n"))
    XCTAssertTrue(body.contains("name=\"filename\"\r\n\r\nCapture 1.png\r\n"))
    XCTAssertTrue(body.contains("name=\"deviceId\"\r\n\r\nsnapzy\r\n"))
    XCTAssertTrue(body.contains("name=\"fileCreatedAt\""))
    XCTAssertTrue(body.contains("name=\"fileModifiedAt\""))
    XCTAssertTrue(body.contains("name=\"assetData\"; filename=\"Capture 1.png\"\r\nContent-Type: image/png"))

    let album = try JSONSerialization.jsonObject(with: try XCTUnwrap(requests[1].httpBody)) as? [String: Any]
    XCTAssertEqual(album?["ids"] as? [String], [assetID])

    let link = try JSONSerialization.jsonObject(with: try XCTUnwrap(requests[2].httpBody)) as? [String: Any]
    XCTAssertEqual(link?["type"] as? String, "INDIVIDUAL")
    XCTAssertEqual(link?["assetIds"] as? [String], [assetID])
    XCTAssertEqual(link?["allowDownload"] as? Bool, true)
    XCTAssertEqual(link?["allowUpload"] as? Bool, false)
    XCTAssertEqual(link?["showMetadata"] as? Bool, false)
    XCTAssertNil(link?["expiresAt"], "A permanent link sends no expiry")
  }

  func testUpload_duplicateRestoresFromTrashAndReusesExistingLink() async throws {
    let session = MockURLSession { [assetID, otherAssetID, linkID] request in
      switch (request.httpMethod ?? "", request.url?.path ?? "") {
      case ("POST", "/api/assets"):
        return Self.json(200, #"{"id":"\#(assetID)","status":"duplicate"}"#)
      case ("POST", "/api/trash/restore/assets"):
        return Self.json(200, #"{"count":0}"#)
      case ("GET", "/api/shared-links"):
        return Self.json(200, """
          [{"id":"other","key":"old","type":"INDIVIDUAL","expiresAt":null,"password":null,
            "assets":[{"id":"\(otherAssetID)"}]},
           {"id":"\(linkID)","key":"kept-key","type":"INDIVIDUAL","expiresAt":null,"password":null,
            "assets":[{"id":"\(assetID)"}]}]
          """)
      default:
        return Self.json(500, #"{"message":"unexpected"}"#)
      }
    }
    let file = try makeFile(named: "shot.png", bytes: Data([9]))

    let result = try await makeProvider(session: session, addToAlbum: false).upload(
      fileURL: file,
      contentType: "image/png",
      expireTime: .permanent,
      existingKey: nil,
      progress: { _ in }
    )

    XCTAssertEqual(result.publicURL.absoluteString, "https://share.example/share/kept-key")
    XCTAssertEqual(result.key, "\(assetID)/\(linkID)")
    XCTAssertEqual(session.requests.map { "\($0.httpMethod!) \($0.url!.path)" }, [
      "POST /api/assets",
      "POST /api/trash/restore/assets",
      "GET /api/shared-links",
    ])
  }

  func testUpload_findsAlbumByNameThenCachesItsID() async throws {
    let cache = ImmichAlbumIDCache.inMemory()
    let session = MockURLSession { [assetID, linkID, albumID] request in
      switch (request.httpMethod ?? "", request.url?.path ?? "") {
      case ("POST", "/api/assets"):
        return Self.json(201, #"{"id":"\#(assetID)","status":"created"}"#)
      case ("GET", "/api/albums"):
        return Self.json(200, #"[{"id":"x","albumName":"Other"},{"id":"\#(albumID)","albumName":"Captures d'écran"}]"#)
      case ("PUT", _):
        return Self.json(200, "[]")
      case ("POST", "/api/shared-links"):
        return Self.json(201, #"{"id":"\#(linkID)","key":"k"}"#)
      default:
        return Self.json(500, "{}")
      }
    }
    let file = try makeFile(named: "a.png", bytes: Data([1]))

    _ = try await makeProvider(session: session, albumCache: cache)
      .upload(fileURL: file, contentType: "image/png", expireTime: .day7, existingKey: nil, progress: { _ in })

    XCTAssertEqual(cache.load(), albumID)
    XCTAssertTrue(session.requests.contains { $0.url?.path == "/api/albums/\(albumID)/assets" })
    let link = session.requests.last { $0.url?.path == "/api/shared-links" }
    let body = try JSONSerialization.jsonObject(with: try XCTUnwrap(link?.httpBody)) as? [String: Any]
    XCTAssertNotNil(body?["expiresAt"] as? String, "A 7-day setting sends an expiry")
  }

  func testUpload_createsAlbumWhenMissing() async throws {
    let cache = ImmichAlbumIDCache.inMemory()
    let session = MockURLSession { [assetID, linkID, albumID] request in
      switch (request.httpMethod ?? "", request.url?.path ?? "") {
      case ("POST", "/api/assets"):
        return Self.json(201, #"{"id":"\#(assetID)","status":"created"}"#)
      case ("GET", "/api/albums"):
        return Self.json(200, "[]")
      case ("POST", "/api/albums"):
        return Self.json(201, #"{"id":"\#(albumID)","albumName":"Captures d'écran"}"#)
      case ("POST", "/api/shared-links"):
        return Self.json(201, #"{"id":"\#(linkID)","key":"k"}"#)
      default:
        return Self.json(500, "{}")
      }
    }
    let file = try makeFile(named: "a.png", bytes: Data([1]))

    _ = try await makeProvider(session: session, albumCache: cache)
      .upload(fileURL: file, contentType: "image/png", expireTime: .permanent, existingKey: nil, progress: { _ in })

    XCTAssertEqual(cache.load(), albumID)
    let create = session.requests.first { $0.httpMethod == "POST" && $0.url?.path == "/api/albums" }
    let body = try JSONSerialization.jsonObject(with: try XCTUnwrap(create?.httpBody)) as? [String: Any]
    XCTAssertEqual(body?["albumName"] as? String, "Captures d'écran")
    XCTAssertEqual(body?["assetIds"] as? [String], [assetID])
  }

  func testUpload_withoutAPIKeyFailsClearlyAndSendsNothing() async throws {
    let session = MockURLSession()
    let file = try makeFile(named: "a.png", bytes: Data([1]))
    let provider = ImmichCloudProvider(
      apiKey: "  ",
      baseURL: baseURL,
      publicBaseURL: publicURL,
      albumIDCache: .inMemory(),
      session: session
    )

    do {
      _ = try await provider.upload(fileURL: file, contentType: "image/png", expireTime: .permanent, existingKey: nil, progress: { _ in })
      XCTFail("Expected missingAPIKey")
    } catch CloudError.missingAPIKey {
    } catch {
      XCTFail("Unexpected error \(error)")
    }
    XCTAssertTrue(session.requests.isEmpty)
  }

  func testUpload_rejectedKeyMapsToInvalidCredentials() async throws {
    let session = MockURLSession { _ in Self.json(401, #"{"message":"Invalid API key","statusCode":401}"#) }
    let file = try makeFile(named: "a.png", bytes: Data([1]))

    do {
      _ = try await makeProvider(session: session)
        .upload(fileURL: file, contentType: "image/png", expireTime: .permanent, existingKey: nil, progress: { _ in })
      XCTFail("Expected invalidCredentials")
    } catch CloudError.invalidCredentials {
    } catch {
      XCTFail("Unexpected error \(error)")
    }
  }

  func testUpload_networkFailureIsWrappedAndCountsAsConnectivity() async throws {
    let session = MockURLSession { _ in throw URLError(.cannotConnectToHost) }
    let file = try makeFile(named: "a.png", bytes: Data([1]))

    do {
      _ = try await makeProvider(session: session)
        .upload(fileURL: file, contentType: "image/png", expireTime: .permanent, existingKey: nil, progress: { _ in })
      XCTFail("Expected a network error")
    } catch {
      XCTAssertTrue(ImmichUploadRetryPolicy.isConnectivityError(error))
    }
  }

  // MARK: - Delete

  func testDelete_removesLinkThenTrashesUnsharedAsset() async throws {
    let session = MockURLSession { request in
      switch (request.httpMethod ?? "", request.url?.path ?? "") {
      case ("DELETE", _): return Self.json(204, "")
      case ("GET", "/api/shared-links"): return Self.json(200, "[]")
      default: return Self.json(500, "{}")
      }
    }

    try await makeProvider(session: session).delete(key: "\(assetID)/\(linkID)")

    XCTAssertEqual(session.requests.map { "\($0.httpMethod!) \($0.url!.path)" }, [
      "DELETE /api/shared-links/\(linkID)",
      "GET /api/shared-links",
      "DELETE /api/assets",
    ])
    let body = try JSONSerialization.jsonObject(with: try XCTUnwrap(session.requests[2].httpBody)) as? [String: Any]
    XCTAssertEqual(body?["ids"] as? [String], [assetID])
    XCTAssertEqual(body?["force"] as? Bool, false, "The asset goes to Immich's trash")
  }

  func testDelete_keepsAssetStillSharedByAnotherLink() async throws {
    let session = MockURLSession { [assetID] request in
      switch (request.httpMethod ?? "", request.url?.path ?? "") {
      case ("DELETE", _): return Self.json(404, #"{"message":"Not found"}"#)
      case ("GET", "/api/shared-links"): return Self.json(200, #"[{"id":"x","key":"y","assets":[{"id":"\#(assetID)"}]}]"#)
      default: return Self.json(500, "{}")
      }
    }

    try await makeProvider(session: session).delete(key: "\(assetID)/\(linkID)")

    XCTAssertFalse(session.requests.contains { $0.url?.path == "/api/assets" })
  }

  // MARK: - Helpers Under Test

  func testObjectKeyRoundTrip() {
    let key = ImmichObjectKey(assetID: "a", sharedLinkID: "b")
    XCTAssertEqual(key.rawValue, "a/b")
    XCTAssertEqual(ImmichObjectKey(rawValue: "a/b"), key)
    XCTAssertNil(ImmichObjectKey(rawValue: "snapzy/2026/shot.png"))
    XCTAssertNil(ImmichObjectKey(rawValue: "a/"))
  }

  func testResolvedURLsFallBackToDefaultsAndDropTrailingSlash() {
    XCTAssertEqual(ImmichDefaults.resolvedBaseURL(nil).absoluteString, ImmichDefaults.baseURL)
    XCTAssertEqual(ImmichDefaults.resolvedBaseURL("  ").absoluteString, ImmichDefaults.baseURL)
    XCTAssertEqual(ImmichDefaults.resolvedBaseURL("ftp://x").absoluteString, ImmichDefaults.baseURL)
    XCTAssertEqual(ImmichDefaults.resolvedBaseURL("https://photos.example/api/").absoluteString, "https://photos.example/api")
    XCTAssertEqual(ImmichDefaults.resolvedPublicBaseURL("https://s.example//").absoluteString, "https://s.example")
  }

  func testReusableLinkMatchesExpirySetting() throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let future = ImmichCloudProvider.iso8601(now.addingTimeInterval(86_400 * 5))
    let past = ImmichCloudProvider.iso8601(now.addingTimeInterval(-60))
    let data = Data("""
      [{"id":"p","key":"permanent","type":"INDIVIDUAL","expiresAt":null,"password":null,"assets":[{"id":"\(assetID)"}]},
       {"id":"f","key":"future","type":"INDIVIDUAL","expiresAt":"\(future)","password":null,"assets":[{"id":"\(assetID)"}]},
       {"id":"x","key":"expired","type":"INDIVIDUAL","expiresAt":"\(past)","password":null,"assets":[{"id":"\(otherAssetID)"}]},
       {"id":"m","key":"multi","type":"INDIVIDUAL","expiresAt":null,"password":null,"assets":[{"id":"\(otherAssetID)"},{"id":"\(assetID)"}]}]
      """.utf8)

    XCTAssertEqual(ImmichCloudProvider.reusableLink(in: data, assetID: assetID, expireTime: .permanent, now: now)?.key, "permanent")
    XCTAssertEqual(ImmichCloudProvider.reusableLink(in: data, assetID: assetID, expireTime: .day7, now: now)?.key, "future")
    XCTAssertNil(ImmichCloudProvider.reusableLink(in: data, assetID: otherAssetID, expireTime: .day7, now: now))
    XCTAssertNil(ImmichCloudProvider.reusableLink(in: data, assetID: otherAssetID, expireTime: .permanent, now: now))
  }

  func testRetryPolicyBacksOffAndClassifiesErrors() {
    XCTAssertEqual(ImmichUploadRetryPolicy.delay(afterAttempt: 1), 15)
    XCTAssertEqual(ImmichUploadRetryPolicy.delay(afterAttempt: 2), 30)
    XCTAssertEqual(ImmichUploadRetryPolicy.delay(afterAttempt: 4), 120)
    XCTAssertEqual(ImmichUploadRetryPolicy.delay(afterAttempt: 40), 900)

    XCTAssertTrue(ImmichUploadRetryPolicy.isConnectivityError(URLError(.notConnectedToInternet)))
    XCTAssertTrue(ImmichUploadRetryPolicy.isConnectivityError(CloudError.networkError(URLError(.timedOut))))
    XCTAssertTrue(ImmichUploadRetryPolicy.isConnectivityError(CloudError.uploadFailed(statusCode: 502, message: "Bad Gateway")))
    XCTAssertFalse(ImmichUploadRetryPolicy.isConnectivityError(CloudError.uploadFailed(statusCode: 400, message: "bad")))
    XCTAssertFalse(ImmichUploadRetryPolicy.isConnectivityError(CloudError.invalidCredentials))
    XCTAssertFalse(ImmichUploadRetryPolicy.isConnectivityError(CloudError.missingAPIKey(provider: "Immich")))
  }

  // MARK: - Offline Queue

  func testQueue_persistsAcrossInstancesAndCompletesWhenServerAnswers() async throws {
    let store = tempDirectory.appendingPathComponent("queue.json")
    let file = try makeFile(named: "queued.png", bytes: Data([7]))
    let queue = ImmichUploadQueue(storeURL: store)
    queue.enqueue(fileURL: file, error: URLError(.cannotConnectToHost))
    XCTAssertEqual(queue.jobs.count, 1)
    queue.enqueue(fileURL: file, error: URLError(.cannotConnectToHost))
    XCTAssertEqual(queue.jobs.count, 1, "The same file is queued once")

    let relaunched = ImmichUploadQueue(storeURL: store)
    XCTAssertEqual(relaunched.jobs.map(\.filePath), [file.path])

    var completed: [String] = []
    relaunched.uploader = { url in
      CloudUploadResult(publicURL: URL(string: "https://share.example/share/k")!, key: "a/b", fileSize: 1, uploadedAt: Date())
    }
    relaunched.onCompleted = { job, result in completed.append("\(job.fileName) \(result.publicURL.absoluteString)") }
    relaunched.retryAll()
    await relaunched.processDue()

    XCTAssertEqual(completed, ["queued.png https://share.example/share/k"])
    XCTAssertTrue(relaunched.jobs.isEmpty)
    XCTAssertTrue(ImmichUploadQueue.load(from: store).isEmpty)
  }

  func testQueue_connectivityFailureBacksOffAndOtherFailuresStall() async throws {
    let store = tempDirectory.appendingPathComponent("queue.json")
    let file = try makeFile(named: "q.png", bytes: Data([7]))
    let clock = Date(timeIntervalSince1970: 1_800_000_000)
    let queue = ImmichUploadQueue(storeURL: store)
    queue.now = { clock }
    queue.enqueue(fileURL: file, error: URLError(.cannotConnectToHost))
    queue.uploader = { _ in throw CloudError.networkError(URLError(.timedOut)) }

    queue.retry(id: queue.jobs[0].id)
    await queue.processDue()
    XCTAssertEqual(queue.jobs.count, 1)
    XCTAssertFalse(queue.jobs[0].isStalled)
    XCTAssertGreaterThan(queue.jobs[0].nextAttemptAt, clock)

    queue.uploader = { _ in throw CloudError.invalidCredentials }
    queue.retry(id: queue.jobs[0].id)
    await queue.processDue()
    XCTAssertTrue(queue.jobs[0].isStalled)
    XCTAssertNotNil(queue.jobs[0].lastError)
  }

  // MARK: - Capture Folder

  func testCaptureFolder_keepsFileInFolderAndCopiesOthersByteForByte() throws {
    let folder = tempDirectory.appendingPathComponent("Captures d'écran", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let inside = folder.appendingPathComponent("in.png")
    try Data([1]).write(to: inside)
    XCTAssertEqual(try ImmichCaptureFolder.fileInFolder(inside, folder: folder), inside)

    let outside = try makeFile(named: "render.png", bytes: Data([5, 6, 7]))
    let copied = try ImmichCaptureFolder.fileInFolder(outside, folder: folder)
    XCTAssertEqual(copied.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath().path,
                   folder.standardizedFileURL.resolvingSymlinksInPath().path)
    XCTAssertEqual(try Data(contentsOf: copied), Data([5, 6, 7]))

    // Same name, same bytes: reused. Same name, other bytes: a new "-2" file.
    XCTAssertEqual(try ImmichCaptureFolder.fileInFolder(outside, folder: folder).lastPathComponent, "render.png")
    try Data([8]).write(to: outside)
    XCTAssertEqual(try ImmichCaptureFolder.fileInFolder(outside, folder: folder).lastPathComponent, "render-2.png")
  }

  // MARK: - Default Provider

  func testImmichBecomesDefaultOnceWhenNothingIsConfigured() throws {
    let suite = "ImmichDefaultTests-\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    CloudManager.applyImmichDefaultIfNeeded(defaults)
    XCTAssertEqual(defaults.string(forKey: PreferencesKeys.cloudProviderType), "immich")
    XCTAssertTrue(defaults.bool(forKey: PreferencesKeys.cloudConfigured))
    XCTAssertEqual(defaults.string(forKey: PreferencesKeys.cloudEndpoint), ImmichDefaults.baseURL)
    XCTAssertEqual(defaults.string(forKey: PreferencesKeys.cloudCustomDomain), ImmichDefaults.publicBaseURL)
    XCTAssertEqual(defaults.string(forKey: PreferencesKeys.cloudExpireTime), "permanent")

    // After a reset, the user's choice stands.
    defaults.set(false, forKey: PreferencesKeys.cloudConfigured)
    defaults.removeObject(forKey: PreferencesKeys.cloudProviderType)
    CloudManager.applyImmichDefaultIfNeeded(defaults)
    XCTAssertNil(defaults.string(forKey: PreferencesKeys.cloudProviderType))
  }

  func testExistingConfigurationIsNotReplaced() throws {
    let suite = "ImmichDefaultTests-\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.set(true, forKey: PreferencesKeys.cloudConfigured)
    defaults.set("aws_s3", forKey: PreferencesKeys.cloudProviderType)

    CloudManager.applyImmichDefaultIfNeeded(defaults)
    XCTAssertEqual(defaults.string(forKey: PreferencesKeys.cloudProviderType), "aws_s3")
  }

  // MARK: - Fixtures

  private func makeProvider(
    session: MockURLSession,
    addToAlbum: Bool = true,
    albumCache: ImmichAlbumIDCache = .inMemory()
  ) -> ImmichCloudProvider {
    ImmichCloudProvider(
      apiKey: "test-key",
      baseURL: baseURL,
      publicBaseURL: publicURL,
      addToAlbum: addToAlbum,
      albumIDCache: albumCache,
      session: session
    )
  }

  private func makeFile(named name: String, bytes: Data) throws -> URL {
    let url = tempDirectory.appendingPathComponent(name)
    try bytes.write(to: url)
    return url
  }

  private nonisolated static func json(_ status: Int, _ body: String) -> (Data, URLResponse) {
    MockURLSession.makeResponse(statusCode: status, data: Data(body.utf8), url: URL(string: "http://immich.test")!)
  }
}
