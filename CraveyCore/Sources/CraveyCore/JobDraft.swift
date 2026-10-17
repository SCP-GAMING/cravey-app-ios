import Foundation

public struct ProblemEntry: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var complaint: String
    public var notes: String
    public var solution: String

    public init(id: String = "", complaint: String = "", notes: String = "", solution: String = "") {
        self.id = id
        self.complaint = complaint
        self.notes = notes
        self.solution = solution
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

    public init(id: String = "", part: String = "", reason: String = "", details: String = "") {
        self.id = id
        self.part = part
        self.reason = reason
        self.details = details
    }

    public var hasText: Bool {
        !part.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !details.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// The paperwork stored in `job.json`. Field names match the Android file.
public struct JobDraft: Codable, Equatable, Sendable {
    public var version: Int
    public var workOrder: String
    public var folderName: String
    public var cityState: String
    public var customerName: String
    public var technician1: String
    public var technician2: String
    public var reportDate: String
    public var problems: [ProblemEntry]
    public var rewrites: [RewriteItem]

    public init(
        version: Int = 1,
        workOrder: String = "",
        folderName: String = "",
        cityState: String = "",
        customerName: String = "",
        technician1: String = "",
        technician2: String = "",
        reportDate: String = "",
        problems: [ProblemEntry] = [],
        rewrites: [RewriteItem] = []
    ) {
        self.version = version
        self.workOrder = workOrder
        self.folderName = folderName
        self.cityState = cityState
        self.customerName = customerName
        self.technician1 = technician1
        self.technician2 = technician2
        self.reportDate = reportDate
        self.problems = problems
        self.rewrites = rewrites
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
    formatter.locale = Locale(identifier: "en_US")
    formatter.dateFormat = "MMMM d, yyyy"
    return formatter.string(from: date)
}

public enum JobCodec {
    public static func encode(_ draft: JobDraft) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(draft)
    }

    public static func decode(_ data: Data) throws -> JobDraft {
        let decoder = JSONDecoder()
        return try decoder.decode(JobDraft.self, from: data).normalized()
    }
}
