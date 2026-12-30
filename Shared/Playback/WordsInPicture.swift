import Accelerate
@preconcurrency import AVFoundation
import CinewispCore
import CoreText

/// Puts subtitles into the picture itself, for the small window that floats over other apps: it only shows the video,
/// not what the app draws over it.
///
/// It works without the graphics chip, which an app in the background may not use.
final class WordsInPicture: NSObject, AVVideoCompositing, @unchecked Sendable {
    /// What the picture gets, and when. Never changes, because the player reads it from its own threads.
    final class Words: NSObject, AVVideoCompositionInstructionProtocol, @unchecked Sendable {
        let timeRange: CMTimeRange
        let enablePostProcessing = false
        /// Otherwise a still scene would keep its first words.
        let containsTweening = true
        let requiredSourceTrackIDs: [NSValue]?
        let passthroughTrackID = kCMPersistentTrackID_Invalid
        fileprivate let track: CMPersistentTrackID
        fileprivate let cues: SubtitleCues
        fileprivate let delay: Double
        fileprivate let share: Double

        init(cues: SubtitleCues, delay: Double, share: Double, track: CMPersistentTrackID, duration: CMTime) {
            self.cues = cues
            self.delay = delay
            self.share = share
            self.track = track
            timeRange = CMTimeRange(start: .zero, duration: duration)
            requiredSourceTrackIDs = [NSNumber(value: track)]
        }
    }

    /// The window is small, and a smaller picture leaves more of the battery.
    private static let largestSide = 1_280.0
    /// Words need a larger share of a small picture.
    private static let enlargement = 1.5

    /// - Returns: `nil` if the picture can't be read this way.
    static func composition(
        for asset: AVAsset,
        cues: SubtitleCues,
        delay: Double,
        percentOfPicture: Double
    ) async -> AVVideoComposition? {
        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
              let (size, transform, rate) = try? await track.load(.naturalSize, .preferredTransform, .nominalFrameRate),
              let duration = try? await asset.load(.duration),
              // Videos from a phone can lie on their side.
              size.width > 0, size.height > 0, transform.isIdentity else { return nil }
        let scale = min(1, largestSide / max(size.width, size.height))
        let composition = AVMutableVideoComposition()
        composition.customVideoCompositorClass = WordsInPicture.self
        // Colors have half as many dots, so both sides must be even.
        composition.renderSize = CGSize(
            width: max((size.width * scale / 2).rounded() * 2, 2), height: max((size.height * scale / 2).rounded() * 2, 2)
        )
        composition.frameDuration = CMTime(value: 1, timescale: CMTimeScale(max(rate.rounded(.up), 1)))
        composition.sourceTrackIDForFrameTiming = track.trackID
        composition.instructions = [Words(
            cues: cues, delay: delay, share: percentOfPicture / 100 * enlargement, track: track.trackID, duration: duration
        )]
        return composition
    }

