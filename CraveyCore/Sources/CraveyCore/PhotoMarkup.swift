import Foundation

/// A quick label on a job photo: Before, After, Damage, or Serial plate. Labels are kept in
/// job.json as `photoLabels`, by file name, the same as the Android app. The code is also the
/// text printed over a photo on the work order PDF, so "SERIAL PLATE" has a space on purpose.
public enum PhotoLabels {
    public static let before = "BEFORE"
    public static let after = "AFTER"
    public static let damage = "DAMAGE"
    public static let serialPlate = "SERIAL PLATE"

    public static let choices = [before, after, damage, serialPlate]

    /// The label as shown on buttons and in the gallery.
    public static func display(_ code: String?) -> String {
        switch code {
        case before: return "Before"
        case after: return "After"
        case damage: return "Damage"
        case serialPlate: return "Serial plate"
        default: return ""
        }
    }

    /// A known label, or nil. Anything else in the file is ignored, never guessed at.
    public static func normalize(_ code: String?) -> String? {
        guard let code, choices.contains(code) else { return nil }
        return code
    }

    /// Drops unknown labels and unsafe file names.
    public static func cleaned(_ labels: [String: String]) -> [String: String] {
        labels.filter { isSafeName($0.key) && choices.contains($0.value) }
    }

    /// Sets the label for a file. A nil or unknown code clears it.
    public static func set(_ labels: [String: String], fileName: String, code: String?) -> [String: String] {
        guard isSafeName(fileName) else { return labels }
        var next = labels
        next[fileName] = normalize(code)
        return next
    }

    /// The label follows a photo when the photo is renamed.
    public static func rename(_ labels: [String: String], from oldName: String, to newName: String) -> [String: String] {
        guard let code = labels[oldName], oldName != newName, isSafeName(newName) else { return labels }
        var next = labels
        next[oldName] = nil
        next[newName] = code
        return next
    }

    /// Labels go away with photos that are deleted or moved to another job.
    public static func remove(_ labels: [String: String], fileNames: Set<String>) -> [String: String] {
        labels.filter { !fileNames.contains($0.key) }
    }

    private static func isSafeName(_ name: String) -> Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !name.contains("/") && !name.contains("\\") && !name.contains("..")
    }
}

/// One text bubble on a photo: a label, plus a dot the label points at. All positions are
/// fractions of the photo (0 = left or top, 1 = right or bottom), so the same bubble lands in
/// the same place on the screen and in the saved full-size copy.
public struct Bubble: Equatable, Identifiable, Sendable {
    public var id: Int
    public var text: String
    public var labelX: Double
    public var labelY: Double
    public var targetX: Double
    public var targetY: Double

    public init(id: Int, text: String, labelX: Double, labelY: Double, targetX: Double, targetY: Double) {
        self.id = id
        self.text = text
        self.labelX = labelX
        self.labelY = labelY
        self.targetX = targetX
        self.targetY = targetY
    }
}

