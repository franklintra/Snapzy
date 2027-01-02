//
//  SoundManager.swift
//  Snapzy
//
//  Centralized sound playback gated by the user's "Play Sounds" preference
//

import AVFoundation
import Foundation

/// Gates all sound playback on the `playSounds` user preference.
enum SoundManager {
  private static let fallbackScreenshotSoundName = "Glass"
  private static let player = SystemSoundPlayer()

  private static var soundsEnabled: Bool {
    UserDefaults.standard.object(forKey: PreferencesKeys.playSounds) as? Bool ?? true
  }

  /// Play a named system sound only if the user hasn't disabled sounds.
  /// - Parameter name: System sound name (e.g. "Glass", "Pop", "Funk")
  static func play(_ name: String) {
    guard soundsEnabled else { return }
    player.play(named: name)
  }

  /// Play the closest available native macOS screenshot sound.
  static func playScreenshotCapture() {
    guard soundsEnabled else { return }
    player.playScreenshotCapture(fallbackName: fallbackScreenshotSoundName)
  }
}

/// Plays short sounds on its own serial queue. Starting CoreAudio blocks the calling thread,
/// for up to 100 ms on a busy Mac, and the capture sound starts just before the clipboard copy
/// and the Quick Access card need the main thread.
///
/// Players are touched only on `queue`, which is why the type opts out of the target's default
/// main-actor isolation.
nonisolated final class SystemSoundPlayer: @unchecked Sendable {
  private nonisolated struct Voice {
    /// `nil` for the capture sound, which may overlap itself.
    let name: String?
    let player: AVAudioPlayer
  }

  static let screenshotSoundURLs = [
    // Current macOS native screenshot sound.
    "Screen Capture.aif",
    // Legacy fallback present on older systems.
    "Shutter.aif",
    "Grab.aif",
  ].map {
    URL(fileURLWithPath: "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/")
      .appendingPathComponent($0)
  }

  private let queue = DispatchQueue(label: "com.snapzy.system-sounds", qos: .userInitiated)
  private let startOverride: (@Sendable (URL) -> Bool)?
  private var voices: [Voice] = []
  private var namedSoundURLs: [String: URL] = [:]

  /// - Parameter start: replaces audio playback and returns whether the sound started (tests).
  init(start: (@Sendable (URL) -> Bool)? = nil) {
    startOverride = start
  }

  /// A named sound that is still playing is not started again, like `NSSound(named:)`.
  func play(named name: String) {
    queue.async { [self] in
      startNamed(name)
    }
  }

  func playScreenshotCapture(fallbackName: String) {
    queue.async { [self] in
      if let url = Self.screenshotSoundURLs.first(where: { FileManager.default.fileExists(atPath: $0.path) }),
         start(url, name: nil) {
        return
      }
      startNamed(fallbackName)
    }
  }

  /// The file `NSSound(named:)` would use: the app bundle, then the Sounds folders from the
  /// user's to the system's.
  static func soundURL(
    named name: String,
    in directories: [URL] = SystemSoundPlayer.soundDirectories()
  ) -> URL? {
    let extensions = ["aiff", "aif", "aifc", "wav", "caf", "m4a", "mp3", "au", "snd"]
    for directory in directories {
      for fileExtension in extensions {
        let url = directory.appendingPathComponent("\(name).\(fileExtension)")
        if FileManager.default.fileExists(atPath: url.path) { return url }
      }
    }
    return nil
  }

  static func soundDirectories() -> [URL] {
    let libraries = [NSHomeDirectory() + "/Library", "/Library", "/Network/Library", "/System/Library"]
    return [Bundle.main.resourceURL].compactMap { $0 }
      + libraries.map { URL(fileURLWithPath: $0).appendingPathComponent("Sounds") }
  }

  // MARK: - On `queue`

  private func startNamed(_ name: String) {
    guard !voices.contains(where: { $0.name == name && $0.player.isPlaying }),
          let url = namedSoundURLs[name] ?? Self.soundURL(named: name) else { return }
    namedSoundURLs[name] = url
    _ = start(url, name: name)
  }

  private func start(_ url: URL, name: String?) -> Bool {
    if let startOverride { return startOverride(url) }

    voices.removeAll { !$0.player.isPlaying }
    guard let player = try? AVAudioPlayer(contentsOf: url), player.play() else { return false }
    voices.append(Voice(name: name, player: player))
    // A player must live until its sound ends, and not longer: it holds an audio queue.
    queue.asyncAfter(deadline: .now() + player.duration + 1) { [self] in
      voices.removeAll { !$0.player.isPlaying }
    }
    return true
  }
}
