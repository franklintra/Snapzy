//
//  ImmichCloudProvider.swift
//  Snapzy
//
//  A self-hosted Immich server as a share target, CleanShot Cloud style: upload the
//  capture's exact bytes (archived, so it stays out of the photo timeline), put it in the
//  "Captures d'écran" album, create a public shared link, and build the Immich Public
//  Proxy URL `<public base>/share/<key>`. Deleting removes the link, then moves the asset
//  to Immich's trash.
//

import CryptoKit
import Foundation
import os.log

private let logger = Logger(subsystem: "Snapzy", category: "ImmichCloudProvider")

// MARK: - Defaults

/// Defaults shared by the provider, Settings, and the offline queue.
nonisolated enum ImmichDefaults {
  /// API root of Franklin's server over the tailnet.
  static let baseURL = "http://100.91.125.82:12283/api"
  /// Where Immich Public Proxy serves shared links (`server.externalDomain`).
  static let publicBaseURL = "https://share.tranie.org"
  static let albumName = "Captures d'écran"
  /// Marks uploads made by Snapzy (ignored by Immich 3.4, kept for older servers).
  static let deviceID = "snapzy"
  /// Login-keychain item that holds the dedicated "snapzy-share" API key.
  static let externalKeychainService = "snapzy-immich"
  static let externalKeychainAccount = "api-key"

  /// The API root to call. Empty or invalid input falls back to the default; a trailing
  /// slash is dropped so paths can be appended.
  static func resolvedBaseURL(_ raw: String?) -> URL {
    resolvedURL(raw, fallback: baseURL)
  }

  /// The public origin that shared links are built on.
  static func resolvedPublicBaseURL(_ raw: String?) -> URL {
    resolvedURL(raw, fallback: publicBaseURL)
  }

  private static func resolvedURL(_ raw: String?, fallback: String) -> URL {
    var text = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    if text.isEmpty { text = fallback }
    while text.hasSuffix("/") { text.removeLast() }
    guard let url = URL(string: text), let scheme = url.scheme?.lowercased(),
      scheme == "http" || scheme == "https", url.host != nil
    else {
      return URL(string: fallback)!
    }
    return url
  }
}

// MARK: - Record Key

/// What an upload record must remember to delete an Immich share: the asset and its link.
/// Stored in `CloudUploadRecord.key` as `<assetID>/<sharedLinkID>`.
nonisolated struct ImmichObjectKey: Equatable {
  let assetID: String
  let sharedLinkID: String

  var rawValue: String { "\(assetID)/\(sharedLinkID)" }

  init(assetID: String, sharedLinkID: String) {
    self.assetID = assetID
    self.sharedLinkID = sharedLinkID
  }

  init?(rawValue: String) {
    let parts = rawValue.split(separator: "/", omittingEmptySubsequences: false)
    guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { return nil }
    assetID = String(parts[0])
    sharedLinkID = String(parts[1])
  }
}

// MARK: - Album Id Cache

/// Remembers the id of the "Captures d'écran" album so each upload skips the lookup.
struct ImmichAlbumIDCache {
  let load: () -> String?
  let save: (String?) -> Void

  static func userDefaults(_ defaults: UserDefaults = .standard) -> ImmichAlbumIDCache {
    ImmichAlbumIDCache(
      load: { defaults.string(forKey: PreferencesKeys.cloudImmichAlbumID) },
      save: { id in
        if let id {
          defaults.set(id, forKey: PreferencesKeys.cloudImmichAlbumID)
        } else {
          defaults.removeObject(forKey: PreferencesKeys.cloudImmichAlbumID)
        }
      }
    )
  }

  static func inMemory(_ initial: String? = nil) -> ImmichAlbumIDCache {
    let box = ImmichStringBox(initial)
    return ImmichAlbumIDCache(load: { box.value }, save: { box.value = $0 })
  }
}

private final class ImmichStringBox {
  var value: String?
  init(_ value: String?) { self.value = value }
}

// MARK: - Provider

final class ImmichCloudProvider: CloudProvider {
  let providerType: CloudProviderType = .immich

  private let apiKey: String
  private let baseURL: URL
  private let publicBaseURL: URL
  private let addToAlbum: Bool
  private let albumName: String
  private let albumIDCache: ImmichAlbumIDCache
  private let session: URLSessionProtocol

