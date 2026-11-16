import Foundation

public enum MediaKind: String, Sendable {
    case photo
    case video
    case pdf
    case receipt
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
    public let receiptCount: Int
    public let customerAddress: String
    public let status: String?

    public var id: String { folder.path }

    public init(
        folder: URL,
        workOrder: String,
        customerName: String,
        cityState: String,
        updatedAt: Date,
        photoCount: Int,
        videoCount: Int,
        pdfCount: Int,
        receiptCount: Int = 0,
        customerAddress: String = "",
        status: String? = nil
    ) {
        self.folder = folder
        self.workOrder = workOrder
        self.customerName = customerName
        self.cityState = cityState
        self.updatedAt = updatedAt
        self.photoCount = photoCount
        self.videoCount = videoCount
        self.pdfCount = pdfCount
        self.receiptCount = receiptCount
        self.customerAddress = customerAddress
        self.status = status
    }
}

public struct JobStore: Sendable {
    public static let photos = "Photos"
    public static let videos = "Videos"
    public static let pdfs = "PDFs"
    public static let jobJSON = "job.json"
    public static let checklistJSON = "checklist.json"
    public static let materialsJSON = "materials.json"
    public static let receiptsJSON = "receipts.json"
    public static let equipmentJSON = "equipment.json"
    public static let receipts = "Receipts"
    public static let clientSignature = "client_signature.png"
    public static let technicianSignature = "technician_signature.png"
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
            let draft = JobDraft(
                workOrder: folderName,
                folderName: folderName,
                reportDate: todayLabel(),
                status: JobStatuses.inProgress
            ).normalized()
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
        let dest = folder.appendingPathComponent(Self.jobJSON)
        let previous = try? Data(contentsOf: dest)
        let data = try JobCodec.encode(draft, previous: previous)
        let tmp = folder.appendingPathComponent(Self.jobJSON + ".tmp")
        try data.write(to: tmp, options: .atomic)
        try replaceFile(dest, with: tmp)
    }

    public func listJobs() -> [JobSummary] {
        Self.sorted(jobFolders().map { summary(for: $0) })
    }

    /// Every job folder, in no particular order.
    public func jobFolders() -> [URL] {
        guard let children = try? fileManager.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }
        return children.filter { isManagedJobFolder($0) }
    }

    /// What a Jobs card shows for one job. Reads job.json and counts the job's files.
    public func summary(for folder: URL) -> JobSummary {
        let draft = (try? read(folder: folder)) ?? JobDraft(workOrder: folder.lastPathComponent, folderName: folder.lastPathComponent)
        return JobSummary(
            folder: folder,
            workOrder: draft.workOrder.isEmpty ? folder.lastPathComponent : draft.workOrder,
            customerName: draft.customerName,
            cityState: draft.cityState,
            updatedAt: latestActivity(folder),
            photoCount: fileCount(folder.appendingPathComponent(Self.photos)),
            videoCount: fileCount(folder.appendingPathComponent(Self.videos)),
            pdfCount: fileCount(folder.appendingPathComponent(Self.pdfs)),
            receiptCount: fileCount(folder.appendingPathComponent(Self.receipts)),
            customerAddress: draft.customerAddress,
            status: draft.status
        )
    }

    /// Newest activity first, so a long list opens on the jobs touched recently.
    public static func sorted(_ jobs: [JobSummary]) -> [JobSummary] {
        jobs.sorted { left, right in
            if left.updatedAt != right.updatedAt { return left.updatedAt > right.updatedAt }
            return left.workOrder.lowercased() < right.workOrder.lowercased()
        }
    }

    /// Changes when any file in the job changes. Nil when it can't be worked out, and then
    /// the job has to be read in full. The Imported folder is walked all the way down because
    /// moving a file out of an import changes only the folder it sat in.
    public func jobStamp(_ folder: URL) -> String? {
        let keys: [URLResourceKey] = [.isDirectoryKey, .contentModificationDateKey]
        func entry(_ url: URL, name: String) -> FolderEntry {
            let values = try? url.resourceValues(forKeys: Set(keys))
            return FolderEntry(
                name: name,
                isDir: values?.isDirectory ?? false,
                modified: values?.contentModificationDate?.timeIntervalSince1970
            )
        }
        guard let children = try? fileManager.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: []) else {
            return nil
        }
        let entries = children.map { entry($0, name: $0.lastPathComponent) }
        var archive: [FolderEntry] = []
        let imported = folder.appendingPathComponent("Imported", isDirectory: true)
        if entries.contains(where: { $0.isDir && $0.name == "Imported" }) {
            guard let walker = fileManager.enumerator(at: imported, includingPropertiesForKeys: keys, options: []) else {
                return nil
            }
            let base = imported.standardizedFileURL.path
            for case let url as URL in walker {
                let path = url.standardizedFileURL.path
                let relative = path.hasPrefix(base) ? String(path.dropFirst(base.count)) : path
                let found = entry(url, name: relative)
                // Folders show files coming and going. review.json is the one file saved in place.
                if found.isDir || url.lastPathComponent == "review.json" { archive.append(found) }
            }
        }
        return JobListCache.stamp(
            folderModified: modified(folder).timeIntervalSince1970,
            children: entries,
            archive: archive
        )
    }

    public func listMedia(folder: URL) -> [SavedFile] {
        var files: [SavedFile] = []
        files += media(in: folder.appendingPathComponent(Self.photos), kind: .photo)
        files += media(in: folder.appendingPathComponent(Self.videos), kind: .video)
        files += media(in: folder.appendingPathComponent(Self.pdfs), kind: .pdf)
        files += media(in: folder.appendingPathComponent(Self.receipts), kind: .receipt)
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

    /// Copies PDFs picked on the phone into the job's PDFs folder, unchanged. A name already in
    /// the folder gets " (2)" and so on, so nothing is replaced.
    public func addPdfs(folder: URL, from urls: [URL]) -> (saved: Int, notPdf: Int, failed: Int) {
        let directory = folder.appendingPathComponent(Self.pdfs, isDirectory: true)
        try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        var saved = 0
        var notPdf = 0
        var failed = 0
        for url in urls {
            // A file picked from another app has to be unlocked while it is read.
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let handle = try? FileHandle(forReadingFrom: url) else {
                failed += 1
                continue
            }
            let head = (try? handle.read(upToCount: 1024)) ?? Data()
            try? handle.close()
            guard AddedPdf.looksLikePdf(head) else {
                notPdf += 1
                continue
            }
            let destination = uniqueFile(in: directory, fileName: AddedPdf.fileName(url.lastPathComponent))
            do {
                try fileManager.copyItem(at: url, to: destination)
                saved += 1
            } catch {
                try? fileManager.removeItem(at: destination)
                failed += 1
            }
        }
        return (saved, notPdf, failed)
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

    public func readChecklist(folder: URL) -> [ChecklistItem] {
        readJSON(folder.appendingPathComponent(Self.checklistJSON), backup: "checklist.json.bak") { data in
            try JobCodec.decodeChecklist(data)
        } ?? []
    }

    public func writeChecklist(_ items: [ChecklistItem], to folder: URL) throws {
        try writeJSON(try JobCodec.encodeChecklist(items), name: Self.checklistJSON, in: folder)
    }

    public func readMaterials(folder: URL) -> MaterialsFile {
        readJSON(folder.appendingPathComponent(Self.materialsJSON), backup: "materials.json.bak") { data in
            try JobCodec.decodeMaterials(data)
        } ?? MaterialsFile()
    }

    public func writeMaterials(_ file: MaterialsFile, to folder: URL) throws {
        try writeJSON(try JobCodec.encodeMaterials(file), name: Self.materialsJSON, in: folder)
    }

    public func readReceipts(folder: URL) -> [ReceiptEntry] {
        readJSON(folder.appendingPathComponent(Self.receiptsJSON), backup: "receipts.json.bak") { data in
            try JobCodec.decodeReceipts(data)
        } ?? []
    }

    public func writeReceipts(_ entries: [ReceiptEntry], to folder: URL) throws {
        try writeJSON(try JobCodec.encodeReceipts(entries), name: Self.receiptsJSON, in: folder)
    }

    public func readEquipment(folder: URL) -> [EquipmentItem] {
        readJSON(folder.appendingPathComponent(Self.equipmentJSON), backup: "equipment.json.bak") { data in
            try JobCodec.decodeEquipment(data)
        } ?? []
    }

    public func writeEquipment(_ items: [EquipmentItem], to folder: URL) throws {
        try writeJSON(try JobCodec.encodeEquipment(items), name: Self.equipmentJSON, in: folder)
    }

    public func hasSignatures(in folder: URL) -> Bool {
        let client = folder.appendingPathComponent(Self.clientSignature)
        let technician = folder.appendingPathComponent(Self.technicianSignature)
        return fileManager.fileExists(atPath: client.path) && fileManager.fileExists(atPath: technician.path)
    }

    public func saveSignatures(client: Data, technician: Data, in folder: URL) throws {
        try writeData(client, name: Self.clientSignature, in: folder)
        try writeData(technician, name: Self.technicianSignature, in: folder)
    }

    public func rename(_ file: URL, in folder: URL, to requested: String) throws -> URL {
        let resolvedFile = file.standardizedFileURL.resolvingSymlinksInPath()
        let resolvedFolder = folder.standardizedFileURL.resolvingSymlinksInPath()
        guard resolvedFile.path.hasPrefix(resolvedFolder.path + "/") else { throw JobStoreError.outsideJob }
        let name = resolvedFile.lastPathComponent
        if isProtected(name) { throw JobStoreError.protectedFile }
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
        if isProtected(name) { throw JobStoreError.protectedFile }
        try fileManager.removeItem(at: resolvedFile)
    }

    public func directory(for kind: MediaKind, in folder: URL) -> URL {
        switch kind {
        case .photo: return folder.appendingPathComponent(Self.photos, isDirectory: true)
        case .video: return folder.appendingPathComponent(Self.videos, isDirectory: true)
        case .pdf: return folder.appendingPathComponent(Self.pdfs, isDirectory: true)
        case .receipt: return folder.appendingPathComponent(Self.receipts, isDirectory: true)
        }
    }

    private func isProtected(_ name: String) -> Bool {
        if name.hasPrefix(".") || name.hasSuffix(".bak") { return true }
        switch name {
        case Self.jobJSON, Self.checklistJSON, Self.materialsJSON, Self.receiptsJSON, Self.equipmentJSON, Self.clientSignature, Self.technicianSignature:
            return true
        default:
            return false
        }
    }

    private func latestActivity(_ folder: URL) -> Date {
        var latest = Date.distantPast
        let names = [Self.jobJSON, Self.checklistJSON, Self.materialsJSON, Self.receiptsJSON, Self.equipmentJSON, Self.clientSignature, Self.technicianSignature]
        for name in names {
            latest = max(latest, modified(folder.appendingPathComponent(name)))
        }
        for name in [Self.photos, Self.videos, Self.receipts, Self.pdfs] {
            latest = max(latest, modified(folder.appendingPathComponent(name)))
        }
        latest = max(latest, modified(folder))
        return latest
    }

    private func modified(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    }

    private func readJSON<T>(_ url: URL, backup: String, decode: (Data) throws -> T) -> T? {
        guard fileManager.fileExists(atPath: url.path), let data = try? Data(contentsOf: url) else { return nil }
        do {
            return try decode(data)
        } catch {
            let copy = url.deletingLastPathComponent().appendingPathComponent(backup)
            try? fileManager.removeItem(at: copy)
            try? fileManager.copyItem(at: url, to: copy)
            return nil
        }
    }

    private func writeJSON(_ data: Data, name: String, in folder: URL) throws {
        try ensureChildren(folder)
        try writeData(data, name: name, in: folder)
    }

    private func writeData(_ data: Data, name: String, in folder: URL) throws {
        let dest = folder.appendingPathComponent(name)
        if fileManager.fileExists(atPath: dest.path) {
            let bak = folder.appendingPathComponent(name + ".bak")
            try? fileManager.removeItem(at: bak)
            try? fileManager.copyItem(at: dest, to: bak)
        }
        let tmp = folder.appendingPathComponent(name + ".tmp")
        try data.write(to: tmp, options: .atomic)
        try replaceFile(dest, with: tmp)
    }

    /// Replaces `dest` with `tmp`. On iOS this is an atomic replace. A broken
    /// `replaceItemAt` can copy the old bytes onto `tmp`, delete `dest`, and
    /// then throw, so the new bytes are kept in memory and written back.
    private func replaceFile(_ dest: URL, with tmp: URL) throws {
        if !fileManager.fileExists(atPath: dest.path) {
            try fileManager.moveItem(at: tmp, to: dest)
            return
        }
        let newData = try Data(contentsOf: tmp)
        do {
            _ = try fileManager.replaceItemAt(dest, withItemAt: tmp)
        } catch {
            if fileManager.fileExists(atPath: dest.path) {
                throw error
            }
            try newData.write(to: dest)
            if fileManager.fileExists(atPath: tmp.path) {
                try? fileManager.removeItem(at: tmp)
            }
        }
    }

    private func ensureChildren(_ folder: URL) throws {
        for name in [Self.photos, Self.videos, Self.receipts, Self.pdfs] {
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
    case protectedFile

    public var errorDescription: String? {
        switch self {
        case .missingFolder: return "That job folder is missing."
        case .refusingToDelete: return "That folder is not a job this app created."
        case .outsideJob: return "That file is not inside this job."
        case .badName: return "Enter a file name."
        case .collision(let name): return "A file named \(name) is already in this job."
        case .protectedFile: return "That file stays with the job."
        }
    }
}
