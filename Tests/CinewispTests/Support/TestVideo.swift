import AVFoundation
import Foundation

/// A short real video, made on the spot in the two forms a library sends: one file, or many small parts.
struct TestVideo: Sendable {
    static let partSeconds = 1
    let file: Data
    /// What a player needs before any of the parts.
    let opening: Data
    let parts: [Data]

    var seconds: Int { parts.count * Self.partSeconds }

    static let shared = Task { try await make(partCount: 8) }

    private static func make(partCount: Int) async throws -> TestVideo {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: url) }
        let fileWriter = try AVAssetWriter(outputURL: url, fileType: .mp4)
        fileWriter.shouldOptimizeForNetworkUse = true
        try await write(partCount * partSeconds, with: fileWriter)

        let collector = PartCollector()
        let partWriter = AVAssetWriter(contentType: .mpeg4Movie)
        partWriter.outputFileTypeProfile = .mpeg4AppleHLS
        partWriter.preferredOutputSegmentInterval = CMTime(value: CMTimeValue(partSeconds), timescale: 1)
        partWriter.initialSegmentStartTime = .zero
        partWriter.delegate = collector
        try await write(partCount * partSeconds, with: partWriter)
        return TestVideo(file: try Data(contentsOf: url), opening: collector.opening, parts: collector.parts)
    }

    /// A second of silence in two languages, as one file.
    static let twoLanguages = Task { try await makeTwoLanguages() }

    private static func makeTwoLanguages() async throws -> Data {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: url) }
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true
        let inputs = ["eng", "fra"].map { language in
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1
            ])
            input.languageCode = language
            return input
        }
        inputs.forEach(writer.add)
        writer.add(AVAssetWriterInputGroup(inputs: inputs, defaultInput: inputs[0]))
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)
        let second = try silence(samples: 44_100)
        for input in inputs {
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(for: .milliseconds(2))
            }
            input.append(second)
            input.markAsFinished()
        }
        await writer.finishWriting()
        if let error = writer.error { throw error }
        return try Data(contentsOf: url)
    }

    private static func silence(samples: Int) throws -> CMSampleBuffer {
        let format = try CMAudioFormatDescription(audioStreamBasicDescription: AudioStreamBasicDescription(
            mSampleRate: 44_100, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2, mChannelsPerFrame: 1, mBitsPerChannel: 16, mReserved: 0
        ))
        let block = try CMBlockBuffer(length: samples * 2)
        try block.fillDataBytes(with: 0)
        return try CMSampleBuffer(
            dataBuffer: block, formatDescription: format, numSamples: samples,
            sampleTimings: [CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 44_100), presentationTimeStamp: .zero, decodeTimeStamp: .invalid)],
            sampleSizes: [2]
        )
    }

    private static func write(_ seconds: Int, with writer: AVAssetWriter) async throws {
        let size = 64
        let framesPerSecond = 10
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: size, AVVideoHeightKey: size,
            AVVideoCompressionPropertiesKey: [
                AVVideoMaxKeyFrameIntervalKey: framesPerSecond, AVVideoAllowFrameReorderingKey: false
            ]
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)
        for frame in 0..<(seconds * framesPerSecond) {
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(for: .milliseconds(2))
            }
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(nil, size, size, kCVPixelFormatType_32BGRA, nil, &buffer)
            guard let buffer else { throw CocoaError(.fileWriteUnknown) }
            CVPixelBufferLockBaseAddress(buffer, [])
            memset(CVPixelBufferGetBaseAddress(buffer), Int32(frame * 2 % 256), CVPixelBufferGetDataSize(buffer))
            CVPixelBufferUnlockBaseAddress(buffer, [])
            adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: CMTimeScale(framesPerSecond)))
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(value: CMTimeValue(seconds), timescale: 1))
        await writer.finishWriting()
        if let error = writer.error { throw error }
    }
}

private final class PartCollector: NSObject, AVAssetWriterDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var collectedOpening = Data()
    private var collectedParts: [Data] = []

    var opening: Data { lock.withLock { collectedOpening } }
    var parts: [Data] { lock.withLock { collectedParts } }

    func assetWriter(_ writer: AVAssetWriter, didOutputSegmentData segmentData: Data, segmentType: AVAssetSegmentType) {
        lock.withLock {
            if segmentType == .initialization {
                collectedOpening = segmentData
            } else {
                collectedParts.append(segmentData)
            }
        }
    }
}
