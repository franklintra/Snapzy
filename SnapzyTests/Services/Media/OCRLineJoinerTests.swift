import XCTest
@testable import Snapzy

final class OCRLineJoinerTests: XCTestCase {
  func testJoinReplacesLineBreaksWithSingleSpaces() {
    XCTAssertEqual(OCRLineJoiner.join("Bonjour  \n le monde\r\nencore"), "Bonjour le monde encore")
  }

  func testJoinDropsEmptyLines() {
    XCTAssertEqual(OCRLineJoiner.join("Titre\n\n\nTexte\n"), "Titre Texte")
  }

  func testApplyKeepsTextWhenLineBreaksAreKept() {
    XCTAssertEqual(OCRLineJoiner.apply(to: "a\nb", keepLineBreaks: true), "a\nb")
    XCTAssertEqual(OCRLineJoiner.apply(to: "a\nb", keepLineBreaks: false), "a b")
    XCTAssertNil(OCRLineJoiner.apply(to: nil, keepLineBreaks: false))
  }
}
