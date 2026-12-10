//
//  DeepLinkSender.swift
//  Snapzy
//
//  Who sent a snapzy:// URL, and whether a link that uploads files may run
//  without asking. Snapzy is not sandboxed, so any web page (after the
//  browser's "Open Snapzy?" prompt) or any app can send snapzy://share with a
//  path in the home folder. Only OpenYoink, checked by code signature, shares
//  without a prompt; every other sender gets a confirmation that lists the
//  files first.
//

import AppKit
import Foundation
import Security

/// The app that sent a deep link, as far as its code signature proves.
enum DeepLinkSender: Equatable {
  /// OpenYoink, signed by Franklin's team (`openYoinkRequirement`).
  case openYoink
  /// Any other sender, or one whose signature could not be checked.
  /// `appName` is for the confirmation text only, never for trust.
  case other(appName: String?)

  static let openYoinkBundleID = "com.franklintra.openyoink"
  static let teamID = "PR275K8GK8"

  /// Code requirement OpenYoink must satisfy: its identifier, signed with an
  /// Apple-issued certificate of Franklin's team.
  static let openYoinkRequirement =
    "identifier \"\(openYoinkBundleID)\" and anchor apple generic"
    + " and certificate leaf[subject.OU] = \"\(teamID)\""

  /// Checks the sender of an incoming Apple Event by its audit token.
  static func from(appleEvent event: NSAppleEventDescriptor?) -> DeepLinkSender {
    // keySenderAuditTokenAttr ('tokn'): the sender's audit_token_t.
    let auditKeyword = AEKeyword(0x746F_6B6E)
    guard let tokenData = event?.attributeDescriptor(forKeyword: auditKeyword)?.data,
          tokenData.count == MemoryLayout<audit_token_t>.size else {
      return .other(appName: nil)
    }
    let appName = runningAppName(auditToken: tokenData)
    guard let code = guestCode(auditToken: tokenData) else {
      return .other(appName: appName)
    }
    return satisfies(code, requirement: openYoinkRequirement) ? .openYoink : .other(appName: appName)
  }

  /// Signing identifier of the sender, for the diagnostic log only.
  static func signingIdentifier(appleEvent event: NSAppleEventDescriptor?) -> String? {
    let auditKeyword = AEKeyword(0x746F_6B6E)
    guard let tokenData = event?.attributeDescriptor(forKeyword: auditKeyword)?.data,
          let code = guestCode(auditToken: tokenData) else { return nil }
    var staticCode: SecStaticCode?
    guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else { return nil }
    var info: CFDictionary?
    guard SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
          let dict = info as? [String: Any] else { return nil }
    return dict[kSecCodeInfoIdentifier as String] as? String
  }

  private static func guestCode(auditToken: Data) -> SecCode? {
    let attributes = [kSecGuestAttributeAudit: auditToken] as CFDictionary
    var code: SecCode?
    guard SecCodeCopyGuestWithAttributes(nil, attributes, [], &code) == errSecSuccess else { return nil }
    return code
  }

  private static func satisfies(_ code: SecCode, requirement text: String) -> Bool {
    var requirement: SecRequirement?
    guard SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess,
          let requirement else { return false }
    return SecCodeCheckValidity(code, [], requirement) == errSecSuccess
  }

  private static func runningAppName(auditToken: Data) -> String? {
    let token = auditToken.withUnsafeBytes { $0.load(as: audit_token_t.self) }
    // audit_token_t.val[5] is the process ID.
    let pid = pid_t(bitPattern: token.val.5)
    return NSRunningApplication(processIdentifier: pid)?.localizedName
  }
}

/// Whether a deep link may run as sent, or must be confirmed by the user first.
enum DeepLinkConsent {
  /// Links that upload or reveal files need OpenYoink or a confirmation.
  /// Others only open Snapzy's own UI or capture locally, and run as sent.
  /// (`run` automations are limited to automations that allow other apps and
  /// never take files from the URL.)
  static func needsConfirmation(_ action: SnapzyDeepLinkAction, from sender: DeepLinkSender) -> Bool {
    guard case .share = action else { return false }
    return sender != .openYoink
  }

  /// File names for the confirmation, one per line, at most `limit` of them.
  static func fileList(_ files: [URL], limit: Int = 8) -> String {
    let names = files.prefix(limit).map { "• \($0.lastPathComponent)" }
    let rest = files.count - names.count
    return (names + (rest > 0 ? [L10n.Immich.shareConfirmMore(rest)] : [])).joined(separator: "\n")
  }
}