  init(
    apiKey: String,
    baseURL: URL = ImmichDefaults.resolvedBaseURL(nil),
    publicBaseURL: URL = ImmichDefaults.resolvedPublicBaseURL(nil),
    addToAlbum: Bool = true,
    albumName: String = ImmichDefaults.albumName,
    albumIDCache: ImmichAlbumIDCache = .userDefaults(),
    session: URLSessionProtocol = URLSession.shared
  ) {
    self.apiKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
    self.baseURL = baseURL
    self.publicBaseURL = publicBaseURL
    self.addToAlbum = addToAlbum
    self.albumName = albumName
    self.albumIDCache = albumIDCache
    self.session = session
  }

  // MARK: CloudProvider

  /// Immich keeps one asset per checksum, so `existingKey` is ignored: an unchanged file
  /// comes back as a duplicate of the same asset and gets a new link.
  func upload(
    fileURL: URL,
    contentType: String,
    expireTime: CloudExpireTime,
    existingKey: String?,
    progress: @escaping @Sendable (Double) -> Void
  ) async throws -> CloudUploadResult {
    try requireAPIKey()
    guard FileManager.default.fileExists(atPath: fileURL.path) else {
      throw CloudError.fileNotFound(fileURL)
    }

    // The exact bytes on disk: the folder sync matches files to assets by SHA-1.
    let fileData = try Data(contentsOf: fileURL)
    let attributes = (try? FileManager.default.attributesOfItem(atPath: fileURL.path)) ?? [:]
    let modifiedAt = (attributes[.modificationDate] as? Date) ?? Date()
    let createdAt = (attributes[.creationDate] as? Date) ?? modifiedAt

    let boundary = "SnapzyBoundary-\(UUID().uuidString)"
    let request = Self.makeUploadRequest(
      baseURL: baseURL,
      apiKey: apiKey,
      boundary: boundary,
      checksum: Self.sha1Hex(fileData)
    )
    let body = Self.makeUploadBody(
      fileData: fileData,
      fileName: fileURL.lastPathComponent,
      contentType: contentType,
      createdAt: createdAt,
      modifiedAt: modifiedAt,
      boundary: boundary
    )

    logger.info("Immich upload starting (\(fileData.count) bytes)")
    let (data, response) = try await sendUpload(request: request, body: body, progress: progress)
    let asset = try Self.parseUploadResponse(data: data, response: response)

    if asset.status == .duplicate {
      // A capture deleted from Snapzy sits in Immich's trash; a link to it would not open.
      await restoreFromTrash(assetID: asset.id)
    }
    if addToAlbum {
      await addToCapturesAlbum(assetID: asset.id)
    }

    // A file shared before keeps its link: Immich found the same checksum.
    var link: SharedLink?
    if asset.status == .duplicate {
      link = await existingLink(assetID: asset.id, expireTime: expireTime)
    }
    if link == nil {
      link = try await createSharedLink(assetID: asset.id, expireTime: expireTime)
    }
    guard let link else { throw CloudError.invalidResponse }
    progress(1)
    logger.info("Immich share created (\(asset.status.rawValue, privacy: .public))")

    return CloudUploadResult(
      publicURL: Self.publicShareURL(publicBaseURL: publicBaseURL, key: link.key),
      key: ImmichObjectKey(assetID: asset.id, sharedLinkID: link.id).rawValue,
      fileSize: Int64(fileData.count),
      uploadedAt: Date()
    )
  }

  /// A share URL needs the link's secret key, which the record key does not hold; the
  /// record keeps the URL returned at upload. This only points at the public origin.
  func generatePublicURL(for key: String) -> URL {
    publicBaseURL
  }

  /// Removes the shared link, then moves the asset to Immich's trash unless another
  /// link still shares it (a re-share of an unchanged file reuses the same asset).
  func delete(key: String) async throws {
    try requireAPIKey()
    guard let objectKey = ImmichObjectKey(rawValue: key) else {
      logger.error("Immich delete skipped; unrecognised key")
      return
    }

    let (linkData, linkResponse) = try await perform(
      Self.makeRequest(baseURL: baseURL, path: "shared-links/\(objectKey.sharedLinkID)", method: "DELETE", apiKey: apiKey)
    )
    if (linkResponse as? HTTPURLResponse)?.statusCode != 404 {
      try Self.checkStatus(data: linkData, response: linkResponse)
    }

    let (listData, listResponse) = try await perform(
      Self.makeRequest(baseURL: baseURL, path: "shared-links", method: "GET", apiKey: apiKey)
    )
    try Self.checkStatus(data: listData, response: listResponse)
    if Self.sharedLinks(in: listData, containAsset: objectKey.assetID) {
      logger.info("Immich asset kept; another shared link still uses it")
      return
    }

    let deleteRequest = try Self.makeJSONRequest(
      baseURL: baseURL,
      path: "assets",
      method: "DELETE",
      apiKey: apiKey,
      body: AssetBulkDeleteBody(ids: [objectKey.assetID], force: false)
    )
    let (data, response) = try await perform(deleteRequest)
    if (response as? HTTPURLResponse)?.statusCode != 404 {
      try Self.checkStatus(data: data, response: response)
    }
  }

