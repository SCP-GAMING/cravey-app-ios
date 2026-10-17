import Foundation

public enum MediaKind: String, Sendable {
    case photo
    case video
    case pdf
}

public struct SavedFile: Identifiable, Equatable, Sendable {
    public let url: URL
    public let kind: MediaKind
    public var id: String { url.path }
    public var name: String { url.lastPathComponent }

    public init(url: URL, kind: MediaKind) {
        self.url = url
        self.kind = kind
    }
}

public struct JobSummary: Identifiable, Equatable, Sendable {
    public let folder: URL
    public let workOrder: String
    public let customerName: String
    public let cityState: String
    public let updatedAt: Date
    public let photoCount: Int
    public let videoCount: Int
    public let pdfCount: Int

    public var id: String { folder.path }

    public init(
        folder: URL,
        workOrder: String,
        customerName: String,
        cityState: String,
        updatedAt: Date,
        photoCount: Int,
        videoCount: Int,
        pdfCount: Int
    ) {
        self.folder = folder
        self.workOrder = workOrder
        self.customerName = customerName
        self.cityState = cityState
        self.updatedAt = updatedAt
        self.photoCount = photoCount
        self.videoCount = videoCount
        self.pdfCount = pdfCount
    }
}

public struct JobStore: Sendable {
    public static let photos = "Photos"
    public static let videos = "Videos"
    public static let pdfs = "PDFs"
    public static let jobJSON = "job.json"
    public static let currentJobKey = "current_job_path"

    public let root: URL
    private let fileManager: FileManager

    public init(root: URL, fileManager: FileManager = .default) {
        self.root = root
        self.fileManager = fileManager
    }

    public func prepareRoot() throws {
        try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
    }

    public func findJob(folderName: String) -> URL? {
        let folder = root.appendingPathComponent(folderName, isDirectory: true)
        var isDir: ObjCBool = false
        guard fileManager.fileExists(atPath: folder.path, isDirectory: &isDir), isDir.boolValue else { return nil }
        return folder
    }

    public func createJob(folderName: String) throws -> URL {
        try prepareRoot()
        let folder = root.appendingPathComponent(folderName, isDirectory: true)
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        try ensureChildren(folder)
        let json = folder.appendingPathComponent(Self.jobJSON)
        if !fileManager.fileExists(atPath: json.path) {
            let draft = JobDraft(workOrder: folderName, folderName: folderName, reportDate: todayLabel()).normalized()
            try write(draft, to: folder)
        }
        return folder
    }

    public func read(folder: URL) throws -> JobDraft {
        var isDir: ObjCBool = false
        guard fileManager.fileExists(atPath: folder.path, isDirectory: &isDir), isDir.boolValue else {
            throw JobStoreError.missingFolder
        }
        try ensureChildren(folder)
        let json = folder.appendingPathComponent(Self.jobJSON)
        guard fileManager.fileExists(atPath: json.path) else {
            return JobDraft(workOrder: folder.lastPathComponent, folderName: folder.lastPathComponent).normalized()
        }
        do {
            let data = try Data(contentsOf: json)
            var draft = try JobCodec.decode(data)
            draft.folderName = folder.lastPathComponent
            return draft.normalized()
        } catch {
            let backup = folder.appendingPathComponent("job.json.bak")
            try? fileManager.removeItem(at: backup)
            try? fileManager.copyItem(at: json, to: backup)
            return JobDraft(workOrder: folder.lastPathComponent, folderName: folder.lastPathComponent).normalized()
        }
    }

    public func write(_ draft: JobDraft, to folder: URL) throws {
        try ensureChildren(folder)
        let data = try JobCodec.encode(draft)
        let dest = folder.appendingPathComponent(Self.jobJSON)
        let tmp = folder.appendingPathComponent(Self.jobJSON + ".tmp")
        try data.write(to: tmp, options: .atomic)
        if fileManager.fileExists(atPath: dest.path) {
            _ = try fileManager.replaceItemAt(dest, withItemAt: tmp)
        } else {
            try fileManager.moveItem(at: tmp, to: dest)
        }
    }