    private static let pixelFormat = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange]

    var sourcePixelBufferAttributes: [String: any Sendable]? { Self.pixelFormat }
    // swiftlint:disable:next identifier_name
    var requiredPixelBufferAttributesForRenderContext: [String: any Sendable] { Self.pixelFormat }

    func renderContextChanged(_ newRenderContext: AVVideoCompositionRenderContext) {}

    func startRequest(_ request: AVAsynchronousVideoCompositionRequest) {
        guard let words = request.videoCompositionInstruction as? Words,
              let source = request.sourceFrame(byTrackID: words.track),
              let picture = request.renderContext.newPixelBuffer() else {
            request.finish(with: CocoaError(.coderInvalidValue))
            return
        }
        CVPixelBufferLockBaseAddress(source, .readOnly)
        CVPixelBufferLockBaseAddress(picture, [])
        copy(source, to: picture)
        if let text = words.cues.text(at: request.compositionTime.seconds - words.delay) {
            draw(text, share: words.share, in: picture)
        }
        CVPixelBufferUnlockBaseAddress(picture, [])
        CVPixelBufferUnlockBaseAddress(source, .readOnly)
        request.finish(withComposedVideoFrame: picture)
    }

    private func copy(_ source: CVPixelBuffer, to picture: CVPixelBuffer) {
        guard var light = plane(0, of: source), var smallLight = plane(0, of: picture),
              var colors = plane(1, of: source), var smallColors = plane(1, of: picture) else { return }
        vImageScale_Planar8(&light, &smallLight, nil, vImage_Flags(kvImageNoFlags))
        vImageScale_CbCr8(&colors, &smallColors, nil, vImage_Flags(kvImageNoFlags))
    }

    private func plane(_ index: Int, of buffer: CVPixelBuffer) -> vImage_Buffer? {
        guard let start = CVPixelBufferGetBaseAddressOfPlane(buffer, index) else { return nil }
        return vImage_Buffer(
            data: start,
            height: vImagePixelCount(CVPixelBufferGetHeightOfPlane(buffer, index)),
            width: vImagePixelCount(CVPixelBufferGetWidthOfPlane(buffer, index)),
            rowBytes: CVPixelBufferGetBytesPerRowOfPlane(buffer, index)
        )
    }

    /// White words on a dark box. The picture's first part holds its light, which is all that these need.
    private func draw(_ text: String, share: Double, in picture: CVPixelBuffer) {
        guard let light = plane(0, of: picture), let context = CGContext(
            data: light.data, width: Int(light.width), height: Int(light.height), bitsPerComponent: 8, bytesPerRow: light.rowBytes,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return }
        let size = CGSize(width: Double(light.width), height: Double(light.height))
        let fontSize = max(size.height * share, 8)
        let frames = CTFramesetterCreateWithAttributedString(attributed(text, size: fontSize))
        let words = CTFramesetterSuggestFrameSizeWithConstraints(
            frames, CFRange(), nil, CGSize(width: size.width * 0.9, height: size.height * 0.8), nil
        )
        let margin = fontSize / 3
        let area = CGRect(
            x: (size.width - words.width) / 2, y: size.height * 0.05 + margin, width: words.width.rounded(.up), height: words.height.rounded(.up)
        )
        let box = area.insetBy(dx: -margin, dy: -margin / 2)
        context.setFillColor(gray: 0.06, alpha: 0.6)
        context.fill(box)
        removeColors(behind: box, in: picture)
        CTFrameDraw(CTFramesetterCreateFrame(frames, CFRange(), CGPath(rect: area, transform: nil), nil), context)
    }

    private func attributed(_ text: String, size: Double) -> CFAttributedString {
        var alignment = CTTextAlignment.center
        let paragraph = withUnsafeBytes(of: &alignment) { bytes in
            let setting = CTParagraphStyleSetting(
                spec: .alignment, valueSize: bytes.count, value: bytes.baseAddress ?? UnsafeRawPointer(bitPattern: 1).unsafelyUnwrapped
            )
            return CTParagraphStyleCreate([setting], 1)
        }
        var attributes: [CFString: Any] = [
            // The lightest that a picture like this knows.
            kCTForegroundColorAttributeName: CGColor(gray: 0.92, alpha: 1),
            kCTParagraphStyleAttributeName: paragraph
        ]
        attributes[kCTFontAttributeName] = CTFontCreateUIFontForLanguage(.emphasizedSystem, size, nil)
        return CFAttributedStringCreate(nil, text as CFString, attributes as CFDictionary)
    }

    /// Otherwise a red scene would make the words pink.
    private func removeColors(behind box: CGRect, in picture: CVPixelBuffer) {
        guard let colors = plane(1, of: picture) else { return }
        let height = Int(colors.height)
        let columns = max(Int(box.minX / 2), 0)..<min(Int(box.maxX / 2), Int(colors.width))
        // Rows start at the top, and the box counts from the bottom.
        let rows = max(height - Int(box.maxY / 2), 0)..<min(height - Int(box.minY / 2), height)
        guard !columns.isEmpty, !rows.isEmpty else { return }
        for row in rows {
            memset(colors.data + row * colors.rowBytes + columns.lowerBound * 2, 128, columns.count * 2)
        }
    }
}
