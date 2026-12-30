import SwiftUI

// What iPhone, iPad, and Apple TV call by one name, and a Mac by another.
#if os(macOS)
import AppKit

typealias PlatformImage = NSImage

extension NSImage {
    convenience init(cgImage: CGImage) {
        self.init(cgImage: cgImage, size: CGSize(width: cgImage.width, height: cgImage.height))
    }

    var cgImage: CGImage? { cgImage(forProposedRect: nil, context: nil, hints: nil) }

    static func symbol(_ name: String) -> NSImage? { NSImage(systemSymbolName: name, accessibilityDescription: nil) }
}

extension Image {
    init(platformImage: PlatformImage) {
        self.init(nsImage: platformImage)
    }
}
#else
import UIKit

typealias PlatformImage = UIImage

extension UIImage {
    static func symbol(_ name: String) -> UIImage? { UIImage(systemName: name) }
}

extension Image {
    init(platformImage: PlatformImage) {
        self.init(uiImage: platformImage)
    }
}
#endif

extension PlatformImage {
    /// Reads the picture away from the main thread, so scrolling stays smooth.
#if os(macOS)
    // Before macOS 26, a Mac's pictures can't move between threads. Only the reading happens elsewhere.
    @MainActor
#endif
    static func prepared(from data: Data) async -> PlatformImage? {
#if os(macOS)
        // A Mac reads a picture when it first draws it, which would hold up the window.
        let options = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        return await Task.detached {
            CGImageSourceCreateWithData(data as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, options) }
        }.value.map(NSImage.init(cgImage:))
#else
        return await UIImage(data: data)?.byPreparingForDisplay()
#endif
    }
}

@MainActor
enum AppActivity {
    /// Whether someone is using the app right now.
    static var isInFront: Bool {
#if os(macOS)
        NSApplication.shared.isActive
#else
        UIApplication.shared.applicationState == .active
#endif
    }
}
