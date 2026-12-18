import CraveyCore
import Foundation
import Photos
import SwiftUI
import UIKit

@MainActor
final class AppModel: ObservableObject {
    @Published var path = NavigationPath() {
        didSet {
            // Coming back to the home screen (Back button or swipe) reloads the job list,
            // so new or edited jobs show up right away instead of on the next visit.
            if path.isEmpty && !oldValue.isEmpty {
                Task { @MainActor [weak self] in
                    self?.flushSave()
                    self?.refreshJobs()
                }
            }
        }
    }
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
    @Published var receipts: [ReceiptEntry] = []
    @Published var equipment: [EquipmentItem] = []
    @Published var themeMode = "light"
    @Published var showImporter = false
    @Published var exportURL: URL?
    @Published var jobMenu: JobSummary?
    @Published var signaturesSaved = false
    @Published var hidesCompanyLine = false
    @Published var confirmSelectedDelete = false
    @Published var searchRecords: [String: JobSearchRecord] = [:]
    @Published var importedFlags: [String: Bool] = [:]
    /// What the last reload read for each job, by folder path. See `refreshJobs`.
    private var loadedJobs: [String: LoadedJob] = [:]
    @Published var pdfReady: PdfReady?
    @Published var fileMenu: SavedFile?
    @Published var moveQueue: [SavedFile] = []
    @Published var showMovePicker = false
    @Published var saveQueue: [URL] = []
    @Published var showSaveSheet = false
    @Published var showGalleryNotice = false
    @Published var dontShowGalleryNotice = false
    @Published var addressChoices: [GeoHit] = []
    @Published var renameJobTarget: JobSummary?
    @Published var renameJobText = ""
    @Published var receiptsFromOverview = false
    @Published var reportPicker = false
    @Published var pendingDirections: [(String, URL)] = []
    @Published var fileMenuIncludesShare = false
    @Published var receiptEditing: String?
    @Published var moveTarget: JobSummary?
    @Published var exportURLs: [URL]?
    @Published var showArchiveLink = false
    @Published var importedMovable = 0
    @Published var pendingImport: PendingZip?
    @Published var importedDone = false
    @Published var homeGeocodeStatus = "none"
    @Published var pendingReplaceName: String?
    @Published var pendingReplaceHit: GeoHit?
    @Published var clearPlannerFields = false
    /// The label given to photos as they are taken or added. Nil means no label.
    @Published var captureLabel: String?
    /// The photo whose label is being chosen in the gallery.
    @Published var labelTarget: SavedFile?
    /// The photo open in the text bubble editor.
    @Published var markupTarget: SavedFile?
    /// What the Finish job check found, while its sheet is up.
    @Published var finishReview: FinishReview?
    /// Set when Navigate could not confirm the address in the typed town.
    @Published var addressDoubt: AddressDoubt?
    var checkingAddress = false
    var cameraRunSaved = 0
    var cameraRunFailed = 0
    var cameraRunPending = 0
    var cameraRunEnded = false
    var addressPick: ((GeoHit) -> Void)?

    let store: JobStore
    let planner: PlannerModel
    let weekly = WeeklyReportStore()
    let truck = TruckStore()
    let mileageLog: MileageModel
    let network = NetworkMonitor()
    var folder: URL?
    private var saveTask: Task<Void, Never>?
    private var checklistTask: Task<Void, Never>?
    private var materialsTask: Task<Void, Never>?
    private var saveToken = 0
    private var checklistToken = 0
    private var materialsToken = 0
    let defaults: UserDefaults

    init(store: JobStore? = nil, defaults: UserDefaults = .standard) {
        if let store {
            self.store = store
        } else {
            let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            self.store = JobStore(root: documents.appendingPathComponent("FieldJobKit", isDirectory: true))
        }
        self.defaults = defaults
        let support = SupportFiles.directory()
        planner = PlannerModel(directory: support)
        mileageLog = MileageModel(directory: support)
        themeMode = defaults.string(forKey: "theme_mode") ?? "light"
        homeGeocodeStatus = defaults.string(forKey: "home_geocode_status") ?? "none"
        cleanupIncoming()
    }