public enum PhotoBubbles {
    public static let maxText = 80
    private static let spaces = Pattern(#"\s+"#)
    private static let markedTail = Pattern(#"\s+marked(\s+\(\d+\))?$"#)

    /// One line, trimmed, and short enough to stay a label instead of a paragraph.
    public static func cleanText(_ raw: String) -> String {
        let oneLine = spaces.replacing(raw, with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return String(oneLine.prefix(maxText)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func clamp01(_ value: Double) -> Double { min(max(value, 0), 1) }

    /// A new bubble near the top, stepped down for each bubble already there so they don't
    /// stack, with its dot below it ready to be dragged onto the problem.
    public static func newBubble(id: Int, text: String, alreadyThere: Int) -> Bubble {
        let step = Double(((alreadyThere % 5) + 5) % 5)
        let labelY = 0.14 + 0.13 * step
        return Bubble(id: id, text: cleanText(text), labelX: 0.5, labelY: labelY, targetX: 0.5, targetY: clamp01(labelY + 0.28))
    }

    public static func moveLabel(_ bubble: Bubble, dx: Double, dy: Double) -> Bubble {
        var next = bubble
        next.labelX = clamp01(bubble.labelX + dx)
        next.labelY = clamp01(bubble.labelY + dy)
        return next
    }

    public static func moveTarget(_ bubble: Bubble, dx: Double, dy: Double) -> Bubble {
        var next = bubble
        next.targetX = clamp01(bubble.targetX + dx)
        next.targetY = clamp01(bubble.targetY + dy)
        return next
    }

    /// The file name for the marked-up copy: "IMG_1.jpg" becomes "IMG_1 marked.jpg". A copy that
    /// is marked up again keeps one "marked", and the caller adds "(2)" if the name is taken.
    public static func markedName(_ original: String) -> String {
        let stem: String
        if let dot = original.lastIndex(of: ".") {
            stem = String(original[..<dot])
        } else {
            stem = original
        }
        let base = markedTail.replacing(stem, with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        return "\(base.isEmpty ? "photo" : base) marked.jpg"
    }
}

/// Something the Finish job check found missing. The job can still be finished without it.
public enum FinishIssue: String, CaseIterable, Identifiable, Sendable {
    case customer, workOrder, photos, signatures, checklist, status
    public var id: String { rawValue }
}

/// What the check looks at. Plain values so it can be tested without a phone.
public struct FinishFacts: Equatable, Sendable {
    public var customerName: String
    public var customerAddress: String
    public var cityState: String
    /// True when at least one line of the work order (complaint, notes, or solution) has words in it.
    public var workOrderWritten: Bool
    public var photoCount: Int
    public var signaturesSaved: Bool
    public var checklistTotal: Int
    public var checklistDone: Int
    public var status: String?

    public init(
        customerName: String, customerAddress: String, cityState: String, workOrderWritten: Bool,
        photoCount: Int, signaturesSaved: Bool, checklistTotal: Int, checklistDone: Int, status: String?
    ) {
        self.customerName = customerName
        self.customerAddress = customerAddress
        self.cityState = cityState
        self.workOrderWritten = workOrderWritten
        self.photoCount = photoCount
        self.signaturesSaved = signaturesSaved
        self.checklistTotal = checklistTotal
        self.checklistDone = checklistDone
        self.status = status
    }
}

public enum FinishCheck {
    private static func blank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Everything worth a second look before the job is sent in, in the order it is fixed on the job page.
    public static func issues(_ facts: FinishFacts) -> [FinishIssue] {
        var found: [FinishIssue] = []
        if blank(facts.customerName) || blank(facts.customerAddress) || blank(facts.cityState) { found.append(.customer) }
        if !facts.workOrderWritten { found.append(.workOrder) }
        if facts.photoCount <= 0 { found.append(.photos) }
        if !facts.signaturesSaved { found.append(.signatures) }
        if facts.checklistTotal > 0 && facts.checklistDone < facts.checklistTotal { found.append(.checklist) }
        // "Needs return" is a real answer. Only a job nobody has marked is flagged.
        if facts.status != JobStatuses.completed && facts.status != JobStatuses.needsReturn { found.append(.status) }
        return found
    }

    /// One line saying what is missing, in plain words.
    public static func describe(_ issue: FinishIssue, _ facts: FinishFacts) -> String {
        switch issue {
        case .customer:
            var missing: [String] = []
            if blank(facts.customerName) { missing.append("name") }
            if blank(facts.customerAddress) { missing.append("address") }
            if blank(facts.cityState) { missing.append("city and state") }
            return "Customer \(joinWords(missing)) \(missing.count == 1 ? "is" : "are") blank"
        case .workOrder: return "Nothing is written on the work order"
        case .photos: return "No photos in this job"
        case .signatures: return "No signatures"
        case .checklist:
            let left = facts.checklistTotal - facts.checklistDone
            return left == 1 ? "1 checklist item is not done" : "\(left) checklist items are not done"
        case .status: return "Status is not Completed or Needs return"
        }
    }

    private static func joinWords(_ words: [String]) -> String {
        switch words.count {
        case 0: return ""
        case 1: return words[0]
        case 2: return "\(words[0]) and \(words[1])"
        default: return words.dropLast().joined(separator: ", ") + ", and " + (words.last ?? "")
        }
    }
}
