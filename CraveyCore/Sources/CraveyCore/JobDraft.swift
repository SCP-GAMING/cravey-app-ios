import Foundation

public struct ProblemEntry: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var complaint: String
    public var notes: String
    public var solution: String
    /// Checked on the Work order page when this piece of work is finished.
    public var done: Bool

    public init(id: String = "", complaint: String = "", notes: String = "", solution: String = "", done: Bool = false) {
        self.id = id
        self.complaint = complaint
        self.notes = notes
        self.solution = solution
        self.done = done
    }

    private enum CodingKeys: String, CodingKey { case id, complaint, notes, solution, done }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? ""
        complaint = try c.decodeIfPresent(String.self, forKey: .complaint) ?? ""
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        solution = try c.decodeIfPresent(String.self, forKey: .solution) ?? ""
        done = (try? c.decodeIfPresent(Bool.self, forKey: .done)) ?? false
    }

    public var hasText: Bool {
        !complaint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !solution.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

public struct RewriteItem: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var part: String
    public var reason: String
    public var details: String
    /// Photo file names from this job's Photos folder, printed with this item on the Rewrite PDF.
    public var photos: [String]

    public init(id: String = "", part: String = "", reason: String = "", details: String = "", photos: [String] = []) {
        self.id = id
        self.part = part
        self.reason = reason
        self.details = details
        self.photos = photos
    }

    private enum CodingKeys: String, CodingKey { case id, part, reason, details, photos }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? ""
        part = try c.decodeIfPresent(String.self, forKey: .part) ?? ""
        reason = try c.decodeIfPresent(String.self, forKey: .reason) ?? ""
        details = try c.decodeIfPresent(String.self, forKey: .details) ?? ""
        photos = (try? c.decodeIfPresent([String].self, forKey: .photos)) ?? []
    }

    public var hasText: Bool {
        !part.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !details.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

public struct ReportPhoto: Codable, Equatable, Sendable, Identifiable {
    public var fileName: String
    public var tag: String?
    public var caption: String
    public var id: String { fileName }

    public init(fileName: String = "", tag: String? = nil, caption: String = "") {
        self.fileName = fileName
        self.tag = tag
        self.caption = caption
    }
}

/// The paperwork stored in `job.json`. Field names match the Android file.
public struct JobDraft: Codable, Equatable, Sendable {
    public var version: Int
    public var workOrder: String
    public var folderName: String
    public var cityState: String
    public var customerName: String
    public var customerAddress: String
    public var customerPhone: String
    public var technician1: String
    public var technician2: String
    public var reportDate: String
    public var problems: [ProblemEntry]
    public var rewrites: [RewriteItem]
    public var reportPhotos: [ReportPhoto]
    /// Photo file name to its quick label (see PhotoLabels). Absent on jobs saved before labels existed.
    public var photoLabels: [String: String]
    /// Absent on jobs saved before statuses existed. Never inferred.
    public var status: String?
    /// The service summary (airflow report) page. Absent on jobs saved before it existed.
    public var summary: ServiceSummary
    /// Why this is a heavy stop ("active leak, mold"). Blank when it isn't one.
    public var heavyStop: String
    /// The work order this return job continues, e.g. "72394". Blank for a first visit.
    public var returnOf: String

    public init(
        version: Int = 1,
        workOrder: String = "",
        folderName: String = "",
        cityState: String = "",
        customerName: String = "",
        customerAddress: String = "",
        customerPhone: String = "",
        technician1: String = "",
        technician2: String = "",
        reportDate: String = "",
        problems: [ProblemEntry] = [],
        rewrites: [RewriteItem] = [],
        reportPhotos: [ReportPhoto] = [],
        photoLabels: [String: String] = [:],
        status: String? = nil,
        summary: ServiceSummary = ServiceSummary(),
        heavyStop: String = "",
        returnOf: String = ""
    ) {
        self.version = version
        self.workOrder = workOrder
        self.folderName = folderName
        self.cityState = cityState
        self.customerName = customerName
        self.customerAddress = customerAddress
        self.customerPhone = customerPhone
        self.technician1 = technician1
        self.technician2 = technician2
        self.reportDate = reportDate
        self.problems = problems
        self.rewrites = rewrites
        self.reportPhotos = reportPhotos
        self.photoLabels = photoLabels
        self.status = status
        self.summary = summary
        self.heavyStop = heavyStop
        self.returnOf = returnOf
    }

    private enum CodingKeys: String, CodingKey {
        case version, workOrder, folderName, cityState, customerName, customerAddress, customerPhone
        case technician1, technician2, reportDate, problems, rewrites, reportPhotos, photoLabels, status, summary
        case heavyStop, returnOf
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 1
        workOrder = try container.decodeIfPresent(String.self, forKey: .workOrder) ?? ""
        folderName = try container.decodeIfPresent(String.self, forKey: .folderName) ?? ""
        cityState = try container.decodeIfPresent(String.self, forKey: .cityState) ?? ""
        customerName = try container.decodeIfPresent(String.self, forKey: .customerName) ?? ""
        customerAddress = try container.decodeIfPresent(String.self, forKey: .customerAddress) ?? ""
        customerPhone = try container.decodeIfPresent(String.self, forKey: .customerPhone) ?? ""
        technician1 = try container.decodeIfPresent(String.self, forKey: .technician1) ?? ""
        technician2 = try container.decodeIfPresent(String.self, forKey: .technician2) ?? ""
        reportDate = try container.decodeIfPresent(String.self, forKey: .reportDate) ?? ""
        problems = try container.decodeIfPresent([ProblemEntry].self, forKey: .problems) ?? []
        rewrites = try container.decodeIfPresent([RewriteItem].self, forKey: .rewrites) ?? []
        reportPhotos = try container.decodeIfPresent([ReportPhoto].self, forKey: .reportPhotos) ?? []
        // A file with something unexpected under photoLabels still opens. The labels are just left off.
        photoLabels = (try? container.decodeIfPresent([String: String].self, forKey: .photoLabels)) ?? [:]
        status = try container.decodeIfPresent(String.self, forKey: .status)
        // A file with something unexpected under summary still opens. The summary just starts blank.
        summary = (try? container.decodeIfPresent(ServiceSummary.self, forKey: .summary)) ?? ServiceSummary()
        heavyStop = (try? container.decodeIfPresent(String.self, forKey: .heavyStop)) ?? ""
        returnOf = (try? container.decodeIfPresent(String.self, forKey: .returnOf)) ?? ""
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(version, forKey: .version)
        try container.encode(workOrder, forKey: .workOrder)
        try container.encode(folderName, forKey: .folderName)
        try container.encode(cityState, forKey: .cityState)
        try container.encode(customerName, forKey: .customerName)
        try container.encode(customerAddress, forKey: .customerAddress)
        try container.encode(customerPhone, forKey: .customerPhone)
        try container.encode(technician1, forKey: .technician1)
        try container.encode(technician2, forKey: .technician2)
        try container.encode(reportDate, forKey: .reportDate)
        try container.encode(problems, forKey: .problems)
        try container.encode(rewrites, forKey: .rewrites)
        try container.encode(reportPhotos, forKey: .reportPhotos)
        try container.encode(photoLabels, forKey: .photoLabels)
        if let status = JobStatuses.parse(status) {
            try container.encode(status, forKey: .status)
        }
        try container.encode(summary, forKey: .summary)
        try container.encode(heavyStop, forKey: .heavyStop)
        try container.encode(returnOf, forKey: .returnOf)
    }

    public func normalized(today: Date = Date(), newID: () -> String = { UUID().uuidString }) -> JobDraft {
        var copy = self
        let folder = folderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? workOrder : folderName
        copy.folderName = folder
        copy.workOrder = workOrder.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? folder : workOrder
        if copy.reportDate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            copy.reportDate = todayLabel(today)
        }
        let problemsFixed = problems.map { item -> ProblemEntry in
            var row = item
            if row.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { row.id = newID() }
            return row
        }
        copy.customerPhone = PhoneNumbers.filterTyped(customerPhone)
        copy.reportPhotos = cleanedReportPhotos(reportPhotos)
        copy.photoLabels = PhotoLabels.cleaned(photoLabels)
        copy.status = JobStatuses.parse(status)
        copy.summary = summary.cleaned(newID: newID)
        copy.problems = problemsFixed.isEmpty ? [ProblemEntry(id: newID())] : problemsFixed
        let rewritesFixed = rewrites.map { item -> RewriteItem in
            var row = item
            if row.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { row.id = newID() }
            return row
        }
        copy.rewrites = rewritesFixed.isEmpty ? [RewriteItem(id: newID())] : rewritesFixed
        return copy
    }
}

