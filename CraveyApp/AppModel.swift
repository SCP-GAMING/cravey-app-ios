import CraveyCore
import Foundation
import SwiftUI
import UIKit

@MainActor
final class AppModel: ObservableObject {
    @Published var path = NavigationPath()
    @Published var jobs: [JobSummary] = []
    @Published var draft = JobDraft()
    @Published var media: [SavedFile] = []
    @Published var busy: String?
    @Published var alertMessage: String?
    @Published var notice: String?
    @Published var selected: Set<String> = []
    @Published var jobPendingDelete: JobSummary?
    @Published var filePendingDelete: SavedFile?
    @Published var filePendingRename: SavedFile?
    @Published var renameText = ""
    @Published var sharePayload: SharePayload?
    @Published var previewURL: URL?
    @Published var checklist: [ChecklistItem] = []
    @Published var materials = MaterialsFile()
    @Published var signaturesSaved = false
    @Published var hidesCompanyLine = false
    @Published var confirmSelectedDelete = false

    let store: JobStore
    private var folder: URL?
    private var saveTask: Task<Void, Never>?
    private var checklistTask: Task<Void, Never>?
    private var materialsTask: Task<Void, Never>?
    private var saveToken = 0
    private var checklistToken = 0
    private var materialsToken = 0
    private let defaults: UserDefaults

    init(store: JobStore? = nil, defaults: UserDefaults = .standard) {
        if let store {
            self.store = store
        } else {
            let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            self.store = JobStore(root: documents.appendingPathComponent("FieldJobKit", isDirectory: true))
        }
        self.defaults = defaults
    }

    var folderURL: URL? { folder }

    func resumeLastJobIfNeeded() {
        refreshJobs()
        guard path.isEmpty, let saved = defaults.string(forKey: JobStore.currentJobKey) else { return }
        let url = URL(fileURLWithPath: saved)
        guard store.isManagedJobFolder(url) else { return }
        open(folder: url)
    }

    func refreshJobs() {
        jobs = store.listJobs()
    }

