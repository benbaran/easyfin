import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Why something about a saved profile couldn't be changed.
public enum ProfileChangeError: LocalizedError, Equatable {
    case notAllowed
    case wrongPassword
    case unreadablePicture
    case noAnswer
    case anotherLibrary
    case unknownLibrary
    case signInEnded

    public var errorDescription: String? {
        switch self {
        case .notAllowed:
            "Your library doesn't allow this. Ask the person who looks after it."
        case .wrongPassword:
            "Your current password wasn't accepted. Check it and try again. If it's right, "
                + "ask the person who looks after your library to change it for you."
        case .unreadablePicture:
            "That picture can't be used. Choose another one."
        case .noAnswer:
            "Your library didn't answer at that address. Check the spelling, and that your library is turned on."
        case .anotherLibrary:
            "A different library answered at that address. To use that one, choose Add Another Profile instead."
        case .unknownLibrary:
            "This profile's library can't be checked. Remove the profile, then add it again with the new address."
        case .signInEnded:
            "This profile needs to sign in again. Remove it, then add it again."
        }
    }
}

/// A password typed twice, so a slip doesn't lock anyone out.
public struct NewPassword: Equatable, Sendable {
    public enum Problem: String, Equatable, Sendable {
        case tooShort = "That password is too short."
        case different = "The two passwords aren't the same."
    }

    public static let minimumLength = 8

    public var text = ""
    public var repeated = ""

    public init(text: String = "", repeated: String = "") {
        self.text = text
        self.repeated = repeated
    }

    public var isFilledIn: Bool { !text.isEmpty && !repeated.isEmpty }

    public var problem: Problem? {
        if text.count < Self.minimumLength { return .tooShort }
        return text == repeated ? nil : .different
    }
}

/// Prepares a photo for a profile: square, small, and without details such as where it was taken.
public enum ProfilePhoto {
    static let width = 512

    public static func prepare(_ data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let size = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let pictureWidth = size[kCGImagePropertyPixelWidth] as? CGFloat,
              let pictureHeight = size[kCGImagePropertyPixelHeight] as? CGFloat,
              min(pictureWidth, pictureHeight) > 0 else { return nil }
        let length = max(pictureWidth, pictureHeight) / min(pictureWidth, pictureHeight) * CGFloat(width)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            // Turns a photo that was taken sideways.
            kCGImageSourceCreateThumbnailWithTransform: true,
            // Reading a panorama must not fill the memory.
            kCGImageSourceThumbnailMaxPixelSize: min(length.rounded(.up), 4_096)
        ]
        guard let picture = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let side = min(picture.width, picture.height)
        let middle = CGRect(x: (picture.width - side) / 2, y: (picture.height - side) / 2, width: side, height: side)
        guard let square = picture.cropping(to: middle) else { return nil }
        let result = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(result, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, square, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? result as Data : nil
    }
}

public extension JellyfinClient {
    /// Changes this person's own password, which signs them out everywhere else.
    ///
    /// The request names the account. Otherwise, Jellyfin doesn't check the current password of someone who manages the library.
    func changePassword(from current: String, to new: String) async throws {
        do {
            try await performMutation(
                path: "Users/Password",
                query: ["userId": session.userID],
                body: ["CurrentPw": current, "NewPw": new]
            )
        } catch JellyfinClientError.requestFailed(403) {
            throw ProfileChangeError.wrongPassword
        }
    }

    func setProfilePicture(_ jpeg: Data) async throws {
        do {
            // Servers expect the picture as text.
            try await upload(jpeg.base64EncodedData(), as: "image/jpeg", path: "UserImage", query: ["userId": session.userID])
        } catch JellyfinClientError.requestFailed(403) {
            throw ProfileChangeError.notAllowed
        }
    }
}
