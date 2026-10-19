import Foundation

public enum MediaScale {
    public static let photoLongEdge = 1920
    public static let videoLongEdge = 640
    public static let photoJPEGQuality = 83
    public static let photoMinJPEGQuality = 60
    public static let photoMaxBytes = 2 * 1024 * 1024
    /// About 975 kbps. With the audio target, a clip lands near 1 Mbps.
    public static let videoBitrate = 975_000
    public static let videoFrameRate = 15
    public static let audioBitrate = 64_000
    public static let audioSampleRate = 48_000
    public static let audioChannelCount = 2

    public static func fitLongEdge(
        width: Int,
        height: Int,
        maxLongEdge: Int,
        evenDimensions: Bool = false
    ) -> (Int, Int) {
        if width <= 0 || height <= 0 { return (0, 0) }
        let longEdge = max(width, height)
        let scale = longEdge <= maxLongEdge ? 1.0 : Double(maxLongEdge) / Double(longEdge)
        var targetWidth = max(1, Int((Double(width) * scale).rounded()))
        var targetHeight = max(1, Int((Double(height) * scale).rounded()))
        if evenDimensions {
            targetWidth = even(targetWidth)
            targetHeight = even(targetHeight)
        }
        return (targetWidth, targetHeight)
    }

    private static func even(_ value: Int) -> Int {
        let safe = max(2, value)
        return safe % 2 == 0 ? safe : safe - 1
    }
}
