import AudioToolbox
import AVFoundation
import CoreVideo
import CraveyCore
import UIKit

enum MediaError: LocalizedError {
    case unreadable
    case failed

    var errorDescription: String? {
        switch self {
        case .unreadable: return "That photo or video could not be read."
        case .failed: return "Couldn't compress that video."
        }
    }
}

enum MediaImport {
    static func jpegData(from image: UIImage) -> Data? {
        let longEdge = CGFloat(MediaScale.photoLongEdge)
        let fitted = image.fitted(longEdge: longEdge)
        var quality = CGFloat(MediaScale.photoJPEGQuality) / 100
        let floor = CGFloat(MediaScale.photoMinJPEGQuality) / 100
        var data = fitted.jpegData(compressionQuality: quality)
        while let current = data, current.count > MediaScale.photoMaxBytes, quality - 0.06 >= floor - 0.001 {
            quality -= 0.06
            data = fitted.jpegData(compressionQuality: quality)
        }
        return data
    }

    /// Re-encodes every video. Long edge 640, 15 fps, about 975 kbps H.264, AAC about 64 kbps.
    static func compressVideo(
        at source: URL,
        to dest: URL,
        onProgress: @escaping (Double) -> Void
    ) async throws {
        let asset = AVURLAsset(url: source)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw MediaError.unreadable
        }
        let duration = try await asset.load(.duration)
        let natural = try await track.load(.naturalSize)
        let transform = try await track.load(.preferredTransform)
        let oriented = orientedSize(natural, transform: transform)
        let fitted = MediaScale.fitLongEdge(
            width: Int(abs(oriented.width).rounded()),
            height: Int(abs(oriented.height).rounded()),
            maxLongEdge: MediaScale.videoLongEdge,
            evenDimensions: true
        )
        let render = CGSize(width: fitted.0, height: fitted.1)
        let audioTrack = try await asset.loadTracks(withMediaType: .audio).first
        if FileManager.default.fileExists(atPath: dest.path) {
            try FileManager.default.removeItem(at: dest)
        }
        let parent = dest.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        do {
            try await transcode(
                asset: asset,
                videoTrack: track,
                audioTrack: audioTrack,
                transform: transform,
                natural: natural,
                render: render,
                duration: duration,
                dest: dest,
                heAAC: true,
                onProgress: onProgress
            )
        } catch {
            try? FileManager.default.removeItem(at: dest)
            try await transcode(
                asset: asset,
                videoTrack: track,
                audioTrack: audioTrack,
                transform: transform,
                natural: natural,
                render: render,
                duration: duration,
                dest: dest,
                heAAC: false,
                onProgress: onProgress
            )
        }
        onProgress(1)
    }

    private static func transcode(
        asset: AVURLAsset,
        videoTrack: AVAssetTrack,
        audioTrack: AVAssetTrack?,
        transform: CGAffineTransform,
        natural: CGSize,
        render: CGSize,
        duration: CMTime,
        dest: URL,
        heAAC: Bool,
        onProgress: @escaping (Double) -> Void
    ) async throws {
        let reader = try AVAssetReader(asset: asset)
        let writer = try AVAssetWriter(outputURL: dest, fileType: .mp4)
        let composition = videoComposition(
            track: videoTrack,
            transform: transform,
            natural: natural,
            render: render,
            duration: duration
        )
        let videoOutput = AVAssetReaderVideoCompositionOutput(videoTracks: [videoTrack], videoSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
        ])
        videoOutput.videoComposition = composition
        videoOutput.alwaysCopiesSampleData = false
        guard reader.canAdd(videoOutput) else { throw MediaError.failed }
        reader.add(videoOutput)

        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings(size: render))
        videoInput.expectsMediaDataInRealTime = false
        guard writer.canAdd(videoInput) else { throw MediaError.failed }
        writer.add(videoInput)

        var audioOutput: AVAssetReaderTrackOutput?
        var audioInput: AVAssetWriterInput?
        if let audioTrack {
            guard let writeSettings = audioWriteSettings(heAAC: heAAC) else { throw MediaError.failed }
            let output = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: audioReadSettings())
            output.alwaysCopiesSampleData = false
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: writeSettings)
            input.expectsMediaDataInRealTime = false
            if reader.canAdd(output), writer.canAdd(input) {
                reader.add(output)
                writer.add(input)
                audioOutput = output
                audioInput = input
            }
        }

        guard writer.startWriting() else { throw MediaError.failed }
        guard reader.startReading() else { throw MediaError.failed }
        writer.startSession(atSourceTime: .zero)

        let videoQueue = DispatchQueue(label: "com.fieldjobkit.video-encode")
        let audioQueue = DispatchQueue(label: "com.fieldjobkit.audio-encode")
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let gate = ExportGate(continuation: continuation)
            videoInput.requestMediaDataWhenReady(on: videoQueue) {
                while videoInput.isReadyForMoreMediaData {
                        if let sample = videoOutput.copyNextSampleBuffer() {
                            if !videoInput.append(sample) {
                                videoInput.markAsFinished()
                                gate.fail(writer.error ?? MediaError.failed, reader: reader)
                                return
                            }
                        let time = CMSampleBufferGetPresentationTimeStamp(sample).seconds
                        if duration.seconds > 0 {
                            let fraction = min(0.99, time / duration.seconds)
                            DispatchQueue.main.async { onProgress(fraction) }
                        }
                    } else {
                        videoInput.markAsFinished()
                        gate.videoFinished(writer: writer, reader: reader)
                        return
                    }
                }
            }
            if let audioInput, let audioOutput {
                audioInput.requestMediaDataWhenReady(on: audioQueue) {
                    while audioInput.isReadyForMoreMediaData {
                        if let sample = audioOutput.copyNextSampleBuffer() {
                            if !audioInput.append(sample) {
                                audioInput.markAsFinished()
                                gate.fail(writer.error ?? MediaError.failed, reader: reader)
                                return
                            }
                        } else {
                            audioInput.markAsFinished()
                            gate.audioFinished(writer: writer, reader: reader)
                            return
                        }
                    }
                }
            } else {
                gate.audioFinished(writer: writer, reader: reader)
            }
        }
    }

    private static func videoSettings(size: CGSize) -> [String: Any] {
        [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(size.width),
            AVVideoHeightKey: Int(size.height),
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: MediaScale.videoBitrate,
                AVVideoExpectedSourceFrameRateKey: MediaScale.videoFrameRate,
                AVVideoMaxKeyFrameIntervalKey: MediaScale.videoFrameRate,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                AVVideoAllowFrameReorderingKey: false,
            ],
        ]
    }

    private static func audioReadSettings() -> [String: Any] {
        [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleavedKey: false,
            AVSampleRateKey: MediaScale.audioSampleRate,
            AVNumberOfChannelsKey: MediaScale.audioChannelCount,
        ]
    }

    /// HE-AAC is used only when the format itself is valid. A bad settings
    /// dictionary makes `AVAssetWriterInput` raise instead of throwing.
    private static func audioWriteSettings(heAAC: Bool) -> [String: Any]? {
        let format: AudioFormatID = heAAC ? kAudioFormatMPEG4AAC_HE : kAudioFormatMPEG4AAC
        let described: [String: Any] = [
            AVFormatIDKey: format,
            AVSampleRateKey: MediaScale.audioSampleRate,
            AVNumberOfChannelsKey: MediaScale.audioChannelCount,
        ]
        guard AVAudioFormat(settings: described) != nil else { return nil }
        return described.merging([AVEncoderBitRateKey: MediaScale.audioBitrate]) { _, new in new }
    }

    private static func videoComposition(
        track: AVAssetTrack,
        transform: CGAffineTransform,
        natural: CGSize,
        render: CGSize,
        duration: CMTime
    ) -> AVMutableVideoComposition {
        let composition = AVMutableVideoComposition()
        composition.renderSize = render
        composition.frameDuration = CMTime(value: 1, timescale: CMTimeScale(MediaScale.videoFrameRate))
        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: duration)
        let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: track)
        layer.setTransform(fitTransform(natural: natural, preferred: transform, render: render), at: .zero)
        instruction.layerInstructions = [layer]
        composition.instructions = [instruction]
        return composition
    }

    private static func fitTransform(natural: CGSize, preferred: CGAffineTransform, render: CGSize) -> CGAffineTransform {
        let rect = CGRect(origin: .zero, size: natural).applying(preferred)
        let oriented = CGSize(width: abs(rect.width), height: abs(rect.height))
        var result = preferred.concatenating(CGAffineTransform(translationX: -rect.origin.x, y: -rect.origin.y))
        let scale = min(render.width / max(oriented.width, 1), render.height / max(oriented.height, 1))
        result = result.concatenating(CGAffineTransform(scaleX: scale, y: scale))
        let fitted = CGSize(width: oriented.width * scale, height: oriented.height * scale)
        result = result.concatenating(CGAffineTransform(
            translationX: (render.width - fitted.width) / 2,
            translationY: (render.height - fitted.height) / 2
        ))
        return result
    }

    private static func orientedSize(_ natural: CGSize, transform: CGAffineTransform) -> CGSize {
        let box = CGRect(origin: .zero, size: natural).applying(transform)
        return CGSize(width: abs(box.width), height: abs(box.height))
    }
}