  /// Links carry their own expiry (`expiresAt`); there is no bucket rule.
  func setExpiration(days: Int) async throws {}

  func removeExpiration() async throws {}

  /// Reads the key's own user: proves the server answers and the key is accepted.
  func validate() async throws {
    try requireAPIKey()
    let (data, response) = try await perform(
      Self.makeRequest(baseURL: baseURL, path: "users/me", method: "GET", apiKey: apiKey)
    )
    try Self.checkStatus(data: data, response: response)
  }

  // MARK: Steps

  private func requireAPIKey() throws {
    guard !apiKey.isEmpty else {
      throw CloudError.missingAPIKey(provider: providerType.displayName)
    }
  }

  private func createSharedLink(assetID: String, expireTime: CloudExpireTime) async throws -> SharedLink {
    let request = try Self.makeJSONRequest(
      baseURL: baseURL,
      path: "shared-links",
      method: "POST",
      apiKey: apiKey,
      body: Self.makeSharedLinkBody(assetID: assetID, expireTime: expireTime, now: Date())
    )
    let (data, response) = try await perform(request)
    return try Self.parseSharedLinkResponse(data: data, response: response)
  }

  /// A live single-asset link for `assetID` whose expiry matches the setting, if any.
  private func existingLink(assetID: String, expireTime: CloudExpireTime) async -> SharedLink? {
    do {
      let (data, response) = try await perform(
        Self.makeRequest(baseURL: baseURL, path: "shared-links", method: "GET", apiKey: apiKey)
      )
      try Self.checkStatus(data: data, response: response)
      return Self.reusableLink(in: data, assetID: assetID, expireTime: expireTime, now: Date())
    } catch {
      logger.error("Immich link lookup failed: \(error.localizedDescription, privacy: .public)")
      return nil
    }
  }

  private func restoreFromTrash(assetID: String) async {
    do {
      let request = try Self.makeJSONRequest(
        baseURL: baseURL,
        path: "trash/restore/assets",
        method: "POST",
        apiKey: apiKey,
        body: BulkIDsBody(ids: [assetID])
      )
      let (data, response) = try await perform(request)
      try Self.checkStatus(data: data, response: response)
    } catch {
      logger.error("Immich trash restore failed: \(error.localizedDescription, privacy: .public)")
    }
  }

  /// Best effort: a missing album never fails the share.
  private func addToCapturesAlbum(assetID: String) async {
    do {
      if let cachedID = albumIDCache.load() {
        if try await addAsset(assetID, toAlbum: cachedID) { return }
        // The album was deleted on the server; find or create it again.
        albumIDCache.save(nil)
      }
      if let existingID = try await findAlbumID() {
        albumIDCache.save(existingID)
        _ = try await addAsset(assetID, toAlbum: existingID)
        return
      }
      let createdID = try await createAlbum(withAsset: assetID)
      albumIDCache.save(createdID)
    } catch {
      logger.error("Immich album update failed: \(error.localizedDescription, privacy: .public)")
      DiagnosticLogger.shared.logError(.cloud, error, "Immich album update failed")
    }
  }

  /// False when the album no longer exists.
  private func addAsset(_ assetID: String, toAlbum albumID: String) async throws -> Bool {
    let request = try Self.makeJSONRequest(
      baseURL: baseURL,
      path: "albums/\(albumID)/assets",
      method: "PUT",
      apiKey: apiKey,
      body: BulkIDsBody(ids: [assetID])
    )
    let (data, response) = try await perform(request)
    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
    if status == 404 || status == 400 { return false }
    try Self.checkStatus(data: data, response: response)
    return true
  }

