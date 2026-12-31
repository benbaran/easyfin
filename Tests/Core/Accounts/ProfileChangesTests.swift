@testable import CinewispCore
import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@Suite
struct ProfileChangesTests {
    @Test
    func aNewPasswordIsLongEnoughAndTypedTwice() {
        #expect(!NewPassword(text: "long enough").isFilledIn)
        #expect(NewPassword(text: "short", repeated: "short").problem == .tooShort)
        #expect(NewPassword(text: "long enough", repeated: "long enouhg").problem == .different)
        let password = NewPassword(text: "long enough", repeated: "long enough")
        #expect(password.isFilledIn)
        #expect(password.problem == nil)
    }

    @Test
    func everyProblemHasItsOwnExplanation() {
        let problems: [ProfileChangeError] = [
            .notAllowed, .wrongPassword, .unreadablePicture, .noAnswer, .anotherLibrary, .unknownLibrary, .signInEnded
        ]
        #expect(Set(problems.compactMap(\.errorDescription)).count == problems.count)
    }

    @Test("Photos become small squares, turned the right way, without saying where they were taken", arguments: [
        (1_600, 900, 1), (900, 1_600, 1), (1_600, 900, 6), (200, 100, 1), (9_000, 300, 1)
    ])
    func photosBecomeSmallSquares(width: Int, height: Int, orientation: Int) throws {
        let prepared = try #require(ProfilePhoto.prepare(try photo(width: width, height: height, orientation: orientation)))
        let source = try #require(CGImageSourceCreateWithData(prepared as CFData, nil))
        #expect(CGImageSourceGetType(source) as String? == UTType.jpeg.identifier)
        let picture = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(abs(picture.width - picture.height) <= 1)
        #expect(picture.width <= ProfilePhoto.width + 2)
        let details = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        #expect(details?[kCGImagePropertyGPSDictionary] == nil)
    }

    @Test
    func somethingElseIsNotAPicture() {
        #expect(ProfilePhoto.prepare(Data("text".utf8)) == nil)
    }

    private func photo(width: Int, height: Int, orientation: Int) throws -> Data {
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        context.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try #require(context.makeImage()), [
            kCGImagePropertyOrientation: orientation,
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 40.0, kCGImagePropertyGPSLatitudeRef: "N"]
        ] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }
}