private final class ExportGate: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Error>?
    private var videoDone = false
    private var audioDone = false
    private var finished = false

    init(continuation: CheckedContinuation<Void, Error>) {
        self.continuation = continuation
    }

    func videoFinished(writer: AVAssetWriter, reader: AVAssetReader) {
        lock.lock()
        videoDone = true
        lock.unlock()
        complete(writer: writer, reader: reader)
    }

    func audioFinished(writer: AVAssetWriter, reader: AVAssetReader) {
        lock.lock()
        audioDone = true
        lock.unlock()
        complete(writer: writer, reader: reader)
    }

    func fail(_ error: Error, reader: AVAssetReader) {
        reader.cancelReading()
        lock.lock()
        let continuation = continuation
        self.continuation = nil
        finished = true
        lock.unlock()
        continuation?.resume(throwing: error)
    }

    private func complete(writer: AVAssetWriter, reader: AVAssetReader) {
        lock.lock()
        let ready = videoDone && audioDone && !finished
        if ready { finished = true }
        let continuation = ready ? continuation : nil
        if ready { self.continuation = nil }
        lock.unlock()
        guard let continuation else { return }
        if reader.status == .failed {
            continuation.resume(throwing: reader.error ?? MediaError.failed)
            return
        }
        writer.finishWriting {
            if writer.status == .completed {
                continuation.resume()
            } else {
                continuation.resume(throwing: writer.error ?? MediaError.failed)
            }
        }
    }
}

private extension UIImage {
    func fitted(longEdge: CGFloat) -> UIImage {
        let pixelWidth = size.width * scale
        let pixelHeight = size.height * scale
        let longest = max(pixelWidth, pixelHeight)
        let ratio = longest <= longEdge || longest <= 0 ? 1 : longEdge / longest
        let target = CGSize(width: max(1, (pixelWidth * ratio).rounded()), height: max(1, (pixelHeight * ratio).rounded()))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: target, format: format)
        return renderer.image { _ in
            draw(in: CGRect(origin: .zero, size: target))
        }
    }
}
