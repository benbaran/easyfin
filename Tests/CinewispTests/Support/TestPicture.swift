@testable import Cinewisp
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Draws small pictures the same way on every device.
enum TestPicture {
    static let red = CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
    static let blue = CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)

    /// A PNG with the colors side by side.
    static func png(width: Int, height: Int, colors: [CGColor] = [red]) -> Data {
        let data = NSMutableData()
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ),
              let file = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            return Data()
        }
        let part = CGFloat(width) / CGFloat(colors.count)
        for (index, color) in colors.enumerated() {
            context.setFillColor(color)
            context.fill(CGRect(x: CGFloat(index) * part, y: 0, width: part, height: CGFloat(height)))
        }
        guard let image = context.makeImage() else { return Data() }
        CGImageDestinationAddImage(file, image, nil)
        return CGImageDestinationFinalize(file) ? data as Data : Data()
    }

    static func isMostly(_ color: CGColor, _ picture: PlatformImage?) -> Bool {
        guard let image = picture?.cgImage, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ), let wanted = color.components else {
            return false
        }
        // The whole picture lands on one dot.
        context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        guard let dot = context.data?.assumingMemoryBound(to: UInt8.self) else { return false }
        return (0..<3).allSatisfy { abs(CGFloat(dot[$0]) / 255 - wanted[$0]) < 0.1 }
    }
}
