import Foundation

public enum JobStatuses {
    public static let inProgress = "IN_PROGRESS"
    public static let completed = "COMPLETED"
    public static let needsReturn = "NEEDS_RETURN"
    public static let choices = [inProgress, completed, needsReturn]

    public static func parse(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), choices.contains(trimmed) else {
            return nil
        }
        return trimmed
    }

    public static func label(_ stored: String) -> String {
        switch stored {
        case inProgress: return "In progress"
        case completed: return "Completed"
        case needsReturn: return "Needs return"
        default: return ""
        }
    }
}

public enum PhoneNumbers {
    public static let maxLength = 40
    public static let minDigits = 7
    public static let blankMessage = "Type a phone number first."
    public static let invalidMessage = "That doesn't look like a phone number."

    public static func filterTyped(_ raw: String) -> String {
        var out = ""
        for ch in raw {
            if out.count >= maxLength { break }
            if ch.isNumber || ch == " " || "+-().".contains(ch) {
                out.append(ch)
            }
        }
        return out
    }

    public static func normalize(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "" }
        let digits = trimmed.filter(\.isNumber)
        if digits.isEmpty { return "" }
        return trimmed.hasPrefix("+") ? "+" + digits : digits
    }

    public enum Check: Equatable {
        case blank
        case tooShort
        case ready(String)
    }

    public static func check(_ raw: String) -> Check {
        if raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .blank }
        let number = normalize(raw)
        if number.filter(\.isNumber).count < minDigits { return .tooShort }
        return .ready(number)
    }
}

public let reportPhotoLimit = 16
public let reportCaptionLimit = 120

public func sanitizeReportCaption(_ raw: String) -> String {
    String(raw.replacingOccurrences(of: "\r", with: " ").replacingOccurrences(of: "\n", with: " ").prefix(reportCaptionLimit))
}

/// The tag printed over a report photo is one of the photo labels: Before, After, Damage, Serial plate.
public func normalizeReportTag(_ tag: String?) -> String? {
    PhotoLabels.normalize(tag)
}

/// Keeps the report's photos in order: the ones already on it stay where they are, and newly
/// picked ones go on the end, each starting with the label it was given in the gallery.
/// `available` is the photo file names in the job, in the order the gallery shows them.
public func commitReportPhotoSelection(
    existing: [ReportPhoto],
    chosen: Set<String>,
    available: [String],
    labels: [String: String] = [:]
) -> [ReportPhoto] {
    let present = Set(available)
    var seen = Set<String>()
    var kept: [ReportPhoto] = []
    for photo in existing {
        // A photo whose file has gone missing is not dropped just by opening the picker.
        let stays = chosen.contains(photo.fileName) || !present.contains(photo.fileName)
        if stays && seen.insert(photo.fileName).inserted { kept.append(photo) }
    }
    let added = available
        .filter { chosen.contains($0) && seen.insert($0).inserted }
        .map { ReportPhoto(fileName: $0, tag: PhotoLabels.normalize(labels[$0]), caption: "") }
    return cleanedReportPhotos(kept + added)
}

public func toggleReportTag(current: String?, tapped: String) -> String? {
    current == tapped ? nil : tapped
}

public func isSafeReportPhotoName(_ name: String) -> Bool {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty { return false }
    if trimmed.contains("/") || trimmed.contains("\\") || trimmed.contains("..") { return false }
    return true
}

public func cleanedReportPhotos(_ photos: [ReportPhoto]) -> [ReportPhoto] {
    photos.compactMap { photo in
        let name = photo.fileName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isSafeReportPhotoName(name) else { return nil }
        return ReportPhoto(fileName: name, tag: normalizeReportTag(photo.tag), caption: sanitizeReportCaption(photo.caption))
    }.prefix(reportPhotoLimit).map { $0 }
}

public func removeReportPhotos(_ photos: [ReportPhoto], names: Set<String>) -> [ReportPhoto] {
    photos.filter { !names.contains($0.fileName) }
}