  private func findAlbumID() async throws -> String? {
    let (data, response) = try await perform(
      Self.makeRequest(baseURL: baseURL, path: "albums", method: "GET", apiKey: apiKey)
    )
    try Self.checkStatus(data: data, response: response)
    return Self.albumID(named: albumName, in: data)
  }

  private func createAlbum(withAsset assetID: String) async throws -> String {
    let request = try Self.makeJSONRequest(
      baseURL: baseURL,
      path: "albums",
      method: "POST",
      apiKey: apiKey,
      body: CreateAlbumBody(albumName: albumName, assetIds: [assetID])
    )
    let (data, response) = try await perform(request)
    try Self.checkStatus(data: data, response: response)
    guard let album = try? JSONDecoder().decode(AlbumSummary.self, from: data) else {
      throw CloudError.invalidResponse
    }
    return album.id
  }

  // MARK: Transport

  private func perform(_ request: URLRequest) async throws -> (Data, URLResponse) {
    do {
      return try await session.data(for: request)
    } catch let error as CloudError {
      throw error
    } catch {
      throw CloudError.networkError(error)
    }
  }

  /// A real URLSession reports upload progress through a delegate; a test session gets
  /// the body in the request.
  private func sendUpload(
    request: URLRequest,
    body: Data,
    progress: @escaping @Sendable (Double) -> Void
  ) async throws -> (Data, URLResponse) {
    guard session is URLSession else {
      var request = request
      request.httpBody = body
      return try await perform(request)
    }
    let taskBox = ImmichUploadTaskBox()
    return try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { continuation in
        let delegate = ImmichUploadDelegate(progress: progress) { result in
          continuation.resume(with: result)
        }
        let session = URLSession(configuration: .default, delegate: delegate, delegateQueue: nil)
        let task = session.uploadTask(with: request, from: body)
        taskBox.set(task)
        task.resume()
      }
    } onCancel: {
      taskBox.cancel()
    }
  }
}

// MARK: - Request Building

extension ImmichCloudProvider {
  struct BulkIDsBody: Encodable, Equatable {
    let ids: [String]
  }

  struct AssetBulkDeleteBody: Encodable, Equatable {
    let ids: [String]
    let force: Bool
  }

  struct CreateAlbumBody: Encodable, Equatable {
    let albumName: String
    let assetIds: [String]
  }

  struct SharedLinkBody: Encodable, Equatable {
    let type: String
    let assetIds: [String]
    let allowDownload: Bool
    let allowUpload: Bool
    let showMetadata: Bool
    let expiresAt: String?

    /// `expiresAt` is left out entirely for a permanent link.
    func encode(to encoder: Encoder) throws {
      var container = encoder.container(keyedBy: CodingKeys.self)
      try container.encode(type, forKey: .type)
      try container.encode(assetIds, forKey: .assetIds)
      try container.encode(allowDownload, forKey: .allowDownload)
      try container.encode(allowUpload, forKey: .allowUpload)
      try container.encode(showMetadata, forKey: .showMetadata)
      try container.encodeIfPresent(expiresAt, forKey: .expiresAt)
    }

    enum CodingKeys: String, CodingKey {
      case type, assetIds, allowDownload, allowUpload, showMetadata, expiresAt
    }
  }

  static func endpoint(baseURL: URL, path: String) -> URL {
    baseURL.appendingPathComponent(path)
  }

  static func makeRequest(baseURL: URL, path: String, method: String, apiKey: String) -> URLRequest {
    var request = URLRequest(url: endpoint(baseURL: baseURL, path: path))
    request.httpMethod = method
    request.timeoutInterval = 30
    request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    return request
  }

  static func makeJSONRequest<Body: Encodable>(
    baseURL: URL,
    path: String,
    method: String,
    apiKey: String,
    body: Body
  ) throws -> URLRequest {
    var request = makeRequest(baseURL: baseURL, path: path, method: method, apiKey: apiKey)
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try JSONEncoder().encode(body)
    return request
  }

  static func makeUploadRequest(baseURL: URL, apiKey: String, boundary: String, checksum: String) -> URLRequest {
    var request = makeRequest(baseURL: baseURL, path: "assets", method: "POST", apiKey: apiKey)
    request.timeoutInterval = 300
    request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
    // Lets the server answer "duplicate" before the bytes are sent.
    request.setValue(checksum, forHTTPHeaderField: "x-immich-checksum")
    return request
  }

