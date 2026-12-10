//
//  SecureBlurTests.swift
//  SnapzyTests
//
//  Fork: "Blur (secure)" must destroy the pixels it covers, so that no deblur or
//  depixelization can recover the text underneath.
//

import CoreGraphics
import XCTest
@testable import Snapzy

final class SecureBlurTests: XCTestCase {
  private let size = 64

  /// Black "text" strokes on white. Both patterns have exactly the same number of black
  /// pixels, so they only differ in where the text is.
  private func textImage(rows: [Int]) -> CGImage {
    let context = makeContext()
    context.setFillColor(CGColor(gray: 1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: size, height: size))
    context.setFillColor(CGColor(gray: 0, alpha: 1))
    for row in rows {
      context.fill(CGRect(x: 8, y: row, width: 48, height: 3))
    }
    return context.makeImage()!
  }

  private func makeContext() -> CGContext {
    CGContext(
      data: nil,
      width: size,
      height: size,
      bitsPerComponent: 8,
      bytesPerRow: size * 4,
      space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
  }

  private func secureBlurred(_ image: CGImage) -> [UInt8] {
    let context = makeContext()
    context.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
    let region = CGRect(x: 0, y: 0, width: size, height: size)
    BlurEffectRenderer.drawSecureBlurRegion(
      in: context,
      sourceCGImage: image,
      sourceSize: CGSize(width: size, height: size),
      sourceRegion: region,
      destRegion: region,
      grainSize: 12
    )
    let data = context.data!.assumingMemoryBound(to: UInt8.self)
    return Array(UnsafeBufferPointer(start: data, count: size * size * 4))
  }

  func testSecureBlurOutputDoesNotDependOnWhereTheTextIs() {
    let first = secureBlurred(textImage(rows: [10, 20, 30]))
    let second = secureBlurred(textImage(rows: [40, 48, 56]))
    XCTAssertEqual(first, second, "secure blur output must not depend on the covered text")
  }

  func testSecureBlurReplacesEveryPixelOfTheText() {
    let source = textImage(rows: [10, 20, 30])
    let output = secureBlurred(source)
    // No pure black text pixel and no pure white background pixel survives.
    for index in stride(from: 0, to: output.count, by: 4) {
      XCTAssertNotEqual(output[index], 0)
      XCTAssertNotEqual(output[index], 255)
    }
  }

  func testBlackOutIsSolidBlack() {
    let context = makeContext()
    context.draw(textImage(rows: [10]), in: CGRect(x: 0, y: 0, width: size, height: size))
    BlurEffectRenderer.drawBlackOutRegion(in: context, region: CGRect(x: 0, y: 0, width: size, height: size))
    let data = context.data!.assumingMemoryBound(to: UInt8.self)
    for index in stride(from: 0, to: size * size * 4, by: 4) {
      XCTAssertEqual(data[index], 0)
      XCTAssertEqual(data[index + 3], 255)
    }
  }
}