public struct EquipmentItem: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var equipment: String
    public var duration: String
    public var notes: String

    public init(id: String = "", equipment: String = "", duration: String = "", notes: String = "") {
        self.id = id
        self.equipment = equipment
        self.duration = duration
        self.notes = notes
    }

    public var hasText: Bool {
        !equipment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !duration.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

public struct EquipmentFile: Codable, Equatable, Sendable {
    public var version: Int
    public var items: [EquipmentItem]
    public init(version: Int = 1, items: [EquipmentItem] = []) {
        self.version = version
        self.items = items
    }
}

public let equipmentFieldLimit = 1_000
public let equipmentEmptyMessage = "Add at least one item before saving."

public func normalizedEquipment(_ items: [EquipmentItem]) -> [EquipmentItem] {
    items.map { item in
        var copy = item
        if copy.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { copy.id = UUID().uuidString }
        copy.equipment = String(copy.equipment.prefix(equipmentFieldLimit))
        copy.duration = String(copy.duration.prefix(equipmentFieldLimit))
        copy.notes = String(copy.notes.prefix(equipmentFieldLimit))
        return copy
    }
}

public func printableEquipment(_ items: [EquipmentItem]) -> [EquipmentItem] {
    items.filter(\.hasText)
}

public func equipmentProgress(_ items: [EquipmentItem]) -> String {
    let count = items.filter(\.hasText).count
    switch count {
    case 0: return "No equipment listed."
    case 1: return "1 item listed."
    default: return "\(count) items listed."
    }
}

public func equipmentForScreen(_ items: [EquipmentItem]) -> [EquipmentItem] {
    let normalized = normalizedEquipment(items)
    return normalized.isEmpty ? [EquipmentItem(id: UUID().uuidString)] : normalized
}

public struct ReceiptEntry: Codable, Equatable, Sendable, Identifiable {
    public var fileName: String
    public var vendor: String
    public var amountCents: Int?
    public var category: String
    public var date: String
    public var note: String
    public var id: String { fileName }

    public init(
        fileName: String = "",
        vendor: String = "",
        amountCents: Int? = nil,
        category: String = "",
        date: String = "",
        note: String = ""
    ) {
        self.fileName = fileName
        self.vendor = vendor
        self.amountCents = amountCents
        self.category = category
        self.date = date
        self.note = note
    }
}

public struct ReceiptFile: Codable, Equatable, Sendable {
    public var version: Int
    public var entries: [ReceiptEntry]
    public init(version: Int = 1, entries: [ReceiptEntry] = []) {
        self.version = version
        self.entries = entries
    }
}

public enum ReceiptCategories {
    public static let choices = [
        "Materials", "Fuel", "Tools and equipment", "Permits and fees", "Meals", "Other",
    ]
}

public let maxReceiptCents = 100_000_000

public func singleLine(_ raw: String) -> String {
    raw.replacingOccurrences(of: "\r\n", with: " ")
        .replacingOccurrences(of: "\n", with: " ")
        .replacingOccurrences(of: "\r", with: " ")
}

public func isoReceiptDate(_ raw: String) -> String {
    let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard text.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil else { return "" }
    return text
}

public func cleanedReceipts(_ entries: [ReceiptEntry]) -> [ReceiptEntry] {
    entries.compactMap { entry in
        let name = entry.fileName.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return nil }
        var copy = entry
        copy.fileName = name
        copy.vendor = String(singleLine(copy.vendor).prefix(80))
        if let cents = copy.amountCents, cents < 0 || cents > maxReceiptCents { copy.amountCents = nil }
        copy.category = String(copy.category.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        copy.date = isoReceiptDate(copy.date)
        copy.note = String(copy.note.trimmingCharacters(in: .whitespacesAndNewlines).prefix(240))
        return copy
    }
}

public struct ReceiptTransfer: Equatable {
    public var source: [ReceiptEntry]
    public var destination: [ReceiptEntry]
}

public func transferReceipts(source: [ReceiptEntry], destination: [ReceiptEntry], renamed: [(String, String)]) -> ReceiptTransfer {
    if renamed.isEmpty { return ReceiptTransfer(source: source, destination: destination) }
    let leaving = Set(renamed.map(\.0))
    let carried = source.filter { leaving.contains($0.fileName) }
    let nextSource = source.filter { !leaving.contains($0.fileName) }
    var nextDest = destination
    for pair in renamed {
        guard let entry = carried.first(where: { $0.fileName == pair.0 }) else { continue }
        nextDest.removeAll { $0.fileName == pair.0 || $0.fileName == pair.1 }
        var moved = entry
        moved.fileName = pair.1
        nextDest.append(moved)
    }
    return ReceiptTransfer(source: nextSource, destination: nextDest)
}

extension JobCodec {
    public static func encodeEquipment(_ items: [EquipmentItem]) throws -> Data {
        try encodeJSON(EquipmentFile(items: normalizedEquipment(items)))
    }

    public static func decodeEquipment(_ data: Data) throws -> [EquipmentItem] {
        normalizedEquipment(try JSONDecoder().decode(EquipmentFile.self, from: data).items)
    }

    public static func encodeReceipts(_ entries: [ReceiptEntry]) throws -> Data {
        try encodeJSON(ReceiptFile(entries: cleanedReceipts(entries)))
    }

    public static func decodeReceipts(_ data: Data) throws -> [ReceiptEntry] {
        cleanedReceipts(try JSONDecoder().decode(ReceiptFile.self, from: data).entries)
    }
}


/// Photos per rewrite item on the Rewrite PDF.
public let rewritePhotoLimit = 6

/// Takes deleted or moved photos off every rewrite item.
public func removeRewritePhotos(_ items: [RewriteItem], names: Set<String>) -> [RewriteItem] {
    if names.isEmpty { return items }
    return items.map { item in
        var next = item
        next.photos.removeAll { names.contains($0) }
        return next
    }
}

/// Adds photos to one item, no repeats, at most `rewritePhotoLimit`. Returns the list and how many didn't fit.
public func addRewritePhotos(_ items: [RewriteItem], id: String, names: [String]) -> ([RewriteItem], Int) {
    var left = 0
    let next = items.map { item -> RewriteItem in
        guard item.id == id else { return item }
        var merged: [String] = []
        for name in item.photos + names where !merged.contains(name) { merged.append(name) }
        left = max(0, merged.count - rewritePhotoLimit)
        var copy = item
        copy.photos = Array(merged.prefix(rewritePhotoLimit))
        return copy
    }
    return (next, left)
}

/// The rewrite photos as report photos: tag "ITEM 2", caption "part — issue".
public func rewritePrintPhotos(_ items: [RewriteItem]) -> [ReportPhoto] {
    items.enumerated().flatMap { index, item -> [ReportPhoto] in
        let caption = [item.part, item.reason]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " \u{2014} ")
        return item.photos.prefix(rewritePhotoLimit).map { ReportPhoto(fileName: $0, tag: "ITEM \(index + 1)", caption: caption) }
    }
}
