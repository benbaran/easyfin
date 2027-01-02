import AVFoundation

/// Why a video or song can't go on, after the app already tried what it could.
enum PlaybackProblem: LocalizedError, Equatable {
    case tooSlow
    case conversionTooSlow
    case conversionFailed
    /// The library answers, but can't send this file.
    case fileUnavailable
    /// The file arrives, but Apple's player can't read it.
    case unreadable
    /// The video ended long before it should.
    case partMissing
    /// The library has nothing after this moment, because its file is incomplete.
    case endMissing
    case brokenDownload
    case subtitlesNotReady
    /// The system won't send the video to the TV. macOS refuses every video from an iPad app on some TVs.
    case otherScreen

    static func otherScreenMessage(isOnMac: Bool) -> String {
        isOnMac
            ? "Cinewisp can't send videos from a Mac to this TV. Turn off AirPlay here, then use Screen Mirroring in Control Center."
            : "This TV can't play this video over AirPlay. Turn off AirPlay to watch it here."
    }

    var errorDescription: String? {
        switch self {
        case .tooSlow:
            "This is taking too long. Check that your library is turned on and connected, then try again."
        case .conversionTooSlow:
            "Your library is taking too long to convert this video. Lower quality is quicker to convert."
        case .conversionFailed:
            "Your library couldn't convert this video so it can play here. Try again, or tell the person who manages your library."
        case .fileUnavailable:
            "Your library couldn't open this file. Try again, or tell the person who manages your library."
        case .unreadable:
            "This file may be damaged, or a kind that can't play here."
        case .partMissing:
            "Part of this video is damaged or missing. You can skip ahead."
        case .endMissing:
            "The rest of this video is missing. Tell the person who manages your library that the file is incomplete."
        case .brokenDownload:
            "This download can't play. Delete it, then download it again."
        case .subtitlesNotReady:
            "Your library is still getting these subtitles ready. Look for them in the Subtitles menu in a minute."
        case .otherScreen:
            Self.otherScreenMessage(isOnMac: ProcessInfo.processInfo.isiOSAppOnMac)
        }
    }

    /// Whether a smaller picture might work instead.
    var mayPassWithLowerQuality: Bool {
        self == .tooSlow || self == .conversionTooSlow || self == .conversionFailed
    }

    /// What the system's own error means for the viewer, or `nil` if something else explains it better.
    init?(systemError: Error, isConverted: Bool) {
        let error = systemError as NSError
        switch error.domain {
        case NSURLErrorDomain:
            // These mean that the library answered, but refused.
            let refusals = [NSURLErrorFileDoesNotExist, NSURLErrorResourceUnavailable, NSURLErrorNoPermissionsToReadFile,
                            NSURLErrorBadServerResponse]
            guard refusals.contains(error.code) else { return nil }
            self = isConverted ? .conversionFailed : .fileUnavailable
        case AVFoundationErrorDomain where error.code == AVError.externalPlaybackNotSupportedForAsset.rawValue:
            self = .otherScreen
        case AVFoundationErrorDomain, "CoreMediaErrorDomain", NSOSStatusErrorDomain:
            self = isConverted ? .conversionFailed : .unreadable
        default:
            return nil
        }
    }
}