  /// `POST /api/assets` as Immich 3.4 defines it (`AssetMediaCreateDto`), plus the
  /// pre-3.0 `deviceId`/`deviceAssetId` pair: 3.4.2 accepts and ignores them, older
  /// servers require them. `visibility: archive` keeps captures out of the photo timeline.
  static func makeUploadBody(
    fileData: Data,
    deviceID: String = ImmichDefaults.deviceID,
    fileName: String,
    contentType: String,
    createdAt: Date,
    modifiedAt: Date,
    boundary: String
  ) -> Data {
    let safeName = sanitizedFileName(fileName)
    let fields: [(String, String)] = [
      ("fileCreatedAt", iso8601(createdAt)),
      ("fileModifiedAt", iso8601(modifiedAt)),
      ("filename", safeName),
      ("visibility", "archive"),
      ("deviceId", deviceID),
      ("deviceAssetId", "\(safeName)-\(fileData.count)"),
    ]

    var body = Data()
    let lineBreak = "\r\n"
    for (name, value) in fields {
      body.appendString("--\(boundary)\(lineBreak)")
      body.appendString("Content-Disposition: form-data; name=\"\(name)\"\(lineBreak)\(lineBreak)")
      body.appendString("\(value)\(lineBreak)")
    }
    body.appendString("--\(boundary)\(lineBreak)")
    body.appendString("Content-Disposition: form-data; name=\"assetData\"; filename=\"\(safeName)\"\(lineBreak)")
    body.appendString("Content-Type: \(contentType)\(lineBreak)\(lineBreak)")
    body.append(fileData)
    body.appendString(lineBreak)
    body.appendString("--\(boundary)--\(lineBreak)")
    return body
  }

  static func makeSharedLinkBody(assetID: String, expireTime: CloudExpireTime, now: Date) -> SharedLinkBody {
    SharedLinkBody(
      type: "INDIVIDUAL",
      assetIds: [assetID],
      allowDownload: true,
      allowUpload: false,
      showMetadata: false,
      expiresAt: expireTime.seconds.map { iso8601(now.addingTimeInterval(TimeInterval($0))) }
    )
  }

  static func publicShareURL(publicBaseURL: URL, key: String) -> URL {
    publicBaseURL.appendingPathComponent("share").appendingPathComponent(key)
  }

  static func sha1Hex(_ data: Data) -> String {
    Insecure.SHA1.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }

  static func iso8601(_ date: Date) -> String {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    formatter.timeZone = TimeZone(identifier: "UTC")
    return formatter.string(from: date)
  }

  private static func sanitizedFileName(_ name: String) -> String {
    let cleaned = name
      .replacingOccurrences(of: "\"", with: "")
      .replacingOccurrences(of: "\r", with: "")
      .replacingOccurrences(of: "\n", with: "")
    return cleaned.isEmpty ? "capture" : cleaned
  }
}

// MARK: - Response Handling

extension ImmichCloudProvider {
  enum UploadStatus: String, Decodable {
    case created
    case duplicate
  }

  struct UploadedAsset: Decodable, Equatable {
    let id: String
    let status: UploadStatus
  }

  struct SharedLink: Decodable, Equatable {
    let id: String
    let key: String
  }

  struct AlbumSummary: Decodable {
    let id: String
    let albumName: String?
  }

  private struct SharedLinkAssets: Decodable {
    struct Asset: Decodable { let id: String }
    let assets: [Asset]?
  }

  private struct SharedLinkSummary: Decodable {
    struct Asset: Decodable { let id: String }
    let id: String
    let key: String
    let type: String?
    let expiresAt: String?
    let password: String?
    let assets: [Asset]?
  }

  /// Immich errors: `{"message": "..." | ["..."], "statusCode": 400}`.
  private struct ErrorBody: Decodable {
    let message: String?

    enum CodingKeys: String, CodingKey { case message }

    init(from decoder: Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      if let text = try? container.decode(String.self, forKey: .message) {
        message = text
      } else if let list = try? container.decode([String].self, forKey: .message) {
        message = list.joined(separator: "; ")
      } else {
        message = nil
      }
    }
  }

  /// Throws the Snapzy error that matches a non-2xx answer.
  static func checkStatus(data: Data, response: URLResponse) throws {
    guard let http = response as? HTTPURLResponse else {
      throw CloudError.invalidResponse
    }
    guard (200..<300).contains(http.statusCode) else {
      if http.statusCode == 401 || http.statusCode == 403 {
        throw CloudError.invalidCredentials
      }
      let message = (try? JSONDecoder().decode(ErrorBody.self, from: data))?.message
        ?? HTTPURLResponse.localizedString(forStatusCode: http.statusCode)
      throw CloudError.uploadFailed(statusCode: http.statusCode, message: message)
    }
  }