    public func listJobs() -> [JobSummary] {
        guard let children = try? fileManager.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }
        var jobs: [JobSummary] = []
        for folder in children {
            guard isManagedJobFolder(folder) else { continue }
            let draft = (try? read(folder: folder)) ?? JobDraft(workOrder: folder.lastPathComponent, folderName: folder.lastPathComponent)
            let json = folder.appendingPathComponent(Self.jobJSON)
            let updated = (try? json.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
                ?? (try? folder.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
                ?? .distantPast
            jobs.append(JobSummary(
                folder: folder,
                workOrder: draft.workOrder.isEmpty ? folder.lastPathComponent : draft.workOrder,
                customerName: draft.customerName,
                cityState: draft.cityState,
                updatedAt: updated,
                photoCount: fileCount(folder.appendingPathComponent(Self.photos)),
                videoCount: fileCount(folder.appendingPathComponent(Self.videos)),
                pdfCount: fileCount(folder.appendingPathComponent(Self.pdfs))
            ))
        }
        return jobs.sorted { left, right in
            if left.updatedAt != right.updatedAt { return left.updatedAt > right.updatedAt }
            return left.workOrder.lowercased() < right.workOrder.lowercased()
        }
    }

    public func listMedia(folder: URL) -> [SavedFile] {
        var files: [SavedFile] = []
        files += media(in: folder.appendingPathComponent(Self.photos), kind: .photo)
        files += media(in: folder.appendingPathComponent(Self.videos), kind: .video)
        files += media(in: folder.appendingPathComponent(Self.pdfs), kind: .pdf)
        return files
    }

    public func isManagedJobFolder(_ folder: URL) -> Bool {
        let rootURL = root.standardizedFileURL.resolvingSymlinksInPath()
        let target = folder.standardizedFileURL.resolvingSymlinksInPath()
        let name = target.lastPathComponent
        if name.hasPrefix(".") || name == "." || name == ".." { return false }
        guard target.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath() == rootURL else {
            return false
        }
        var isDir: ObjCBool = false
        return fileManager.fileExists(atPath: target.path, isDirectory: &isDir) && isDir.boolValue
    }

    public func deleteJob(_ folder: URL) throws {
        guard isManagedJobFolder(folder) else { throw JobStoreError.refusingToDelete }
        try fileManager.removeItem(at: folder)
    }

    public func uniqueFile(in directory: URL, fileName: String) -> URL {
        let safe = WorkOrderNames.safeFileName(fileName, fallback: "file")
        let first = directory.appendingPathComponent(safe)
        if !fileManager.fileExists(atPath: first.path) { return first }
        let ext = (safe as NSString).pathExtension
        let stem = (safe as NSString).deletingPathExtension
        var n = 2
        while n < 10_000 {
            let name = ext.isEmpty ? "\(stem) (\(n))" : "\(stem) (\(n)).\(ext)"
            let candidate = directory.appendingPathComponent(name)
            if !fileManager.fileExists(atPath: candidate.path) { return candidate }
            n += 1
        }
        return directory.appendingPathComponent(safe)
    }

    public func rename(_ file: URL, in folder: URL, to requested: String) throws -> URL {
        let resolvedFile = file.standardizedFileURL.resolvingSymlinksInPath()
        let resolvedFolder = folder.standardizedFileURL.resolvingSymlinksInPath()
        guard resolvedFile.path.hasPrefix(resolvedFolder.path + "/") else { throw JobStoreError.outsideJob }
        let name = resolvedFile.lastPathComponent
        if name == Self.jobJSON || name == "job.json.bak" || name.hasPrefix(".") {
            throw JobStoreError.outsideJob
        }
        guard let newName = renamedFileName(originalName: name, requested: requested) else {
            throw JobStoreError.badName
        }
        let dest = resolvedFile.deletingLastPathComponent().appendingPathComponent(newName)
        if dest.standardizedFileURL.resolvingSymlinksInPath() == resolvedFile { return resolvedFile }
        if fileManager.fileExists(atPath: dest.path) {
            throw JobStoreError.collision(newName)
        }
        try fileManager.moveItem(at: resolvedFile, to: dest)
        return dest
    }

    public func deleteFile(_ file: URL, in folder: URL) throws {
        let resolvedFile = file.standardizedFileURL.resolvingSymlinksInPath()
        let resolvedFolder = folder.standardizedFileURL.resolvingSymlinksInPath()
        guard resolvedFile.path.hasPrefix(resolvedFolder.path + "/") else { throw JobStoreError.outsideJob }
        let name = resolvedFile.lastPathComponent
        if name == Self.jobJSON || name == ".nomedia" || name == "job.json.bak" { throw JobStoreError.outsideJob }
        try fileManager.removeItem(at: resolvedFile)
    }

    public func directory(for kind: MediaKind, in folder: URL) -> URL {
        switch kind {
        case .photo: return folder.appendingPathComponent(Self.photos, isDirectory: true)
        case .video: return folder.appendingPathComponent(Self.videos, isDirectory: true)
        case .pdf: return folder.appendingPathComponent(Self.pdfs, isDirectory: true)
        }
    }

    private func ensureChildren(_ folder: URL) throws {
        for name in [Self.photos, Self.videos, Self.pdfs] {
            try fileManager.createDirectory(at: folder.appendingPathComponent(name, isDirectory: true), withIntermediateDirectories: true)
        }
        let nomedia = folder.appendingPathComponent(".nomedia")
        if !fileManager.fileExists(atPath: nomedia.path) {
            fileManager.createFile(atPath: nomedia.path, contents: Data())
        }
    }

    private func fileCount(_ directory: URL) -> Int {
        media(in: directory, kind: .photo).count
    }

    private func media(in directory: URL, kind: MediaKind) -> [SavedFile] {
        guard let urls = try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else { return [] }
        return urls
            .filter { url in
                var isDir: ObjCBool = false
                let exists = fileManager.fileExists(atPath: url.path, isDirectory: &isDir)
                return exists && !isDir.boolValue && !url.lastPathComponent.hasSuffix(".tmp")
            }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            .map { SavedFile(url: $0, kind: kind) }
    }
}

public enum JobStoreError: LocalizedError, Equatable {
    case missingFolder
    case refusingToDelete
    case outsideJob
    case badName
    case collision(String)

    public var errorDescription: String? {
        switch self {
        case .missingFolder: return "That job folder is missing."
        case .refusingToDelete: return "That folder is not a job this app created."
        case .outsideJob: return "That file is not inside this job."
        case .badName: return "Enter a file name."
        case .collision(let name): return "A file named \(name) is already in this job."
        }
    }
}