    func startJob(_ raw: String) {
        guard busy == nil else { return }
        guard let name = WorkOrderNames.sanitize(raw) else {
            alertMessage = "Enter a work order number using letters, numbers, spaces, or dashes."
            return
        }
        do {
            let existing = store.findJob(folderName: name)
            let opened = try existing ?? store.createJob(folderName: name)
            open(folder: opened)
            notice = existing == nil ? "Job folder created." : "Opened the existing job."
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    func openExisting(_ summary: JobSummary) {
        guard busy == nil else { return }
        open(folder: summary.folder)
    }

    func goHome() {
        flushSave()
        selected = []
        path = NavigationPath()
        refreshJobs()
    }

    func openWorkOrder() { path.append(Route.workOrder) }
    func openRewrite() { path.append(Route.rewrite) }
    func openChecklist() { path.append(Route.checklist) }
    func openMaterials() { path.append(Route.materials) }
    func openSignatures() { path.append(Route.signatures) }
    func openLegal() { path.append(Route.legal) }

    func updateDraft(_ mutate: (inout JobDraft) -> Void) {
        mutate(&draft)
        scheduleSave()
    }

    func generateWorkOrder() {
        generate(label: "Creating the work order PDF…") { folder, snapshot, logo in
            try PdfDocuments.writeWorkOrder(draft: snapshot, folder: folder, logo: logo)
        }
    }

    func generateRewrite() {
        generate(label: "Creating the rewrite PDF…") { folder, snapshot, logo in
            try PdfDocuments.writeRewrite(draft: snapshot, folder: folder, logo: logo)
        }
    }

    func generateChecklist() {
        generate(label: "Creating the checklist PDF…") { folder, snapshot, logo in
            let items = self.store.readChecklist(folder: folder)
            return try PdfDocuments.writeChecklist(draft: snapshot, folder: folder, logo: logo, items: items)
        }
    }

    func generateMaterials() {
        generate(label: "Creating the materials PDF…") { folder, snapshot, logo in
            let file = self.store.readMaterials(folder: folder)
            return try PdfDocuments.writeMaterials(draft: snapshot, folder: folder, logo: logo, materials: file)
        }
    }

    func addChecklistItem(_ raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        checklist.append(ChecklistItem(id: UUID().uuidString, text: text))
        scheduleChecklist()
    }

    func toggleChecklist(_ id: String) {
        checklist = checklist.map { item in
            guard item.id == id else { return item }
            var copy = item
            copy.done.toggle()
            return copy
        }
        scheduleChecklist()
    }

    func updateChecklistText(_ id: String, _ text: String) {
        checklist = checklist.map { item in
            guard item.id == id else { return item }
            var copy = item
            copy.text = text
            return copy
        }
        scheduleChecklist()
    }

    func removeChecklistItem(_ id: String) {
        checklist.removeAll { $0.id == id }
        scheduleChecklist()
    }

    func addMaterialItem(_ raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        materials.items.append(MaterialItem(id: UUID().uuidString, text: text))
        scheduleMaterials()
    }

    func toggleMaterial(_ id: String) {
        materials.items = materials.items.map { item in
            guard item.id == id else { return item }
            var copy = item
            copy.picked.toggle()
            return copy
        }
        scheduleMaterials()
    }

    func updateMaterialText(_ id: String, _ text: String) {
        materials.items = materials.items.map { item in
            guard item.id == id else { return item }
            var copy = item
            copy.text = text
            return copy
        }
        scheduleMaterials()
    }

    func updateMaterialNotes(_ text: String) {
        materials.notes = text
        scheduleMaterials()
    }

    func removeMaterialItem(_ id: String) {
        materials.items.removeAll { $0.id == id }
        scheduleMaterials()
    }

    func saveSignatures(client: UIImage, technician: UIImage) {
        guard let folder, busy == nil else { return }
        flushSave()
        busy = "Saving signatures…"
        let snapshot = draft
        let logo = UIImage(named: "Logo")
        Task {
            do {
                guard let clientData = client.pngData(), let techData = technician.pngData() else {
                    throw MediaError.failed
                }
                try store.saveSignatures(client: clientData, technician: techData, in: folder)
                _ = try PdfDocuments.writeSignatures(draft: snapshot, folder: folder, logo: logo)
                signaturesSaved = true
                reloadMedia()
                busy = nil
                notice = "Signatures saved. \(snapshot.folderName)_Signatures.pdf is in this job."
                if !path.isEmpty { path.removeLast() }
            } catch {
                busy = nil
                alertMessage = error.localizedDescription
            }
        }
    }

    func importImages(_ images: [UIImage]) {
        guard let folder, busy == nil else { return }
        busy = "Compressing photos…"
        let directory = store.directory(for: .photo, in: folder)
        Task {
            var saved = 0
            var failed = 0
            for image in images {
                guard let data = MediaImport.jpegData(from: image) else {
                    failed += 1
                    continue
                }
                let dest = store.uniqueFile(in: directory, fileName: "photo.jpg")
                do {
                    try data.write(to: dest, options: .atomic)
                    saved += 1
                } catch {
                    failed += 1
                }
            }
            reloadMedia()
            busy = nil
            notice = copySummary(saved: saved, failed: failed, singular: "photo")
        }
    }

    func importVideo(at source: URL) {
        guard let folder, busy == nil else { return }
        let accessed = source.startAccessingSecurityScopedResource()
        let directory = store.directory(for: .video, in: folder)
        let stamp = videoStamp.string(from: Date())
        let dest = store.uniqueFile(in: directory, fileName: compressedVideoStem("VID_\(stamp)") + ".mp4")
        busy = "Compressing video…"
        Task {
            defer { if accessed { source.stopAccessingSecurityScopedResource() } }
            do {
                try await MediaImport.compressVideo(at: source, to: dest) { [weak self] fraction in
                    let percent = Int((fraction * 100).rounded())
                    self?.busy = "Compressing video… \(percent)%"
                }
                reloadMedia()
                busy = nil
                notice = copySummary(saved: 1, failed: 0, singular: "video")
            } catch {
                try? FileManager.default.removeItem(at: dest)
                busy = nil
                alertMessage = error.localizedDescription
            }
        }
    }

    func confirmDeleteJob() {
        guard let summary = jobPendingDelete else { return }
        jobPendingDelete = nil
        do {
            if summary.folder.standardizedFileURL == folder?.standardizedFileURL {
                flushSave()
                folder = nil
                defaults.removeObject(forKey: JobStore.currentJobKey)
                path = NavigationPath()
            }
            try store.deleteJob(summary.folder)
            refreshJobs()
            notice = "Job deleted."
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    func askDeleteSelected() {
        guard !selected.isEmpty else { return }
        confirmSelectedDelete = true
    }

    func confirmDeleteSelected() {
        guard let folder else { return }
        confirmSelectedDelete = false
        let files = media.filter { selected.contains($0.url.path) }
        var removed = 0
        var failed = 0
        for file in files {
            do {
                try store.deleteFile(file.url, in: folder)
                removed += 1
            } catch {
                failed += 1
            }
        }
        selected = []
        reloadMedia()
        if removed > 0 && failed == 0 {
            notice = removed == 1 ? "Deleted 1 file from this job." : "Deleted \(removed) files from this job."
        } else if removed > 0 {
            alertMessage = "Deleted \(removed) files. \(failed) could not be deleted."
        } else {
            alertMessage = "Couldn't delete those files."
        }
    }

    func confirmDeleteFile() {
        guard let file = filePendingDelete, let folder else { return }
        filePendingDelete = nil
        do {
            try store.deleteFile(file.url, in: folder)
            selected.remove(file.url.path)
            reloadMedia()
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    func confirmRename() {
        guard let file = filePendingRename, let folder else { return }
        filePendingRename = nil
        do {
            let updated = try store.rename(file.url, in: folder, to: renameText)
            if selected.remove(file.url.path) != nil {
                selected.insert(updated.path)
            }
            reloadMedia()
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    func toggleSelected(_ file: SavedFile) {
        if selected.contains(file.url.path) {
            selected.remove(file.url.path)
        } else {
            selected.insert(file.url.path)
        }
    }

    func shareSelected() {
        let urls = media.filter { selected.contains($0.url.path) }.map(\.url)
        guard !urls.isEmpty else {
            selected = []
            return
        }
        sharePayload = SharePayload(urls: urls)
    }

    func shareFolder() {
        guard let folder else { return }
        flushSave()
        let dest = FileManager.default.temporaryDirectory.appendingPathComponent("\(folder.lastPathComponent).zip")
        do {
            try ZipArchive.zip(folder: folder, to: dest)
            sharePayload = SharePayload(urls: [dest])
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    func shortPath() -> String {
        guard let folder else { return "" }
        return "On My iPhone / The Cravey App / FieldJobKit / \(folder.lastPathComponent)"
    }

    func absolutePath() -> String { folder?.path ?? "" }

    private func open(folder url: URL) {
        flushSave()
        do {
            draft = try store.read(folder: url)
            checklist = store.readChecklist(folder: url)
            materials = store.readMaterials(folder: url)
            signaturesSaved = store.hasSignatures(in: url)
            folder = url
            defaults.set(url.path, forKey: JobStore.currentJobKey)
            selected = []
            reloadMedia()
            path = NavigationPath()
            path.append(Route.job)
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    private func reloadMedia() {
        guard let folder else {
            media = []
            return
        }
        media = store.listMedia(folder: folder)
        let present = Set(media.map(\.url.path))
        selected = selected.intersection(present)
    }

    private func scheduleSave() {
        saveToken += 1
        let token = saveToken
        let snapshot = draft
        let folder = folder
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard let self, token == self.saveToken, let folder else { return }
            try? self.store.write(snapshot, to: folder)
        }
    }

    func flushSave() {
        saveTask?.cancel()
        checklistTask?.cancel()
        materialsTask?.cancel()
        saveToken += 1
        checklistToken += 1
        materialsToken += 1
        guard let folder else { return }
        try? store.write(draft, to: folder)
        try? store.writeChecklist(checklist, to: folder)
        try? store.writeMaterials(materials, to: folder)
    }

    private func scheduleChecklist() {
        checklistToken += 1
        let token = checklistToken
        let snapshot = checklist
        let folder = folder
        checklistTask?.cancel()
        checklistTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard let self, token == self.checklistToken, let folder else { return }
            try? self.store.writeChecklist(snapshot, to: folder)
        }
    }

    private func scheduleMaterials() {
        materialsToken += 1
        let token = materialsToken
        let snapshot = materials
        let folder = folder
        materialsTask?.cancel()
        materialsTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard let self, token == self.materialsToken, let folder else { return }
            try? self.store.writeMaterials(snapshot, to: folder)
        }
    }

    private let videoStamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        return formatter
    }()

    private func generate(label: String, write: @escaping (URL, JobDraft, UIImage?) throws -> URL) {
        guard let folder, busy == nil else { return }
        flushSave()
        busy = label
        let snapshot = draft
        let logo = UIImage(named: "Logo")
        Task {
            do {
                _ = try write(folder, snapshot, logo)
                reloadMedia()
                busy = nil
                notice = "PDF saved in this job."
                if path.count > 1 { path.removeLast() }
            } catch {
                busy = nil
                alertMessage = error.localizedDescription
            }
        }
    }
}

enum Route: Hashable {
    case job
    case workOrder
    case rewrite
    case checklist
    case materials
    case signatures
    case legal
}

struct SharePayload: Identifiable {
    let id = UUID()
    let urls: [URL]
}