  /// 201 for a new asset, 200 with `status: duplicate` and the existing id otherwise.
  static func parseUploadResponse(data: Data, response: URLResponse) throws -> UploadedAsset {
    try checkStatus(data: data, response: response)
    guard let asset = try? JSONDecoder().decode(UploadedAsset.self, from: data), !asset.id.isEmpty else {
      throw CloudError.invalidResponse
    }
    return asset
  }

  static func parseSharedLinkResponse(data: Data, response: URLResponse) throws -> SharedLink {
    try checkStatus(data: data, response: response)
    guard let link = try? JSONDecoder().decode(SharedLink.self, from: data),
      !link.id.isEmpty, !link.key.isEmpty
    else {
      throw CloudError.invalidResponse
    }
    return link
  }

  /// Picks an existing link to reuse: one asset only, no password, not expired, and
  /// permanent exactly when the setting is permanent.
  static func reusableLink(in data: Data, assetID: String, expireTime: CloudExpireTime, now: Date) -> SharedLink? {
    guard let links = try? JSONDecoder().decode([SharedLinkSummary].self, from: data) else { return nil }
    let parser = ISO8601DateFormatter()
    parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return links.first { link in
      guard link.type == nil || link.type == "INDIVIDUAL",
        link.password == nil || link.password?.isEmpty == true,
        let assets = link.assets, assets.count == 1, assets[0].id == assetID
      else { return false }
      guard let expiry = link.expiresAt else { return expireTime.isPermanent }
      guard !expireTime.isPermanent, let date = parser.date(from: expiry) else { return false }
      return date > now.addingTimeInterval(3600)
    }.map { SharedLink(id: $0.id, key: $0.key) }
  }

  static func albumID(named name: String, in data: Data) -> String? {
    guard let albums = try? JSONDecoder().decode([AlbumSummary].self, from: data) else { return nil }
    return albums.first { $0.albumName == name }?.id
  }

  static func sharedLinks(in data: Data, containAsset assetID: String) -> Bool {
    guard let links = try? JSONDecoder().decode([SharedLinkAssets].self, from: data) else {
      // Unknown shape: keep the asset rather than risk deleting one still shared.
      return true
    }
    return links.contains { link in link.assets?.contains { $0.id == assetID } ?? false }
  }
}

// MARK: - Upload Plumbing

/// Holds the running upload so cancellation can reach it, even before the task starts.
private nonisolated final class ImmichUploadTaskBox: @unchecked Sendable {
  private let lock = NSLock()
  private var task: URLSessionTask?
  private var isCancelled = false

  func set(_ task: URLSessionTask) {
    let cancelNow = lock.withLock { () -> Bool in
      self.task = task
      return isCancelled
    }
    if cancelNow { task.cancel() }
  }

  func cancel() {
    let task = lock.withLock { () -> URLSessionTask? in
      isCancelled = true
      return self.task
    }
    task?.cancel()
  }
}

private nonisolated final class ImmichUploadDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
  private let progressHandler: @Sendable (Double) -> Void
  private let completion: (Result<(Data, URLResponse), Error>) -> Void
  private var responseData = Data()

  init(
    progress: @escaping @Sendable (Double) -> Void,
    completion: @escaping (Result<(Data, URLResponse), Error>) -> Void
  ) {
    self.progressHandler = progress
    self.completion = completion
    super.init()
  }

  func urlSession(
    _ session: URLSession,
    task: URLSessionTask,
    didSendBodyData bytesSent: Int64,
    totalBytesSent: Int64,
    totalBytesExpectedToSend: Int64
  ) {
    guard totalBytesExpectedToSend > 0 else { return }
    // The link is created after the bytes; keep 10 % for it.
    progressHandler(min(Double(totalBytesSent) / Double(totalBytesExpectedToSend), 1.0) * 0.9)
  }

  func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
    responseData.append(data)
  }

  func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
    if let error {
      completion(.failure(CloudError.networkError(error)))
    } else if let response = task.response {
      completion(.success((responseData, response)))
    } else {
      completion(.failure(CloudError.invalidResponse))
    }
    session.finishTasksAndInvalidate()
  }
}

private extension Data {
  mutating func appendString(_ string: String) {
    append(Data(string.utf8))
  }
}
