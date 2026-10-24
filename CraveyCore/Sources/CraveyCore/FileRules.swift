import Foundation

public let moveStampNote = "Work order numbers already printed on photos and receipts stay as they are."
public let movePdfNote = "PDFs keep the old work order number inside them. Save the PDF again from the new job if you need it updated."
public let gallerySaveNotice = "Saved photos and videos will appear in your Photos app and may back up to iCloud Photos."

public func isProtectedJobFile(_ name: String) -> Bool {
    if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || name.hasPrefix(".") { return true }
    if name.lowercased().hasSuffix(".bak") { return true }
    let lower = name.lowercased()
    return lower == "client_signature.png"
        || lower == "technician_signature.png"
        || lower == "job.json"
        || lower == "checklist.json"
        || lower == "materials.json"
        || lower == "receipts.json"
        || lower == "equipment.json"
}

public func movedFileName(_ original: String, taken: (String) -> Bool) -> String {
    let safe = original.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "file" : original.trimmingCharacters(in: .whitespacesAndNewlines)
    if !taken(safe) { return safe }
    let parts = stemAndExtension(safe)
    var n = 2
    while n < 10_000 {
        let candidate = "\(parts.stem)_\(n)\(parts.ext)"
        if !taken(candidate) { return candidate }
        n += 1
    }
    return safe
}

public func androidCopyName(_ original: String, taken: (String) -> Bool) -> String {
    let safe = original.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "file" : original.trimmingCharacters(in: .whitespacesAndNewlines)
    if !taken(safe) { return safe }
    let parts = stemAndExtension(safe)
    var n = 1
    while n < 10_000 {
        let candidate = "\(parts.stem) (\(n))\(parts.ext)"
        if !taken(candidate) { return candidate }
        n += 1
    }
    return safe
}

private func stemAndExtension(_ name: String) -> (stem: String, ext: String) {
    guard let dot = name.lastIndex(of: "."), name.distance(from: name.startIndex, to: dot) > 0 else {
        return (name, "")
    }
    return (String(name[..<dot]), String(name[dot...]))
}

public func moveConfirmTitle(count: Int, workOrder: String) -> String {
    let noun = count == 1 ? "file" : "files"
    return "Move \(count) \(noun) to \(workOrder)?"
}

public func moveConfirmNotes(hasStamp: Bool, hasPDF: Bool) -> [String] {
    var notes: [String] = []
    if hasStamp { notes.append(moveStampNote) }
    if hasPDF { notes.append(movePdfNote) }
    return notes
}

public func movedSnack(count: Int, workOrder: String) -> String {
    let noun = count == 1 ? "file" : "files"
    return "Moved \(count) \(noun) to \(workOrder)."
}

public func mediaFolderName(_ kind: MediaKind) -> String {
    switch kind {
    case .photo: return "Photos"
    case .video: return "Videos"
    case .pdf: return "PDFs"
    case .receipt: return "Receipts"
    }
}

public enum SaveBucket { case pictures, movies, downloads }

public func saveBucket(kind: MediaKind, fileName: String) -> SaveBucket {
    if fileName.lowercased().hasSuffix(".zip") { return .downloads }
    switch kind {
    case .video: return .movies
    case .photo, .receipt: return .pictures
    case .pdf: return .downloads
    }
}

public func saveFolderSegment(_ workOrder: String) -> String {
    let cleaned = workOrder
        .replacingOccurrences(of: "[\\\\/:*?\"<>|]", with: " ", options: .regularExpression)
        .trimmingCharacters(in: .whitespacesAndNewlines)
        .replacingOccurrences(of: " +", with: " ", options: .regularExpression)
    let clipped = String(cleaned.prefix(64))
    return clipped.isEmpty ? "Job" : clipped
}

public enum JobImportRules {
    public static let maxEntries = 10_000
    public static let maxUncompressed: Int64 = 4 * 1024 * 1024 * 1024
    public static let maxRatio = 100
    public static let archiveDir = "Imported"
    public static let incomingPrefix = "_incoming_"
    public static let notZip = "That isn't a zip file."
    public static let damaged = "That zip is damaged."
    public static let notJob = "That zip doesn't look like a Cravey job."
    public static let noSpace = "There isn't enough free space for this import."
    public static let tooLarge = "That zip is too large to import."
    public static let unsafe = "That zip isn't safe to import."
}