public func todayLabel(_ date: Date = Date()) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "MMMM d, yyyy"
    return formatter.string(from: date)
}

public struct ChecklistItem: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var text: String
    public var done: Bool

    public init(id: String = "", text: String = "", done: Bool = false) {
        self.id = id
        self.text = text
        self.done = done
    }
}

public struct ChecklistFile: Codable, Equatable, Sendable {
    public var version: Int
    public var items: [ChecklistItem]

    public init(version: Int = 1, items: [ChecklistItem] = []) {
        self.version = version
        self.items = items
    }
}

public struct MaterialItem: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var text: String
    public var picked: Bool

    public init(id: String = "", text: String = "", picked: Bool = false) {
        self.id = id
        self.text = text
        self.picked = picked
    }
}

public struct MaterialsFile: Codable, Equatable, Sendable {
    public var version: Int
    public var items: [MaterialItem]
    public var notes: String

    public init(version: Int = 1, items: [MaterialItem] = [], notes: String = "") {
        self.version = version
        self.items = items
        self.notes = notes
    }
}

public func checklistProgress(_ items: [ChecklistItem]) -> String {
    if items.isEmpty { return "No items yet." }
    let done = items.filter(\.done).count
    return "\(done) of \(items.count) completed"
}

public func materialsProgress(_ file: MaterialsFile) -> String {
    if file.items.isEmpty {
        return file.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "No materials yet."
            : "Special notes saved."
    }
    let picked = file.items.filter(\.picked).count
    let line = "\(picked) of \(file.items.count) picked up"
    return file.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? line : "\(line). Notes saved."
}

