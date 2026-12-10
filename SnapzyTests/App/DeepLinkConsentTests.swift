//
//  DeepLinkConsentTests.swift
//  SnapzyTests
//
//  Only OpenYoink may make Snapzy upload files through snapzy://share without
//  a confirmation. Any other app or web page must be asked about first.
//

import AppKit
import XCTest
@testable import Snapzy

@MainActor
final class DeepLinkConsentTests: XCTestCase {
  private func action(_ string: String) throws -> SnapzyDeepLinkAction {
    try XCTUnwrap(SnapzyDeepLinkAction(url: XCTUnwrap(URL(string: string))))
  }

  func testShareFromOpenYoinkRunsWithoutPrompt() throws {
    let share = try action("snapzy://share?path=%2Ftmp%2Fa.png")
    XCTAssertFalse(DeepLinkConsent.needsConfirmation(share, from: .openYoink))
  }

  func testShareFromAnyOtherSenderNeedsConfirmation() throws {
    let share = try action("snapzy://share?path=%2Ftmp%2Fa.png")
    XCTAssertTrue(DeepLinkConsent.needsConfirmation(share, from: .other(appName: "Safari")))
    XCTAssertTrue(DeepLinkConsent.needsConfirmation(share, from: .other(appName: nil)))
  }

  func testLinksThatDoNotUploadRunAsSent() throws {
    for link in ["snapzy://capture/area", "snapzy://open/annotate", "snapzy://open/history"] {
      let parsed = try action(link)
      XCTAssertFalse(DeepLinkConsent.needsConfirmation(parsed, from: .other(appName: nil)), link)
    }
  }

  /// An event without a sender audit token can never count as OpenYoink.
  func testEventWithoutAuditTokenIsUntrusted() {
    let event = NSAppleEventDescriptor(
      eventClass: AEEventClass(kInternetEventClass),
      eventID: AEEventID(kAEGetURL),
      targetDescriptor: nil,
      returnID: AEReturnID(kAutoGenerateReturnID),
      transactionID: AETransactionID(kAnyTransactionID)
    )
    XCTAssertEqual(DeepLinkSender.from(appleEvent: event), .other(appName: nil))
    XCTAssertEqual(DeepLinkSender.from(appleEvent: nil), .other(appName: nil))
  }

  /// The requirement pins OpenYoink's identifier and Franklin's team.
  func testOpenYoinkRequirementPinsIdentifierAndTeam() {
    let requirement = DeepLinkSender.openYoinkRequirement
    XCTAssertTrue(requirement.contains("identifier \"com.franklintra.openyoink\""))
    XCTAssertTrue(requirement.contains("certificate leaf[subject.OU] = \"PR275K8GK8\""))
    XCTAssertTrue(requirement.contains("anchor apple generic"))
    var parsed: SecRequirement?
    XCTAssertEqual(SecRequirementCreateWithString(requirement as CFString, [], &parsed), errSecSuccess)
  }

  /// This test process is not OpenYoink, so its own signature must fail.
  func testOwnProcessDoesNotPassAsOpenYoink() throws {
    var token = audit_token_t()
    var size = mach_msg_type_number_t(MemoryLayout<audit_token_t>.size / MemoryLayout<natural_t>.size)
    let result = withUnsafeMutablePointer(to: &token) { pointer in
      pointer.withMemoryRebound(to: integer_t.self, capacity: Int(size)) {
        task_info(mach_task_self_, task_flavor_t(TASK_AUDIT_TOKEN), $0, &size)
      }
    }
    try XCTSkipIf(result != KERN_SUCCESS, "no audit token")
    let event = NSAppleEventDescriptor(
      eventClass: AEEventClass(kInternetEventClass),
      eventID: AEEventID(kAEGetURL),
      targetDescriptor: nil,
      returnID: AEReturnID(kAutoGenerateReturnID),
      transactionID: AETransactionID(kAnyTransactionID)
    )
    let tokenData = withUnsafeBytes(of: &token) { Data($0) }
    event.setAttribute(
      NSAppleEventDescriptor(descriptorType: DescType(typeData), data: tokenData)!,
      forKeyword: AEKeyword(0x746F_6B6E)
    )
    XCTAssertNotEqual(DeepLinkSender.from(appleEvent: event), .openYoink)
  }

  func testFileListNamesFilesAndCountsTheRest() {
    let files = (1...10).map { URL(fileURLWithPath: "/Users/x/Pictures/photo\($0).jpg") }
    let list = DeepLinkConsent.fileList(files, limit: 8)
    XCTAssertTrue(list.contains("photo1.jpg"))
    XCTAssertTrue(list.contains("photo8.jpg"))
    XCTAssertFalse(list.contains("photo9.jpg"))
    XCTAssertFalse(list.contains("/Users/x"), "only names, no folders")
    XCTAssertEqual(list.split(separator: "\n").count, 9)
  }
}
