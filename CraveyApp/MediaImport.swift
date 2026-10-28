import AudioToolbox
import AVFoundation
import CoreImage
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
    static func jpegData(from image: UIImage, stamp lines: [String] = [], verySmall: Bool = true) -> Data? {
        let longEdge = CGFloat(MediaScale.photoLongEdge)
        var fitted = image.fitted(longEdge: longEdge)
        if !lines.isEmpty {
            fitted = stamp(fitted, lines: lines, verySmall: verySmall)
        }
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
        stamp: String = "",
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
                stamp: stamp,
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
                stamp: stamp,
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
        stamp: String,
        heAAC: Bool,
        onProgress: @escaping (Double) -> Void
    ) async throws {
        let reader = try AVAssetReader(asset: asset)
        let writer = try AVAssetWriter(outputURL: dest, fileType: .mp4)
        let composition = videoComposition(
            asset: asset,
            track: videoTrack,
            transform: transform,
            natural: natural,
            render: render,
            duration: duration,
            stamp: stamp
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
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
        ]
    }

    /// Burns the same bottom-right chip Android draws, using the photo's short edge.
    static func stamp(_ image: UIImage, lines: [String], verySmall: Bool) -> UIImage {
        let clean = lines.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        if clean.isEmpty { return image }
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: image.size, format: format)
        return renderer.image { _ in
            image.draw(at: .zero)
            let shortEdge = min(image.size.width, image.size.height)
            let sizeFactor: CGFloat = verySmall ? 0.022 : 0.032
            let largest: CGFloat = verySmall ? 32 : 48
            let smallest: CGFloat = 14
            var textPx: CGFloat = min(max(shortEdge * sizeFactor, smallest), largest)
            let widthFactor: CGFloat = verySmall ? 0.46 : 0.72
            let maxWidth: CGFloat = image.size.width * widthFactor
            let font = UIFont.boldSystemFont(ofSize: textPx)
            func tooWide(_ line: String, _ px: CGFloat) -> Bool {
                let measured: CGFloat = (line as NSString).size(withAttributes: [.font: UIFont.boldSystemFont(ofSize: px)]).width
                return measured + px > maxWidth
            }
            while textPx > 8 && clean.contains(where: { tooWide($0, textPx) }) {
                textPx *= 0.9
            }
            let paint = UIFont.boldSystemFont(ofSize: textPx)
            let padX = textPx * 0.55
            let padY = textPx * 0.38
            let lineHeight = paint.lineHeight * 1.08
            let textWidth = clean.map { ($0 as NSString).size(withAttributes: [.font: paint]).width }.max() ?? 0
            let width: CGFloat = max(1, textWidth + padX * 2)
            let linesHeight: CGFloat = lineHeight * CGFloat(clean.count)
            let height: CGFloat = max(1, padY * 2 + linesHeight)
            let margin = shortEdge * 0.018
            let left = image.size.width - margin - width
            let top = image.size.height - margin - height
            let rect = CGRect(x: left, y: top, width: width, height: height)
            UIColor(white: 0.08, alpha: 158 / 255).setFill()
            UIBezierPath(roundedRect: rect, cornerRadius: textPx * 0.35).fill()
            var baseline = top + padY
            for line in clean {
                let size = (line as NSString).size(withAttributes: [.font: paint])
                (line as NSString).draw(at: CGPoint(x: left + width - padX - size.width, y: baseline), withAttributes: [
                    .font: paint,
                    .foregroundColor: UIColor.white,
                ])
                baseline += lineHeight
            }
            _ = font
        }
    }

    private static func audioReadSettings() -> [String: Any] {
        [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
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
        asset: AVURLAsset,
        track: AVAssetTrack,
        transform: CGAffineTransform,
        natural: CGSize,
        render: CGSize,
        duration: CMTime,
        stamp: String
    ) -> AVVideoComposition {
        let chip = stampChip(stamp, canvas: render)
        let composition = AVMutableVideoComposition(asset: asset, applyingCIFiltersWithHandler: { request in
            let source = request.sourceImage
            let oriented = source.transformed(by: transform)
            let box = oriented.extent
            let scaleX: CGFloat = render.width / max(box.width, 1)
            let scaleY: CGFloat = render.height / max(box.height, 1)
            let scale: CGFloat = min(scaleX, scaleY)
            var frame = oriented.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            let fitted = frame.extent
            let shiftX: CGFloat = (render.width - fitted.width) / 2 - fitted.origin.x
            let shiftY: CGFloat = (render.height - fitted.height) / 2 - fitted.origin.y
            frame = frame.transformed(by: CGAffineTransform(translationX: shiftX, y: shiftY))
            // Rec. 709 writer tags plus a Core Image working-space render. iOS 16 has no
            // CIToneMapHeadroom, so HDR/Dolby Vision is flattened through this path.
            frame = frame.applyingFilter("CIColorClamp", parameters: [
                "inputMinComponents": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputMaxComponents": CIVector(x: 1, y: 1, z: 1, w: 1),
            ])
            if let chip {
                let chipX: CGFloat = render.width - chip.extent.width - render.width * 0.03
                let chipY: CGFloat = render.height * 0.03
                let placed = chip.transformed(by: CGAffineTransform(translationX: chipX, y: chipY))
                frame = placed.composited(over: frame)
            }
            request.finish(with: frame, context: nil)
        })
        composition.renderSize = render
        composition.frameDuration = CMTime(value: 1, timescale: CMTimeScale(MediaScale.videoFrameRate))
        _ = track
        _ = natural
        _ = duration
        return composition
    }

    private static func stampChip(_ text: String, canvas: CGSize) -> CIImage? {
        let line = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if line.isEmpty { return nil }
        let shortEdge = min(canvas.width, canvas.height)
        let textPx: CGFloat = min(max(shortEdge * 0.022, 14), 32)
        let font = UIFont.boldSystemFont(ofSize: textPx)
        let size = (line as NSString).size(withAttributes: [.font: font])
        let padX = textPx * 0.55
        let padY = textPx * 0.38
        let width = size.width + padX * 2
        let height: CGFloat = font.lineHeight * 1.08 + padY * 2
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format)
        let ui = renderer.image { _ in
            UIColor(white: 0.08, alpha: 158 / 255).setFill()
            UIBezierPath(roundedRect: CGRect(x: 0, y: 0, width: width, height: height), cornerRadius: textPx * 0.35).fill()
            (line as NSString).draw(at: CGPoint(x: padX, y: padY), withAttributes: [.font: font, .foregroundColor: UIColor.white])
        }
        guard let cg = ui.cgImage else { return nil }
        return CIImage(cgImage: cg)
    }

    private static func fitTransform(natural: CGSize, preferred: CGAffineTransform, render: CGSize) -> CGAffineTransform {
        let rect = CGRect(origin: .zero, size: natural).applying(preferred)
        let oriented = CGSize(width: abs(rect.width), height: abs(rect.height))
        var result = preferred.concatenating(CGAffineTransform(translationX: -rect.origin.x, y: -rect.origin.y))
        let scaleX: CGFloat = render.width / max(oriented.width, 1)
        let scaleY: CGFloat = render.height / max(oriented.height, 1)
        let scale: CGFloat = min(scaleX, scaleY)
        result = result.concatenating(CGAffineTransform(scaleX: scale, y: scale))
        let fitted = CGSize(width: oriented.width * scale, height: oriented.height * scale)
        let shiftX: CGFloat = (render.width - fitted.width) / 2
        let shiftY: CGFloat = (render.height - fitted.height) / 2
        result = result.concatenating(CGAffineTransform(translationX: shiftX, y: shiftY))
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

extension UIImage {
    func fitted(longEdge: CGFloat) -> UIImage {
        let pixelWidth = size.width * scale
        let pixelHeight = size.height * scale
        let longest = max(pixelWidth, pixelHeight)
        let ratio: CGFloat = (longest <= longEdge || longest <= 0) ? 1 : longEdge / longest
        let targetWidth: CGFloat = max(1, (pixelWidth * ratio).rounded())
        let targetHeight: CGFloat = max(1, (pixelHeight * ratio).rounded())
        let target = CGSize(width: targetWidth, height: targetHeight)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: target, format: format)
        return renderer.image { _ in
            draw(in: CGRect(origin: .zero, size: target))
        }
    }
}
