import Foundation
import ZIPFoundation

public enum JobZipError: Error, Equatable {
    case rejected(String)
}

public struct ZipLayout: Equatable, Sendable {
    public var names: [String]
    public var jobJSON: Data?
}

public enum JobZip {
    /// Writes a deflated zip whose top folder is the work-order folder.
    /// Imported, Apple junk, and half-written .tmp files are left out.
    /// Each entry keeps the file's modification date.
    public static func exportJob(folder: URL, to dest: URL) throws {
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: dest.path) {
            try fileManager.removeItem(at: dest)
        }
        try fileManager.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
        let archive: Archive
        do {
            archive = try Archive(url: dest, accessMode: .create)
        } catch {
            throw JobZipError.rejected(JobImportRules.damaged)
        }
        let root = folder.lastPathComponent
        // The phone can hand back the same folder as /var/... or /private/var/..., so both
        // sides are resolved before one is cut off the front of the other. Without this a
        // file could be zipped as "private/job.json" and the other phone would not find it.
        let folderPath = folder.resolvingSymlinksInPath().path
        var paths: [(String, URL, Bool, Date)] = []
        if let enumerator = fileManager.enumerator(
            at: folder,
            includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey],
            options: []
        ) {
            for case let url as URL in enumerator {
                let base = url.lastPathComponent
                if base == ".DS_Store" || base.hasPrefix("._") || base.hasSuffix(".tmp") { continue }
                let filePath = url.resolvingSymlinksInPath().path
                guard filePath.hasPrefix(folderPath + "/") else { continue }
                let relative = String(filePath.dropFirst(folderPath.count))
                    .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                if relative == JobImportRules.archiveDir || relative.hasPrefix(JobImportRules.archiveDir + "/") {
                    enumerator.skipDescendants()
                    continue
                }
                if relative.isEmpty { continue }
                let values = try url.resourceValues(forKeys: [.isDirectoryKey, .contentModificationDateKey])
                let isDir = values.isDirectory ?? false
                let name = root + "/" + relative + (isDir ? "/" : "")
                paths.append((name, url, isDir, values.contentModificationDate ?? Date()))
            }
        }
        if !paths.contains(where: { $0.0 == root + "/" }) {
            paths.insert((root + "/", folder, true, Date()), at: 0)
        }
        paths.sort { $0.0 < $1.0 }
        for item in paths {
            if item.2 {
                try archive.addEntry(
                    with: item.0,
                    type: .directory,
                    uncompressedSize: Int64(0),
                    modificationDate: item.3,
                    provider: { _, _ in Data() }
                )
            } else {
                try archive.addEntry(with: item.0, fileURL: item.1, compressionMethod: .deflate)
            }
        }
    }

    /// A flat zip of already-named files, used for Receipts.zip.
    public static func exportNamed(files: [(String, URL)], to dest: URL) throws {
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: dest.path) {
            try fileManager.removeItem(at: dest)
        }
        let archive: Archive
        do {
            archive = try Archive(url: dest, accessMode: .create)
        } catch {
            throw JobZipError.rejected(JobImportRules.damaged)
        }
        for file in files {
            try archive.addEntry(with: file.0, fileURL: file.1, compressionMethod: .deflate)
        }
    }

    /// Two passes: check the archive, then write only allowed job files.
    public static func readLayout(_ zipURL: URL) throws -> ZipLayout {
        let archive: Archive
        do {
            archive = try Archive(url: zipURL, accessMode: .read)
        } catch {
            throw JobZipError.rejected(magicSaysZip(zipURL) ? JobImportRules.damaged : JobImportRules.notZip)
        }
        var names: [String] = []
        var jobJSON: Data?
        var entries = 0
        var uncompressed: Int64 = 0
        var consumed: Int64 = 0
        for entry in archive {
            entries += 1
            if entries > JobImportRules.maxEntries { throw JobZipError.rejected(JobImportRules.tooLarge) }
            guard let normalized = normalizeZipEntry(entry.path) else {
                throw JobZipError.rejected(JobImportRules.unsafe)
            }
            let declared = Int64(entry.uncompressedSize)
            if declared > JobImportRules.maxUncompressed || (declared > 0 && uncompressed > JobImportRules.maxUncompressed - declared) {
                throw JobZipError.rejected(JobImportRules.tooLarge)
            }
            uncompressed += declared
            consumed += Int64(entry.compressedSize)
            if exceedsZipRatio(uncompressed: uncompressed, consumed: max(consumed, 1)) && declared > 0 && consumed > 0 && uncompressed > consumed * Int64(JobImportRules.maxRatio) {
                throw JobZipError.rejected(JobImportRules.tooLarge)
            }
            names.append(entry.type == .directory && !normalized.hasSuffix("/") ? normalized + "/" : normalized)
            if entry.type == .file && normalized.hasSuffix("job.json") {
                var data = Data()
                do {
                    _ = try archive.extract(entry) { data.append($0) }
                } catch {
                    throw JobZipError.rejected(JobImportRules.damaged)
                }
                if jobJSON == nil || normalized.split(separator: "/").count <= 2 {
                    jobJSON = data
                }
            }
        }
        if names.isEmpty { throw JobZipError.rejected(JobImportRules.damaged) }
        if jobJSON == nil { throw JobZipError.rejected(JobImportRules.notJob) }
        return ZipLayout(names: names.sorted(), jobJSON: jobJSON)
    }

    public static func importAllowed(from zipURL: URL, into folder: URL, freeBytes: Int64) throws -> Int {
        let layout = try readLayout(zipURL)
        let uncompressed = try declaredUncompressed(zipURL)
        if !enoughFreeSpace(usableBytes: freeBytes, uncompressed: uncompressed) {
            throw JobZipError.rejected(JobImportRules.noSpace)
        }
        let archive = try Archive(url: zipURL, accessMode: .read)
        let prefix = singleTopFolder(layout.names)
        var written = 0
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        for entry in archive {
            guard entry.type == .file, let normalized = normalizeZipEntry(entry.path) else { continue }
            guard let relative = relativeToRoot(normalized, prefix: prefix), isAllowedJobPath(relative) else { continue }
            let dest = folder.appendingPathComponent(relative)
            try fileManager.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            var data = Data()
            _ = try archive.extract(entry) { data.append($0) }
            try data.write(to: dest, options: .atomic)
            if let modified = entry.fileAttributes[.modificationDate] as? Date {
                try? fileManager.setAttributes([.modificationDate: modified], ofItemAtPath: dest.path)
            }
            written += 1
        }
        return written
    }

    private static func declaredUncompressed(_ zipURL: URL) throws -> Int64 {
        let archive = try Archive(url: zipURL, accessMode: .read)
        return archive.reduce(Int64(0)) { $0 + Int64($1.uncompressedSize) }
    }

    private static func magicSaysZip(_ url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        let magic = try? handle.read(upToCount: 2)
        return magic == Data([0x50, 0x4B])
    }

    public static func singleTopFolder(_ names: [String]) -> String? {
        let tops = Set(names.compactMap { name -> String? in
            let trimmed = name.hasSuffix("/") ? String(name.dropLast()) : name
            return trimmed.split(separator: "/").first.map(String.init)
        })
        return tops.count == 1 ? tops.first : nil
    }

    public static func relativeToRoot(_ path: String, prefix: String?) -> String? {
        let parts = path.split(separator: "/").map(String.init)
        guard let prefix else { return parts.joined(separator: "/") }
        guard parts.first == prefix else { return nil }
        return parts.dropFirst().joined(separator: "/")
    }

    public static func isAllowedJobPath(_ relative: String) -> Bool {
        let parts = relative.split(separator: "/").map(String.init)
        if parts.isEmpty || parts.contains(where: { $0 == "." || $0 == ".." }) { return false }
        if parts.count == 1 {
            let name = parts[0]
            if name.hasPrefix(".") && name != ".nomedia" { return false }
            return [
                "job.json", "checklist.json", "materials.json", "receipts.json", "equipment.json",
                "client_signature.png", "technician_signature.png", ".nomedia",
            ].contains(name)
        }
        if parts.count == 2, ["Photos", "Videos", "Receipts", "PDFs"].contains(parts[0]) {
            let ext = parts[1].split(separator: ".").last.map { $0.lowercased() } ?? ""
            return ["jpg", "jpeg", "png", "mp4", "pdf"].contains(ext)
        }
        return false
    }
}