    func acceptFoundPin(name: String, hit: GeoHit, replacing: Bool) {
        let existed = planner.file.entries.contains { sameWorkOrder($0.workOrder, name) }
        if existed && !replacing {
            pendingReplaceName = name
            pendingReplaceHit = hit
            return
        }
        planner.upsert(PlannerEntry(workOrder: name, address: hit.label, lat: hit.lat, lng: hit.lng), replacingDay: false)
        if !existed { notice = "Added \(name) to the map." }
        pendingReplaceName = nil
        pendingReplaceHit = nil
        clearPlannerFields = true
    }

    func currentReceiptStamp() -> [String] {
        receiptStampLines(
            workOrder: draft.workOrder,
            customer: draft.customerName,
            cityState: draft.cityState,
            date: draft.reportDate,
            technician1: draft.technician1,
            technician2: draft.technician2
        )
    }

    private func cleanupIncoming() {
        for job in store.listJobs() {
            let imported = job.folder.appendingPathComponent("Imported")
            guard let children = try? FileManager.default.contentsOfDirectory(at: imported, includingPropertiesForKeys: nil) else { continue }
            for child in children where child.lastPathComponent.hasPrefix(JobImportRules.incomingPrefix) {
                try? FileManager.default.removeItem(at: child)
            }
            let marker = job.folder.appendingPathComponent(".import_incomplete")
            if FileManager.default.fileExists(atPath: marker.path) {
                try? store.deleteJob(job.folder)
            }
        }
    }

    var folderURL: URL? { folder }

    /// A fresh start opens on the Jobs list, the same as the Android app. A job stays up while
    /// the app is only in the background, because nothing here runs again until a new launch.
    func resumeLastJobIfNeeded() {
        refreshJobs()
    }

    /// Reloads the Jobs list. A job whose files have not changed since the last reload is not
    /// read again, so coming back to this page stays quick when there are many jobs.
    func refreshJobs() {
        var summaries: [JobSummary] = []
        var cache: [String: LoadedJob] = [:]
        for jobFolder in store.jobFolders() {
            let key = jobFolder.path
            // The stamp is taken before the files are read, so a save that lands in between
            // only causes one extra read next time.
            let stamp = store.jobStamp(jobFolder)
            let loaded: LoadedJob
            if let stamp, let hit = loadedJobs[key], hit.stamp == stamp {
                loaded = hit
            } else {
                let summary = store.summary(for: jobFolder)
                let draft = (try? store.read(folder: jobFolder)) ?? JobDraft(workOrder: summary.workOrder, folderName: jobFolder.lastPathComponent)
                loaded = LoadedJob(
                    stamp: stamp,
                    summary: summary,
                    record: JobSearch.fromParts(
                        draft: draft,
                        checklist: store.readChecklist(folder: jobFolder),
                        materials: store.readMaterials(folder: jobFolder),
                        receipts: store.readReceipts(folder: jobFolder)
                    ),
                    imported: showImportedPill(
                        movable: movableArchiveCount(jobFolder),
                        review: readReview(jobFolder)
                    )
                )
            }
            cache[key] = loaded
            summaries.append(loaded.summary)
        }
        loadedJobs = cache
        let sorted = JobStore.sorted(summaries)
        if sorted != jobs { jobs = sorted }
        let records = cache.mapValues(\.record)
        if records != searchRecords { searchRecords = records }
        let flags = cache.mapValues(\.imported)
        if flags != importedFlags { importedFlags = flags }
    }

    func onForeground() {
        planner.checkSunday()
        flushSave()
        if path.isEmpty { refreshJobs() }
    }

