//
//  ImmichCaptureFolder.swift
//  Snapzy
//
//  Every capture shared to Immich also lives in the export folder (the fork default is
//  ~/Pictures/Captures d'écran). A folder sync matches files to Immich assets by SHA-1,
//  so the bytes uploaded must be the bytes of the file in that folder: a file that is not
//  there yet (a temporary capture, a rendered annotation) is copied in first, unchanged.
//

import CryptoKit
import Foundation

enum ImmichCaptureFolder {
  /// The file to upload: `fileURL` itself when it already sits in `folder`, otherwise a
  /// byte-for-byte copy placed there. A same-named file with the same bytes is reused.
  static func fileInFolder(_ fileURL: URL, folder: URL, fileManager: FileManager = .default) throws -> URL {
    let source = fileURL.standardizedFileURL.resolvingSymlinksInPath()
    let directory = folder.standardizedFileURL.resolvingSymlinksInPath()
    if source.deletingLastPathComponent().path == directory.path {
      return fileURL
    }
    guard fileManager.fileExists(atPath: source.path) else {
      throw CloudError.fileNotFound(fileURL)
    }

    try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)

    let baseName = source.deletingPathExtension().lastPathComponent
    let ext = source.pathExtension
    var attempt = 1
    while true {
      let name = attempt == 1 ? baseName : "\(baseName)-\(attempt)"
      let candidate = directory.appendingPathComponent(ext.isEmpty ? name : "\(name).\(ext)")
      if !fileManager.fileExists(atPath: candidate.path) {
        try fileManager.copyItem(at: source, to: candidate)
        return candidate
      }
      if try sameContents(source, candidate) {
        return candidate
      }
      attempt += 1
    }
  }

  static func sameContents(_ lhs: URL, _ rhs: URL) throws -> Bool {
    let lhsSize = try lhs.resourceValues(forKeys: [.fileSizeKey]).fileSize
    let rhsSize = try rhs.resourceValues(forKeys: [.fileSizeKey]).fileSize
    guard lhsSize == rhsSize else { return false }
    let lhsData = try Data(contentsOf: lhs, options: .mappedIfSafe)
    let rhsData = try Data(contentsOf: rhs, options: .mappedIfSafe)
    return Insecure.SHA1.hash(data: lhsData) == Insecure.SHA1.hash(data: rhsData)
  }
}
