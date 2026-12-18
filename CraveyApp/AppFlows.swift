import CraveyCore
import Foundation
import UIKit

struct PendingZip: Identifiable {
    let id = UUID()
    let url: URL
    let folderName: String
    let sourceName: String
    let fields: [String: Any]
}

extension AppModel {
    func confirmRenameJob() {
        guard let target = renameJobTarget else { return }
        let requested = renameJobText
        renameJobTarget = nil
        guard let name = WorkOrderNames.sanitize(requested) else {
            alertMessage = "Enter a work order number using letters, numbers, spaces, or dashes."
            return
        }
        let dest = store.root.appendingPathComponent(name, isDirectory: true)
        if dest.standardizedFileURL != target.folder.standardizedFileURL, FileManager.default.fileExists(atPath: dest.path) {
            alertMessage = "A job named \(name) is already on this phone."
            return
        }
        do {
            if dest.standardizedFileURL != target.folder.standardizedFileURL {
                try FileManager.default.moveItem(at: target.folder, to: dest)
            }
            var draft = try store.read(folder: dest)
            draft.workOrder = name
            draft.folderName = name
            try store.write(draft, to: dest)
            if let note = planner.renamePin(from: target.workOrder, to: name) {
                notice = note
            }
            if folder?.standardizedFileURL == target.folder.standardizedFileURL {
                folder = dest
                defaults.set(relativeJobPath(dest), forKey: JobStore.currentJobKey)
                self.draft = draft
            }
            refreshJobs()
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    func askSave(urls: [URL]) {
        saveQueue = urls
        let hasMedia = urls.contains { name in
            let ext = name.pathExtension.lowercased()
            return ["jpg", "jpeg", "mp4", "png"].contains(ext)
        }
        if hasMedia && defaults.bool(forKey: "save_gallery_notice_hidden") == false {
            showGalleryNotice = true
        } else {
            showSaveSheet = true
        }
    }

    func printFile(_ url: URL, jobName: String) {
        let controller = UIPrintInteractionController.shared
        let info = UIPrintInfo.printInfo()
        info.jobName = jobName
        info.outputType = url.pathExtension.lowercased() == "pdf" ? .general : .photo
        controller.printInfo = info
        controller.printingItem = url
        controller.present(animated: true)
    }

    func importZip(_ url: URL, inbox: Bool = false) {
        let accessed = url.startAccessingSecurityScopedResource()
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("incoming-\(UUID().uuidString).zip")
        do {
            if FileManager.default.fileExists(atPath: copy.path) { try FileManager.default.removeItem(at: copy) }
            try FileManager.default.copyItem(at: url, to: copy)
        } catch {
            if accessed { url.stopAccessingSecurityScopedResource() }
            alertMessage = error.localizedDescription
            if inbox { try? FileManager.default.removeItem(at: url) }
            return
        }
        if accessed { url.stopAccessingSecurityScopedResource() }
        if inbox { try? FileManager.default.removeItem(at: url) }
        busy = "Importing job..."
        Task {
            do {
                let layout = try JobZip.readLayout(copy)
                guard let data = layout.jobJSON else { throw JobZipError.rejected(JobImportRules.notJob) }
                let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
                let rawName = (object?["workOrder"] as? String) ?? (object?["folderName"] as? String) ?? url.deletingPathExtension().lastPathComponent
                guard let folderName = WorkOrderNames.sanitize(rawName) else { throw JobZipError.rejected(JobImportRules.notJob) }
                await MainActor.run {
                    busy = nil
                    if store.findJob(folderName: folderName) != nil {
                        pendingImport = PendingZip(url: copy, folderName: folderName, sourceName: url.lastPathComponent, fields: object ?? [:])
                    } else {
                        finishImport(copy: copy, folderName: folderName, separate: false, fields: object ?? [:], sourceName: url.lastPathComponent)
                    }
                }
            } catch let error as JobZipError {
                try? FileManager.default.removeItem(at: copy)
                await MainActor.run {
                    busy = nil
                    if case .rejected(let message) = error { alertMessage = message }
                }
            } catch {
                try? FileManager.default.removeItem(at: copy)
                await MainActor.run {
                    busy = nil
                    alertMessage = error.localizedDescription
                }
            }
        }
    }

    func finishImport(copy: URL, folderName: String, separate: Bool, fields: [String: Any], sourceName: String) {
        let targetName: String
        let existed: Bool
        if separate {
            guard let name = separateJobName(base: folderName, taken: { store.findJob(folderName: $0) != nil }) else {
                alertMessage = JobImportRules.notJob
                try? FileManager.default.removeItem(at: copy)
                pendingImport = nil
                return
            }
            targetName = name
            existed = false
        } else if store.findJob(folderName: folderName) != nil {
            targetName = folderName
            existed = true
        } else {
            targetName = folderName
            existed = false
        }
        busy = "Importing job..."
        let free = (try? copy.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage) ?? 0
        Task {
            var created = false
            var incoming: URL?
            do {
                let folder: URL
                if let existing = store.findJob(folderName: targetName) {
                    folder = existing
                } else {
                    folder = try store.createJob(folderName: targetName)
                    created = true
                    var draft = try store.read(folder: folder)
                    draft.cityState = fields["cityState"] as? String ?? ""
                    draft.customerName = fields["customerName"] as? String ?? ""
                    draft.customerAddress = fields["customerAddress"] as? String ?? ""
                    draft.customerPhone = fields["customerPhone"] as? String ?? ""
                    draft.reportDate = (fields["reportDate"] as? String)?.isEmpty == false ? (fields["reportDate"] as? String ?? draft.reportDate) : draft.reportDate
                    draft.status = JobStatuses.parse(fields["status"] as? String) ?? JobStatuses.inProgress
                    draft.technician1 = defaults.string(forKey: "tech_name_1") ?? ""
                    draft.technician2 = defaults.string(forKey: "tech_name_2") ?? ""
                    draft.workOrder = targetName
                    draft.folderName = targetName
                    try store.write(draft, to: folder)
                    try Data([1]).write(to: folder.appendingPathComponent(".import_incomplete"))
                }
                let importedRoot = folder.appendingPathComponent("Imported", isDirectory: true)
                try FileManager.default.createDirectory(at: importedRoot, withIntermediateDirectories: true)
                let stamp = Int(Date().timeIntervalSince1970 * 1000)
                let incomingFolder = importedRoot.appendingPathComponent("\(JobImportRules.incomingPrefix)\(stamp)", isDirectory: true)
                incoming = incomingFolder
                let written = try JobZip.importAllowed(from: copy, into: incomingFolder, freeBytes: free)
                let today = isoDay(Date())
                let info: [String: Any] = [
                    "importedAt": ISO8601DateFormatter().string(from: Date()),
                    "importDate": today,
                    "sourceZipName": sourceName,
                    "technician1": fields["technician1"] as? String ?? "",
                    "technician2": fields["technician2"] as? String ?? "",
                    "originalWorkOrder": (fields["workOrder"] as? String)?.isEmpty == false ? (fields["workOrder"] as? String ?? folderName) : folderName,
                    "originalDate": fields["reportDate"] as? String ?? "",
                    "importedStatus": fields["status"] as? String ?? "",
                    "photos": 0, "videos": 0, "receipts": 0, "pdfs": 0,
                    "checklistItems": 0, "materialItems": 0, "hasNotes": false, "skipped": 0,
                    "targetExisted": existed,
                    "detailsApplied": false,
                ]
                let infoData = try JSONSerialization.data(withJSONObject: info, options: [.prettyPrinted, .sortedKeys])
                try infoData.write(to: incomingFolder.appendingPathComponent("import_info.json"))
                let sender = fields["technician1"] as? String ?? ""
                let finalName = importFolderName(date: today, technician1: sender) { name in
                    FileManager.default.fileExists(atPath: importedRoot.appendingPathComponent(name).path)
                }
                try FileManager.default.moveItem(at: incomingFolder, to: importedRoot.appendingPathComponent(finalName))
                try? FileManager.default.removeItem(at: folder.appendingPathComponent(".import_incomplete"))
                try? FileManager.default.removeItem(at: copy)
                await MainActor.run {
                    busy = nil
                    pendingImport = nil
                    refreshJobs()
                    importedDone = true
                    _ = written
                }
            } catch {
                if let incoming { try? FileManager.default.removeItem(at: incoming) }
                if created, let folder = store.findJob(folderName: targetName) {
                    try? store.deleteJob(folder)
                }
                try? FileManager.default.removeItem(at: copy)
                await MainActor.run {
                    busy = nil
                    pendingImport = nil
                    if let zip = error as? JobZipError, case .rejected(let message) = zip {
                        alertMessage = message
                    } else {
                        alertMessage = error.localizedDescription
                    }
                }
            }
        }
    }

    func openInFiles() {
        guard let folder else { return }
        let path = folder.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? folder.path
        if let url = URL(string: "shareddocuments://\(path)"), UIApplication.shared.canOpenURL(url) {
            UIApplication.shared.open(url) { ok in
                if !ok { self.alertMessage = "Job folder\n\(self.shortPath())\n\(self.absolutePath())" }
            }
        } else {
            alertMessage = "Job folder\n\(shortPath())\n\(absolutePath())"
        }
    }

    func copyAddress() {
        let address = draft.customerAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        if address.isEmpty {
            notice = "Type an address first."
            return
        }
        UIPasteboard.general.string = address
        notice = "Address copied."
    }

    func copyPath() {
        UIPasteboard.general.string = absolutePath()
        notice = "Folder path copied."
    }

    func callCustomer() {
        switch PhoneNumbers.check(draft.customerPhone) {
        case .blank: notice = PhoneNumbers.blankMessage
        case .tooShort: notice = PhoneNumbers.invalidMessage
        case .ready(let number):
            guard let url = URL(string: "tel:\(number)"), UIApplication.shared.canOpenURL(url) else {
                alertMessage = "No app on this phone could place that call."
                return
            }
            UIApplication.shared.open(url)
        }
    }

    func textCustomer() {
        switch PhoneNumbers.check(draft.customerPhone) {
        case .blank: notice = PhoneNumbers.blankMessage
        case .tooShort: notice = PhoneNumbers.invalidMessage
        case .ready(let number):
            guard let url = URL(string: "sms:\(number)"), UIApplication.shared.canOpenURL(url) else {
                alertMessage = "No app on this phone could send that message."
                return
            }
            UIApplication.shared.open(url)
        }
    }

    func directionsForAddress() {
        switch navigationTarget(address: draft.customerAddress, cityState: draft.cityState) {
        case .missingAddress:
            notice = "Type an address first."
        case .missingCity:
            alertMessage = "Add the city and state in the City and state box first. Without the town, the maps app can pick the same street address in a different town."
        case .ready(let full):
            let town = singleLine(draft.cityState).trimmingCharacters(in: .whitespacesAndNewlines)
            let street = singleLine(draft.customerAddress).trimmingCharacters(in: .whitespacesAndNewlines)
            // With no town typed there is nothing to check against. The address carries its own.
            if town.isEmpty {
                openDirections(lat: nil, lng: nil, address: full)
                return
            }
            if checkingAddress { return }
            if !network.online {
                // No signal: the maps app gets the full typed address and does its own lookup.
                openDirections(lat: nil, lng: nil, address: full)
                return
            }
            checkingAddress = true
            notice = "Checking the address…"
            Task {
                let verdict = await AddressCheck.check(street: street, cityState: town, full: full)
                checkingAddress = false
                switch verdict {
                case .exact(let lat, let lng):
                    openDirections(lat: lat, lng: lng, address: full)
                case .street(let lat, let lng):
                    addressDoubt = AddressDoubt(street: street, cityState: town, lat: lat, lng: lng)
                case .unconfirmed:
                    addressDoubt = AddressDoubt(street: street, cityState: town)
                case .offline:
                    openDirections(lat: nil, lng: nil, address: full)
                }
            }
        }
    }

    func openDirections(lat: Double?, lng: Double?, address: String) {
        var choices: [(String, URL)] = []
        if let apple = appleMapsURL(lat: lat, lng: lng, address: address) { choices.append(("Apple Maps", apple)) }
        if let google = googleMapsAppURL(lat: lat, lng: lng, address: address), UIApplication.shared.canOpenURL(google) {
            choices.append(("Google Maps", google))
        }
        if let waze = wazeURL(lat: lat, lng: lng, address: address), UIApplication.shared.canOpenURL(waze) {
            choices.append(("Waze", waze))
        }
        if choices.count <= 1, let only = choices.first {
            UIApplication.shared.open(only.1)
            return
        }
        pendingDirections = choices
    }

    func moveSelected(to summary: JobSummary) {
        guard let folder else { return }
        let files = moveQueue
        showMovePicker = false
        busy = "Moving \(files.count) files..."
        let source = folder
        Task {
            do {
                var movedNames: [(String, String)] = []
                for file in files {
                    let dir = store.directory(for: file.kind, in: summary.folder)
                    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                    let name = movedFileName(file.name) { FileManager.default.fileExists(atPath: dir.appendingPathComponent($0).path) }
                    let dest = dir.appendingPathComponent(name)
                    try FileManager.default.moveItem(at: file.url, to: dest)
                    movedNames.append((file.name, name))
                    if file.kind == .photo {
                        await MainActor.run {
                            updateDraft { draft in
                                draft.reportPhotos = removeReportPhotos(draft.reportPhotos, names: [file.name])
                                draft.rewrites = removeRewritePhotos(draft.rewrites, names: [file.name])
                                draft.photoLabels = PhotoLabels.remove(draft.photoLabels, fileNames: [file.name])
                            }
                        }
                    }
                }
                let receiptPairs = files.enumerated().compactMap { index, file -> (String, String)? in
                    file.kind == .receipt ? movedNames[index] : nil
                }
                if !receiptPairs.isEmpty {
                    let transfer = transferReceipts(
                        source: store.readReceipts(folder: source),
                        destination: store.readReceipts(folder: summary.folder),
                        renamed: receiptPairs
                    )
                    try store.writeReceipts(transfer.destination, to: summary.folder)
                    try store.writeReceipts(transfer.source, to: source)
                }
                await MainActor.run {
                    flushSave()
                    busy = nil
                    selected = []
                    reloadMedia()
                    refreshJobs()
                    if receipts.isEmpty == false { receipts = store.readReceipts(folder: source) }
                    notice = movedSnack(count: files.count, workOrder: summary.workOrder)
                }
            } catch {
                await MainActor.run {
                    busy = nil
                    reloadMedia()
                    alertMessage = error.localizedDescription
                }
            }
        }
    }
}

