import AVFoundation
import CraveyCore
import UIKit

enum MediaError: LocalizedError {
    case unreadable
    case failed

    var errorDescription: String? {
        switch self {
        case .unreadable: return "That photo or video could not be read."
        case .failed: return "Couldn't compress that file into the job folder."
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

    static func compressVideo(
        at source: URL,
        to dest: URL,
        onProgress: @escaping (Double) -> Void
    ) async throws {
        let asset = AVURLAsset(url: source)
        let bytes = fileSize(source)
        let longEdge = await displayLongEdge(of: asset)
        if MediaScale.videoIsAlreadySmall(longEdge: longEdge, sizeBytes: bytes) {
            if source.standardizedFileURL != dest.standardizedFileURL {
                try FileManager.default.copyItem(at: source, to: dest)
            }
            onProgress(1)
            return
        }
        if FileManager.default.fileExists(atPath: dest.path) {
            try FileManager.default.removeItem(at: dest)
        }
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPreset1280x720) else {
            throw MediaError.failed
        }
        session.outputURL = dest
        session.outputFileType = .mp4
        session.shouldOptimizeForNetworkUse = false
        let progress = Task {
            while !Task.isCancelled {
                let value = Double(session.progress)
                await MainActor.run { onProgress(value) }
                try? await Task.sleep(nanoseconds: 400_000_000)
            }
        }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            session.exportAsynchronously { continuation.resume() }
        }
        progress.cancel()
        guard session.status == .completed else {
            try? FileManager.default.removeItem(at: dest)
            throw MediaError.failed
        }
        onProgress(1)
    }

    private static func fileSize(_ url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey])
        return Int64(values?.fileSize ?? 0)
    }

    private static func displayLongEdge(of asset: AVURLAsset) async -> Int {
        guard let track = try? await asset.loadTracks(withMediaType: .video).first else { return 0 }
        guard let size = try? await track.load(.naturalSize),
              let transform = try? await track.load(.preferredTransform) else { return 0 }
        let box = CGRect(origin: .zero, size: size).applying(transform)
        return Int(max(abs(box.width), abs(box.height)).rounded())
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
