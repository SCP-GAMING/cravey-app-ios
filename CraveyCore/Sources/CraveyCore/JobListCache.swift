import Foundation

/// One child of a folder, as the job list sees it.
public struct FolderEntry: Equatable, Sendable {
    public let name: String
    public let isDir: Bool
    /// Seconds since 1970, or nil when the change time could not be read.
    public let modified: Double?

    public init(name: String, isDir: Bool, modified: Double?) {
        self.name = name
        self.isDir = isDir
        self.modified = modified
    }
}

/// Keeps the Jobs list fast when there are many jobs. A job is read again only when its stamp
/// changes. The stamp comes from a listing of the job folder, so an unchanged job costs one
/// folder read however many photos it holds.
public enum JobListCache {
    /// Jobs shown before the "Older jobs" row.
    public static let recentCount = 5

    /// Changes whenever a file in the job is added, removed, renamed, or saved.
    /// Nil means the change times can't be trusted, so the job is read in full.
    public static func stamp(folderModified: Double?, children: [FolderEntry], archive: [FolderEntry]) -> String? {
        guard let folderModified, folderModified > 0 else { return nil }
        var out = String(format: "%.6f", folderModified)
        for (prefix, entries) in [("", children), ("@", archive)] {
            for entry in entries.sorted(by: { $0.name < $1.name }) {
                if entry.name.hasPrefix(".") || entry.name.hasSuffix(".tmp") { continue }
                guard let modified = entry.modified, modified > 0 else { return nil }
                out += "|" + prefix + entry.name + (entry.isDir ? "/" : ":") + String(format: "%.6f", modified)
            }
        }
        return out
    }

    /// The first `recentCount` jobs, then the rest. Nothing is held back when `collapse` is false.
    public static func split<T>(_ jobs: [T], collapse: Bool) -> (recent: [T], older: [T]) {
        guard collapse, jobs.count > recentCount else { return (jobs, []) }
        return (Array(jobs.prefix(recentCount)), Array(jobs.dropFirst(recentCount)))
    }
}