    /// `scanned` is what "Scan work order" read off the paper. It fills only the customer boxes
    /// that are still empty, so opening a job that already exists never replaces what was typed.
    func startJob(_ raw: String, scanned: ScannedCustomer? = nil) {
        guard busy == nil else { return }
        guard let name = WorkOrderNames.sanitize(raw) else {
            alertMessage = "Enter a work order number using letters, numbers, spaces, or dashes."
            return
        }
        do {
            let existing = store.findJob(folderName: name)
            let opened = try existing ?? store.createJob(folderName: name)
            if existing == nil {
                var created = try store.read(folder: opened)
                created.technician1 = defaults.string(forKey: "tech_name_1") ?? ""
                created.technician2 = defaults.string(forKey: "tech_name_2") ?? ""
                try store.write(created, to: opened)
            }
            open(folder: opened)
            if let scanned, folder?.standardizedFileURL == opened.standardizedFileURL {
                updateDraft { draft in
                    if draft.customerName.trimmingCharacters(in: .whitespaces).isEmpty { draft.customerName = scanned.name }
                    if draft.customerAddress.trimmingCharacters(in: .whitespaces).isEmpty { draft.customerAddress = scanned.address }
                    if draft.cityState.trimmingCharacters(in: .whitespaces).isEmpty { draft.cityState = scanned.cityState }
                    if draft.customerPhone.trimmingCharacters(in: .whitespaces).isEmpty { draft.customerPhone = scanned.phone }
                }
            }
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

    func generateSummary() {
        generate(label: "Creating the HVAC Summary PDF…") { folder, snapshot, logo in
            try PdfDocuments.writeServiceSummary(draft: snapshot, folder: folder, logo: logo)
        }
    }

    /// Changes the service summary. It lives in job.json with the rest of the job, so it saves the same way.
    func updateSummary(_ mutate: (inout ServiceSummary) -> Void) {
        updateDraft { mutate(&$0.summary) }
    }

    func addSummaryRoom(_ room: SummaryRoom = SummaryRoom()) {
        guard draft.summary.rooms.count < summaryRoomLimit else {
            notice = "That is the most rooms one summary can hold."
            return
        }
        var added = room
        added.id = UUID().uuidString
        updateSummary { $0.rooms.append(added) }
    }

    /// Puts a scanned sheet into the form. Boxes already filled in are left alone.
    func applyScannedSummary(_ found: ScannedSummary) {
        let merged = SummaryScan.merge(draft.summary, scanned: found.summary.cleaned()) { UUID().uuidString }
        let takeCustomer = draft.customerName.trimmingCharacters(in: .whitespaces).isEmpty && !found.customer.isEmpty
        updateDraft {
            $0.summary = merged.summary.cleaned()
            if takeCustomer { $0.customerName = found.customer }
        }
        notice = SummaryScan.filledMessage(boxes: merged.boxes + (takeCustomer ? 1 : 0), rooms: merged.rooms)
    }

    func generateEquipment() {
        generate(label: "Creating the equipment PDF…") { folder, snapshot, logo in
            let items = self.store.readEquipment(folder: folder)
            return try PdfDocuments.writeEquipment(draft: snapshot, folder: folder, logo: logo, items: items)
        }
    }

    func importImages(_ images: [UIImage], stamp: [String] = [], kind: MediaKind = .photo) {
        guard let folder, busy == nil else { return }
        busy = "Compressing photos…"
        let directory = store.directory(for: kind, in: folder)
        let prefix = kind == .receipt ? "receipt" : "photo"
        let label = kind == .photo ? captureLabel : nil
        Task {
            var saved = 0
            var failed = 0
            var labeled: [String] = []
            for image in images {
                guard let data = MediaImport.jpegData(from: image, stamp: stamp, verySmall: kind != .receipt) else {
                    failed += 1
                    continue
                }
                let dest = store.uniqueFile(in: directory, fileName: "\(prefix).jpg")
                do {
                    try data.write(to: dest, options: .atomic)
                    saved += 1
                    labeled.append(dest.lastPathComponent)
                } catch {
                    failed += 1
                }
            }
            if let label, !labeled.isEmpty, self.folder?.standardizedFileURL == folder.standardizedFileURL {
                updateDraft { draft in
                    for name in labeled { draft.photoLabels = PhotoLabels.set(draft.photoLabels, fileName: name, code: label) }
                }
            }
            reloadMedia()
            busy = nil
            notice = copySummary(saved: saved, failed: failed, singular: "photo")
        }
    }

    func importVideo(at source: URL, stamped: Bool = false) {
        guard let folder, busy == nil || busy == "Downloading video…" else { return }
        let accessed = source.startAccessingSecurityScopedResource()
        let directory = store.directory(for: .video, in: folder)
        let stamp = videoStamp.string(from: Date())
        let dest = store.uniqueFile(in: directory, fileName: compressedVideoStem("VID_\(stamp)") + ".mp4")
        let overlay = stamped ? (draft.workOrder.isEmpty ? "Work order" : draft.workOrder) : ""
        busy = "Compressing video…"
        Task {
            defer { if accessed { source.stopAccessingSecurityScopedResource() } }
            do {
                try await MediaImport.compressVideo(at: source, to: dest, stamp: overlay) { [weak self] fraction in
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
            planner.removePin(summary.workOrder)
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
                forgetFile(named: file.name, kind: file.kind, in: folder)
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
            forgetFile(named: file.name, kind: file.kind, in: folder)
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
            if file.kind == .receipt {
                var entries = store.readReceipts(folder: folder)
                if let index = entries.firstIndex(where: { $0.fileName == file.name }) {
                    entries[index].fileName = updated.lastPathComponent
                    try store.writeReceipts(entries, to: folder)
                    receipts = entries
                }
            }
            if file.kind == .photo {
                updateDraft { draft in
                    for index in draft.reportPhotos.indices where draft.reportPhotos[index].fileName == file.name {
                        draft.reportPhotos[index].fileName = updated.lastPathComponent
                    }
                    draft.photoLabels = PhotoLabels.rename(draft.photoLabels, from: file.name, to: updated.lastPathComponent)
                }
            }
            if selected.remove(file.url.path) != nil {
                selected.insert(updated.path)
            }
            reloadMedia()
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    /// The rows of a file's "More" menu, in order. The menu and the tap handler both read this
    /// one list, so a row can never do a different row's job.
    func fileMenuActions() -> [FileMenuAction] {
        guard let file = fileMenu else { return [] }
        var actions: [FileMenuAction] = [.open]
        if fileMenuIncludesShare { actions += [.share, .print] }
        if file.kind == .photo { actions += [.label, .bubbles] }
        actions += [.move, .save, .rename, .delete]
        return actions
    }

    func chooseFileMenu(_ index: Int) {
        guard let file = fileMenu else { return }
        let actions = fileMenuActions()
        fileMenu = nil
        guard actions.indices.contains(index) else { return }
        switch actions[index] {
        case .open: previewURL = file.url
        case .share: sharePayload = SharePayload(urls: [file.url])
        case .print: printFile(file.url, jobName: "\(draft.workOrder) - \(pdfKind(file.url))")
        case .label: labelTarget = file
        case .bubbles: markupTarget = file
        case .move:
            moveQueue = [file]
            showMovePicker = true
        case .save: askSave(urls: [file.url])
        case .rename:
            renameText = file.name
            filePendingRename = file
        case .delete: filePendingDelete = file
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
            try JobZip.exportJob(folder: folder, to: dest)
            sharePayload = SharePayload(urls: [dest])
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    func shortPath() -> String {
        guard let folder else { return "" }
        return "FieldJobKit/\(folder.lastPathComponent)"
    }

    func saveJobZip() {
        guard let folder else { return }
        flushSave()
        let dest = FileManager.default.temporaryDirectory.appendingPathComponent("\(folder.lastPathComponent).zip")
        do {
            try JobZip.exportJob(folder: folder, to: dest)
            askSave(urls: [dest])
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    func askImport() { showImporter = true }

    func absolutePath() -> String { folder?.path ?? "" }

    func open(folder url: URL) {
        flushSave()
        do {
            draft = try store.read(folder: url)
            checklist = store.readChecklist(folder: url)
            materials = store.readMaterials(folder: url)
            receipts = store.readReceipts(folder: url)
            equipment = equipmentForScreen(store.readEquipment(folder: url))
            signaturesSaved = store.hasSignatures(in: url)
            folder = url
            defaults.set(relativeJobPath(url), forKey: JobStore.currentJobKey)
            selected = []
            captureLabel = nil
            finishReview = nil
            reloadMedia()
            path = NavigationPath()
            path.append(Route.job)
            refreshArchiveFlags()
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    func refreshArchiveFlags() {
        guard let folder else {
            showArchiveLink = false
            importedMovable = 0
            return
        }
        importedMovable = movableArchiveCount(folder)
        let imported = folder.appendingPathComponent("Imported")
        var isDir: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: imported.path, isDirectory: &isDir)
        showArchiveLink = exists && isDir.boolValue && importedMovable == 0
    }

    /// Copies PDFs picked on the phone into this job's PDFs folder, so they go in the job zip too.
    func addPdfs(_ urls: [URL]) {
        guard let folder, busy == nil, !urls.isEmpty else { return }
        busy = urls.count == 1 ? "Adding the PDF…" : "Adding \(urls.count) PDFs…"
        let store = store
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                store.addPdfs(folder: folder, from: urls)
            }.value
            busy = nil
            if self.folder == folder { reloadMedia() }
            let message = AddedPdf.summary(saved: result.saved, notPdf: result.notPdf, failed: result.failed)
            if result.notPdf > 0 || result.failed > 0 { alertMessage = message } else { notice = message }
        }
    }

    func reloadMedia() {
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
                let result = try write(folder, snapshot, logo)
                reloadMedia()
                busy = nil
                pdfReady = PdfReady(
                    url: result,
                    body: "\(result.lastPathComponent) is in this job's PDFs folder.",
                    jobName: "\(snapshot.workOrder) - \(pdfKind(result))"
                )
                if path.count > 1 { path.removeLast() }
            } catch {
                busy = nil
                alertMessage = error.localizedDescription
            }
        }
    }
}

enum FileMenuAction: Equatable {
    case open, share, print, label, bubbles, move, save, rename, delete

    var title: String {
        switch self {
        case .open: return "Open"
        case .share: return "Share"
        case .print: return "Print"
        case .label: return "Label"
        case .bubbles: return "Add text bubbles"
        case .move: return "Move to another job"
        case .save: return "Save to phone"
        case .rename: return "Rename"
        case .delete: return "Delete"
        }
    }
}

/// What the Finish job check looked at and what it found missing.
struct FinishReview: Identifiable {
    let id = UUID()
    let facts: FinishFacts
    let issues: [FinishIssue]
}

/// Navigate could not confirm the typed address. `lat` and `lng` are set when the street was
/// found in the right town but the house number was not.
struct AddressDoubt: Identifiable {
    let id = UUID()
    let street: String
    let cityState: String
    var lat: Double?
    var lng: Double?
}

enum Route: Hashable {
    case job
    case workOrder
    case rewrite
    case checklist
    case materials
    case signatures
    case legal
    case settings
    case planner
    case mileage
    case addTrip
    case receiptsOverview
    case receipts
    case gallery
    case equipment
    case summary
    case imported
    case decor
    case weeklyReport
}

extension AppModel {
    func relativeJobPath(_ url: URL) -> String {
        "FieldJobKit/\(url.lastPathComponent)"
    }

    func resolvedJobPath(_ saved: String) -> URL {
        if saved.hasPrefix("/") { return URL(fileURLWithPath: saved) }
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return documents.appendingPathComponent(saved)
    }

    func openSettings() { path.append(Route.settings) }
    func openPlanner() { path.append(Route.planner) }
    func openMileage() { path.append(Route.mileage) }
    func openDecor() { path.append(Route.decor) }
    func openWeeklyReport() { path.append(Route.weeklyReport) }
    func openAddTrip() { path.append(Route.addTrip) }
    func openReceiptsOverview() { path.append(Route.receiptsOverview) }
    func openReceipts() { path.append(Route.receipts) }
    func openGallery() { path.append(Route.gallery) }
    func openEquipment() { path.append(Route.equipment) }
    func openSummary() { path.append(Route.summary) }
    func openImported() { path.append(Route.imported) }

    func movableArchiveCount(_ folder: URL) -> Int {
        let imported = folder.appendingPathComponent("Imported")
        guard let enumerator = FileManager.default.enumerator(at: imported, includingPropertiesForKeys: [.isDirectoryKey]) else { return 0 }
        var count = 0
        for case let url as URL in enumerator {
            let name = url.lastPathComponent
            if name.hasPrefix(".") || name.hasSuffix(".json") { continue }
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue { continue }
            let lower = name.lowercased()
            if lower == "client_signature.png" || lower == "technician_signature.png" { continue }
            count += 1
        }
        return count
    }

    func readReview(_ folder: URL) -> ImportReviewState? {
        let url = folder.appendingPathComponent("Imported/review.json")
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(ImportReviewState.self, from: data)
    }

    func markReviewed() {
        guard let folder else { return }
        let movable = movableArchiveCount(folder)
        let state = ImportReviewState(hidden: true, movableAtReview: movable)
        let dir = folder.appendingPathComponent("Imported", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(state) {
            try? data.write(to: dir.appendingPathComponent("review.json"))
        }
        refreshJobs()
        notice = "Marked reviewed."
    }

    private func pdfKind(_ url: URL) -> String {
        let stem = url.deletingPathExtension().lastPathComponent
        if stem.contains("WorkOrder") { return "Work order" }
        if stem.contains("Rewrite") { return "Rewrite" }
        if stem.contains("Checklist") { return "Checklist" }
        if stem.contains("Materials") { return "Materials" }
        if stem.contains("Equipment") { return "Equipment" }
        if stem.contains("HVACSummary") || stem.contains("ServiceSummary") { return "HVAC Summary" }
        if stem.contains("Signatures") { return "Signatures" }
        if stem.contains("WeeklySchedule") { return "Weekly schedule" }
        if stem.contains("WeeklyMaterials") { return "Weekly materials" }
        return "PDF"
    }

    func buildWeekly(schedule: Bool) {
        busy = schedule ? "Building weekly schedule PDF..." : "Building weekly materials PDF..."
        let file = planner.file
        let knownJobs = jobs
        let jobStore = store
        let logo = UIImage(named: "Logo")
        Task {
            do {
                let url = try WeeklyPdf.write(schedule: schedule, planner: file, jobs: knownJobs, store: jobStore, logo: logo)
                busy = nil
                pdfReady = PdfReady(
                    url: url,
                    body: schedule ? "Weekly schedule PDF is ready." : "Weekly materials PDF is ready.",
                    jobName: schedule ? "Weekly schedule" : "Weekly materials"
                )
            } catch {
                busy = nil
                alertMessage = error.localizedDescription
            }
        }
    }

    func setStatus(_ status: String) {
        let before = draft.status
        updateDraft { $0.status = status }
        if status == JobStatuses.completed && before != JobStatuses.completed {
            truck.markDone(draft.workOrder)
            if let folder, !store.hasSignatures(in: folder) { truck.signOffReminder = true }
        }
    }

    func setProblemDone(_ id: String, _ done: Bool) {
        updateDraft { draft in
            guard let index = draft.problems.firstIndex(where: { $0.id == id }) else { return }
            draft.problems[index].done = done
        }
        if done && allWorkDone(draft) && JobStatuses.parse(draft.status) != JobStatuses.completed {
            truck.askFinishAll = true
        }
    }

    /// New job folder with the work not checked done, the same customer, and copies of the photos and videos.
    func createReturnJob() {
        guard busy == nil, let source = folder else { return }
        flushSave()
        let snapshot = draft
        do {
            let name = nextReturnName(snapshot.workOrder) { store.findJob(folderName: $0) != nil }
            let created = try store.createJob(folderName: name)
            try store.write(returnDraft(snapshot, name: name).normalized(), to: created)
            let manager = FileManager.default
            for kind in [MediaKind.photo, MediaKind.video] {
                let from = store.directory(for: kind, in: source)
                let to = store.directory(for: kind, in: created)
                try? manager.createDirectory(at: to, withIntermediateDirectories: true)
                let files = (try? manager.contentsOfDirectory(at: from, includingPropertiesForKeys: nil)) ?? []
                for file in files where !file.lastPathComponent.hasPrefix(".") {
                    let target = to.appendingPathComponent(file.lastPathComponent)
                    if !manager.fileExists(atPath: target.path) { try? manager.copyItem(at: file, to: target) }
                }
            }
            open(folder: created)
            refreshJobs()
            notice = "Created \(name). It has the unfinished work and copies of the photos and videos."
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    func forgetFile(named name: String, kind: MediaKind, in folder: URL) {
        if kind == .receipt {
            var entries = store.readReceipts(folder: folder)
            entries.removeAll { $0.fileName == name }
            try? store.writeReceipts(entries, to: folder)
            receipts = entries
        }
        if kind == .photo {
            updateDraft { draft in
                draft.reportPhotos = removeReportPhotos(draft.reportPhotos, names: [name])
                draft.rewrites = removeRewritePhotos(draft.rewrites, names: [name])
                draft.photoLabels = PhotoLabels.remove(draft.photoLabels, fileNames: [name])
            }
        }
        if receiptEditing == name { receiptEditing = nil }
    }


    func saveToPhotos() {
        let urls = saveQueue
        let mediaURLs = urls.filter { ["jpg", "jpeg", "png", "mp4"].contains($0.pathExtension.lowercased()) }
        let rest = urls.filter { url in !mediaURLs.contains(url) }
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                DispatchQueue.main.async {
                    self.alertMessage = "Photos access is off for this app."
                }
                return
            }
            PHPhotoLibrary.shared().performChanges({
                for url in mediaURLs {
                    let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
                    let request = PHAssetCreationRequest.forAsset()
                    request.creationDate = date
                    let type: PHAssetResourceType = url.pathExtension.lowercased() == "mp4" ? .video : .photo
                    request.addResource(with: type, fileURL: url, options: nil)
                }
            }, completionHandler: { ok, error in
                DispatchQueue.main.async {
                    self.showSaveSheet = false
                    if ok {
                        self.notice = "Saved \(mediaURLs.count) files to Photos"
                        if !rest.isEmpty { self.exportURLs = rest }
                    } else {
                        self.alertMessage = error?.localizedDescription ?? "Couldn't save those files."
                    }
                }
            })
        }
    }

    func shareReceiptCSV(_ rows: [OverviewReceipt]) {
        var lines = ["date,workOrder,customer,vendor,category,amount,note,photoFileName"]
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        var total = 0
        for row in rows {
            let amount = row.cents.map { centsToPlain($0) } ?? ""
            if let cents = row.cents { total += cents }
            let cells = [row.date.map { formatter.string(from: $0) } ?? "", row.workOrder, row.customer, row.vendor, row.category, amount, row.note, row.fileName]
            lines.append(cells.map { "\"\($0.replacingOccurrences(of: "\"", with: "\"\""))\"" }.joined(separator: ","))
        }
        lines.append("Total,,,,,,\(centsToPlain(total)),")
        let url = SupportFiles.caches().appendingPathComponent("Receipts.csv")
        try? lines.joined(separator: "\n").data(using: .utf8)?.write(to: url)
        sharePayload = SharePayload(urls: [url])
    }

    func shareReceiptZip(_ rows: [OverviewReceipt]) {
        let dest = SupportFiles.caches().appendingPathComponent("Receipts.zip")
        var used = Set<String>()
        var files: [(String, URL)] = []
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        for row in rows {
            let day = row.date.map { formatter.string(from: $0) } ?? ""
            let stem = receiptExportStem(date: day, workOrder: row.workOrder, vendor: row.vendor, cents: row.cents)
            var name = stem + ".jpg"
            var n = 2
            while used.contains(name) {
                name = "\(stem)-\(n).jpg"
                n += 1
            }
            used.insert(name)
            files.append((name, row.url))
        }
        do {
            try JobZip.exportNamed(files: files, to: dest)
            sharePayload = SharePayload(urls: [dest])
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    func moveArchiveFile(_ url: URL) {
        guard let folder else { return }
        let name = url.lastPathComponent.lowercased()
        let kind: MediaKind
        if name.hasSuffix(".mp4") { kind = .video }
        else if name.hasSuffix(".pdf") { kind = .pdf }
        else if url.path.contains("/Receipts/") { kind = .receipt }
        else { kind = .photo }
        let dir = store.directory(for: kind, in: folder)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let destName = importedFileName(url.lastPathComponent) { FileManager.default.fileExists(atPath: dir.appendingPathComponent($0).path) }
        let dest = dir.appendingPathComponent(destName)
        do {
            if FileManager.default.fileExists(atPath: dest.path) { throw JobStoreError.collision(destName) }
            try FileManager.default.copyItem(at: url, to: dest)
            let sourceSize = (try url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            let destSize = (try dest.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? -1
            if sourceSize != destSize { throw JobStoreError.collision(destName) }
            try FileManager.default.removeItem(at: url)
            if kind == .receipt {
                var cursor = url.deletingLastPathComponent()
                for _ in 0..<5 {
                    if FileManager.default.fileExists(atPath: cursor.appendingPathComponent("receipts.json").path) {
                        let transfer = transferReceipts(
                            source: store.readReceipts(folder: cursor),
                            destination: store.readReceipts(folder: folder),
                            renamed: [(url.lastPathComponent, destName)]
                        )
                        try store.writeReceipts(transfer.source, to: cursor)
                        try store.writeReceipts(transfer.destination, to: folder)
                        receipts = transfer.destination
                        break
                    }
                    cursor = cursor.deletingLastPathComponent()
                }
            }
            reloadMedia()
            refreshArchiveFlags()
            refreshJobs()
            notice = "Moved 1 file to \(draft.workOrder)."
        } catch {
            try? FileManager.default.removeItem(at: dest)
            alertMessage = error.localizedDescription
        }
    }

    var preferredScheme: ColorScheme? {
        switch themeMode {
        case "dark": return .dark
        case "system": return nil
        default: return .light
        }
    }
}

struct SharePayload: Identifiable {
    let id = UUID()
    let urls: [URL]
}

/// One job as the Jobs list last read it. `stamp` is nil when it could not be worked out.
struct LoadedJob {
    let stamp: String?
    let summary: JobSummary
    let record: JobSearchRecord
    let imported: Bool
}