public enum JobCodec {
    /// Writes the draft and keeps top-level keys already in `previous` that this app does not model.
    /// A missing status is left out of the file.
    public static func encode(_ draft: JobDraft, previous: Data? = nil) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let freshData = try encoder.encode(draft)
        var fresh = try jsonObject(freshData)
        if JobStatuses.parse(draft.status) == nil {
            fresh.removeValue(forKey: "status")
        } else if let status = JobStatuses.parse(draft.status) {
            fresh["status"] = status
        }
        var merged = fresh
        if let previous, let prior = try? jsonObject(previous) {
            merged = prior
            for (key, value) in fresh {
                merged[key] = value
            }
            if JobStatuses.parse(draft.status) == nil {
                merged.removeValue(forKey: "status")
            }
        }
        let out = try JSONSerialization.data(withJSONObject: merged, options: [.prettyPrinted, .sortedKeys])
        if let text = String(data: out, encoding: .utf8), !text.hasSuffix("\n") {
            return Data((text + "\n").utf8)
        }
        return out
    }

    public static func decode(_ data: Data) throws -> JobDraft {
        try JSONDecoder().decode(JobDraft.self, from: data).normalized()
    }

    private static func jsonObject(_ data: Data) throws -> [String: Any] {
        let object = try JSONSerialization.jsonObject(with: data)
        guard let dictionary = object as? [String: Any] else {
            throw JobStoreError.missingFolder
        }
        return dictionary
    }

    /// Writes the checklist as it is, including a blank line still being typed.
    public static func encodeChecklist(_ items: [ChecklistItem]) throws -> Data {
        try encodeJSON(ChecklistFile(items: items))
    }

    public static func decodeChecklist(_ data: Data) throws -> [ChecklistItem] {
        let file = try JSONDecoder().decode(ChecklistFile.self, from: data)
        return file.items.compactMap { item in
            let text = item.text
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return nil }
            var copy = item
            if copy.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                copy.id = UUID().uuidString
            }
            return copy
        }
    }

    public static func encodeMaterials(_ file: MaterialsFile) throws -> Data {
        try encodeJSON(file)
    }

    public static func decodeMaterials(_ data: Data) throws -> MaterialsFile {
        var file = try JSONDecoder().decode(MaterialsFile.self, from: data)
        file.items = file.items.compactMap { item in
            if item.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return nil }
            var copy = item
            if copy.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                copy.id = UUID().uuidString
            }
            return copy
        }
        return file
    }

    static func encodeJSON<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(value)
    }
}
