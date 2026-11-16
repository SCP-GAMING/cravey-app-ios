import Foundation

// The service summary (airflow report). The rules and the saved shape match the Android app's
// ServiceSummary, SummaryTotals, SummarySpeech and SummaryScan, so a job moves between phones.

/// One room on the service summary. Every box is text, so "256 – 270" and "n/a" can be written.
public struct SummaryRoom: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var room: String
    public var measured: String
    public var design: String
    public var cooling: String

    public init(id: String = "", room: String = "", measured: String = "", design: String = "", cooling: String = "") {
        self.id = id
        self.room = room
        self.measured = measured
        self.design = design
        self.cooling = cooling
    }

    private enum CodingKeys: String, CodingKey { case id, room, measured, design, cooling }

    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        id = try box.decodeIfPresent(String.self, forKey: .id) ?? ""
        room = try box.decodeIfPresent(String.self, forKey: .room) ?? ""
        measured = try box.decodeIfPresent(String.self, forKey: .measured) ?? ""
        design = try box.decodeIfPresent(String.self, forKey: .design) ?? ""
        cooling = try box.decodeIfPresent(String.self, forKey: .cooling) ?? ""
    }

    public var hasText: Bool {
        [room, measured, design, cooling].contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
}

/// What the tech fills in for the service summary PDF. City, customer, address, phone,
/// technicians, and status come from the job itself and are not kept here. Rooms start empty
/// and are added one at a time, since every home is different.
public struct ServiceSummary: Codable, Equatable, Sendable {
    public var propertyModel: String
    public var dateTime: String
    public var issue: String
    public var workPerformed: String
    public var designTotal: String
    public var coolingTarget: String
    public var rooms: [SummaryRoom]
    public var totalNote: String
    public var materials: String
    public var conditionFound: String
    public var nextSteps: String

    public init(
        propertyModel: String = "",
        dateTime: String = "",
        issue: String = "",
        workPerformed: String = "",
        designTotal: String = "",
        coolingTarget: String = "",
        rooms: [SummaryRoom] = [],
        totalNote: String = "",
        materials: String = "",
        conditionFound: String = "",
        nextSteps: String = ""
    ) {
        self.propertyModel = propertyModel
        self.dateTime = dateTime
        self.issue = issue
        self.workPerformed = workPerformed
        self.designTotal = designTotal
        self.coolingTarget = coolingTarget
        self.rooms = rooms
        self.totalNote = totalNote
        self.materials = materials
        self.conditionFound = conditionFound
        self.nextSteps = nextSteps
    }

    private enum CodingKeys: String, CodingKey {
        case propertyModel, dateTime, issue, workPerformed, designTotal, coolingTarget
        case rooms, totalNote, materials, conditionFound, nextSteps
    }

    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        func text(_ key: CodingKeys) throws -> String { try box.decodeIfPresent(String.self, forKey: key) ?? "" }
        propertyModel = try text(.propertyModel)
        dateTime = try text(.dateTime)
        issue = try text(.issue)
        workPerformed = try text(.workPerformed)
        designTotal = try text(.designTotal)
        coolingTarget = try text(.coolingTarget)
        rooms = try box.decodeIfPresent([SummaryRoom].self, forKey: .rooms) ?? []
        totalNote = try text(.totalNote)
        materials = try text(.materials)
        conditionFound = try text(.conditionFound)
        nextSteps = try text(.nextSteps)
    }

    public var hasText: Bool {
        let boxes = [propertyModel, dateTime, issue, workPerformed, designTotal, coolingTarget, totalNote, materials, conditionFound, nextSteps]
        return boxes.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } || rooms.contains { $0.hasText }
    }

    /// Rooms get ids and every box is cut to its limit. Blank rooms are kept so a list in progress reopens the same.
    public func cleaned(newID: () -> String = { UUID().uuidString }) -> ServiceSummary {
        var copy = self
        copy.propertyModel = String(propertyModel.prefix(summaryShortLimit))
        copy.dateTime = String(dateTime.prefix(summaryShortLimit))
        copy.issue = String(issue.prefix(summaryFieldLimit))
        copy.workPerformed = String(workPerformed.prefix(summaryFieldLimit))
        copy.designTotal = String(designTotal.prefix(summaryShortLimit))
        copy.coolingTarget = String(coolingTarget.prefix(summaryShortLimit))
        copy.rooms = rooms.prefix(summaryRoomLimit).map { room in
            SummaryRoom(
                id: room.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? newID() : room.id,
                room: String(room.room.prefix(summaryShortLimit)),
                measured: String(room.measured.prefix(summaryShortLimit)),
                design: String(room.design.prefix(summaryShortLimit)),
                cooling: String(room.cooling.prefix(summaryShortLimit))
            )
        }
        copy.totalNote = String(totalNote.prefix(summaryFieldLimit))
        copy.materials = String(materials.prefix(summaryFieldLimit))
        copy.conditionFound = String(conditionFound.prefix(summaryFieldLimit))
        copy.nextSteps = String(nextSteps.prefix(summaryFieldLimit))
        return copy
    }
}

public let summaryFieldLimit = 4_000
public let summaryShortLimit = 240
public let summaryRoomLimit = 60
public let summaryEmptyMessage = "Fill in at least one box or add a room before saving."

/// Progress line under the Service summary button.
public func summaryProgress(_ summary: ServiceSummary) -> String {
    let rooms = summary.rooms.filter { $0.hasText }.count
    if rooms == 1 { return "1 room listed." }
    if rooms > 1 { return "\(rooms) rooms listed." }
    return summary.hasText ? "Started. No rooms yet." : "Not started."
}

private let summaryNumber = #"\d[\d,]*(?:\.\d+)?"#

private func summaryMatches(_ pattern: String, in text: String, ignoreCase: Bool = true) -> [(range: Range<String.Index>, text: String)] {
    guard let regex = try? NSRegularExpression(pattern: pattern, options: ignoreCase ? [.caseInsensitive] : []) else { return [] }
    return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { result in
        Range(result.range, in: text).map { ($0, String(text[$0])) }
    }
}

/// The measured airflow added up across the rooms. A room written as a range counts at both ends.
public enum SummaryTotals {
    /// The low and high ends of one measured box. "256 – 270 CFM" is 256 and 270. Nil when it has no number.
    public static func range(_ measured: String) -> (low: Double, high: Double)? {
        let found = summaryMatches(summaryNumber, in: measured).compactMap { Double($0.text.replacingOccurrences(of: ",", with: "")) }
        guard let low = found.first else { return nil }
        let high = found.count >= 2 ? found[1] : low
        return (min(low, high), max(low, high))
    }

    /// "989 CFM", or "989 – 1,003 CFM" when any room was a range. Empty when no room has a number.
    public static func measuredTotal(_ rooms: [SummaryRoom]) -> String {
        let ranges = rooms.compactMap { range($0.measured) }
        if ranges.isEmpty { return "" }
        let low = ranges.reduce(0) { $0 + $1.low }
        let high = ranges.reduce(0) { $0 + $1.high }
        return low == high ? "\(grouped(low)) CFM" : "\(grouped(low)) – \(grouped(high)) CFM"
    }

    /// 1003.0 is "1,003". 12.5 stays "12.5".
    public static func grouped(_ value: Double) -> String {
        let whole = Int(value)
        var digits = ""
        for (index, character) in String(whole).reversed().enumerated() {
            if index > 0 && index % 3 == 0 { digits.append(",") }
            digits.append(character)
        }
        let text = String(digits.reversed())
        let part = value - Double(whole)
        return part < 0.05 ? text : text + "." + String(Int(part * 10))
    }

    private static let bare = Pattern(#"\d[\d,]*(?:\.\d+)?(?:\s*[-–—]\s*\d[\d,]*(?:\.\d+)?)?"#)

    /// A measured box as it prints: a bare number gets "CFM" after it. Anything else prints as typed.
    public static func measuredCell(_ measured: String) -> String {
        let text = measured.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return "" }
        return bare.matches(text) ? text + " CFM" : text
    }
}

/// One room said out loud: "bedroom two measured 111 design 108 cooling 116".
public enum SummarySpeech {
    private static let keyed = #"\b(measured|measure|design|designed|cooling|cool)\b"#
    private static let amount = #"\d[\d,]*(?:\.\d+)?(?:\s*(?:to|through|-|–|—)\s*\d[\d,]*(?:\.\d+)?)?"#

    /// Splits what was said into the four boxes. The words "measured", "design", and "cooling"
    /// mark the numbers. With none of those words, the last three numbers are taken in that
    /// order. Anything else is the room name.
    public static func parseRoom(_ spoken: String) -> SummaryRoom {
        let text = spoken.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        if text.isEmpty { return SummaryRoom() }
        let marks = summaryMatches(keyed, in: text)
        if !marks.isEmpty {
            var measured = ""
            var design = ""
            var cooling = ""
            for (index, mark) in marks.enumerated() {
                let end = index + 1 < marks.count ? marks[index + 1].range.lowerBound : text.endIndex
                let value = summaryMatches(amount, in: String(text[mark.range.upperBound..<end])).first.map { tidy($0.text) } ?? ""
                switch String(mark.text.lowercased().prefix(4)) {
                case "meas": if measured.isEmpty { measured = value }
                case "desi": if design.isEmpty { design = value }
                case "cool": if cooling.isEmpty { cooling = value }
                default: break
                }
            }
            return SummaryRoom(room: name(String(text[..<marks[0].range.lowerBound])), measured: measured, design: design, cooling: cooling)
        }
        let numbers = summaryMatches(amount, in: text)
        if numbers.count >= 3 {
            let last = Array(numbers.suffix(3))
            return SummaryRoom(
                room: name(String(text[..<last[0].range.lowerBound])),
                measured: tidy(last[0].text),
                design: tidy(last[1].text),
                cooling: tidy(last[2].text)
            )
        }
        return SummaryRoom(room: name(text))
    }

    private static func tidy(_ value: String) -> String {
        value.replacingOccurrences(of: #"\s*(?:to|through|-|–|—)\s*"#, with: " – ", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespaces)
    }

    private static func name(_ raw: String) -> String {
        let edges = CharacterSet(charactersIn: ",:-.").union(.whitespaces)
        let cleaned = raw.trimmingCharacters(in: edges)
        return cleaned.prefix(1).uppercased() + cleaned.dropFirst()
    }
}

/// What a photo or PDF of a summary sheet gave. `customer` is only used when the job has no customer yet.
public struct ScannedSummary: Equatable, Sendable {
    public var summary: ServiceSummary
    public var customer: String

    public init(summary: ServiceSummary = ServiceSummary(), customer: String = "") {
        self.summary = summary
        self.customer = customer
    }

    public var isEmpty: Bool { !summary.hasText && customer.isEmpty }
}

/// Reads a work order summary sheet, typed or printed by this app, from the lines of text found
/// on it. It knows two layouts: the plain list ("Bedroom #2: 111 CFM (Design: 108 / Cooling:
/// 116)") and this app's own table (ROOM, MEASURED, DESIGN, COOLING columns). Smudged or
/// handwritten parts may come out wrong or missing, so the form is always shown for checking.
public enum SummaryScan {
    private static let num = summaryNumber
    private static let measure = num + #"(?:\s*[-–—~]+\s*"# + num + ")?"

    private static let listRoom = Pattern(
        #"^(.{2,60}?)\s*[:;]\s*~?\s*("# + measure + #")\s*C\s?F\s?M\b\.?\s*[(\[{]?\s*[A-Za-z]{4,8}\s*[:;.]?\s*("# + num
            + #")\s*[/|\\]\s*[A-Za-z]{5,8}\s*[:;.]?\s*("# + num + ")",
        ignoreCase: true
    )
    private static let tableRoom = Pattern(
        #"^(.{2,60}?)\s+("# + measure + #")\s*C\s?F\s?M\b\.?\s+("# + num + #")\s+("# + num + #")\s*$"#, ignoreCase: true
    )
    private static let designTotal = Pattern(#"design\s+total\s*[:;]?\s*("# + num + ")", ignoreCase: true)
    private static let coolingTarget = Pattern(#"cooling\s+target\s*[:;]?\s*("# + num + ")", ignoreCase: true)
    private static let note = Pattern(#"\(\s*note\s*[:;]\s*(.+)$"#, ignoreCase: true)

    private static let clientProperty = Pattern(#"^client\s*/\s*property\s*[:;]?\s*(.*)$"#, ignoreCase: true)
    private static let customerLabel = Pattern(#"^customer\s*[:;]?\s+(.+)$"#, ignoreCase: true)
    private static let propertyLabel = Pattern(#"^property\s*/\s*model\s*[:;]?\s*(.*)$"#, ignoreCase: true)
    private static let dateTime = Pattern(#"^date\s*/\s*time\s*[:;]?\s*(.*)$"#, ignoreCase: true)
    private static let conditionFound = Pattern(#"^condition\s+found\s*[:;]?\s*(.*)$"#, ignoreCase: true)
    private static let nextSteps = Pattern(#"^next\s+steps?(?:\s*/\s*follow\s*-?\s*up)?\s*[:;]?\s*(.*)$"#, ignoreCase: true)
    private static let verifiedTotal = Pattern(#"^verified\s+total\b"#, ignoreCase: true)
    private static let perRoom = Pattern(#"^recorded\b.*\bper\s+room\s*[:;]?$"#, ignoreCase: true)
    private static let placeholder = Pattern(#"\[.*\]"#)

    private enum Part { case top, issue, work, materials, findings, condition, next, sign }

    private static let headings: [(Pattern, Part)] = [
        (Pattern(#"^issue\s+reported\b"#, ignoreCase: true), .issue),
        (Pattern(#"^work\s+performed\b"#, ignoreCase: true), .work),
        (Pattern(#"^materials?\s*(?:&|and)\s*equipment(?:\s+used)?\b"#, ignoreCase: true), .materials),
        (Pattern(#"^findings?\s*(?:&|and)\s*recommendations?\b"#, ignoreCase: true), .findings),
        (Pattern(#"^sign\s*-?\s*off\b"#, ignoreCase: true), .sign),
    ]

    /// Lines that are furniture on a printed page, not something the tech wrote.
    private static let furniture = [
        Pattern(#"^the\s+cravey\s+app\b"#, ignoreCase: true),
        Pattern(#"^page\s+\d+\s+of\s+\d+$"#, ignoreCase: true),
        Pattern(#"^room\s+measured\s+design\s+cooling$"#, ignoreCase: true),
        Pattern(#"^(?:hvac|service)\s+summary\b"#, ignoreCase: true),
        Pattern(#"^work\s+order\s+summary$"#, ignoreCase: true),
        Pattern(#"^job\s+details$"#, ignoreCase: true),
        Pattern(#"^\(continued\)$"#, ignoreCase: true),
        Pattern(#"^\d+\s*·\s*work order summary"#, ignoreCase: true),
    ]

    public static func parse(_ rows: [String]) -> ScannedSummary {
        var part = Part.top
        var customer = ""
        var property = ""
        var date = ""
        var design = ""
        var cooling = ""
        var totalNote = ""
        var issue: [String] = []
        var work: [String] = []
        var materials: [String] = []
        var condition: [String] = []
        var next: [String] = []
        var rooms: [SummaryRoom] = []
        var afterRooms: [String] = []
        let bullets = CharacterSet(charactersIn: "•-*·○▪").union(.whitespaces)

        for raw in rows {
            var line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            while let first = line.unicodeScalars.first, bullets.contains(first) { line.removeFirst() }
            line = line.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || furniture.contains(where: { $0.contains(line) }) { continue }

            if design.isEmpty, let found = designTotal.find(line) { design = found[1] }
            if cooling.isEmpty, let found = coolingTarget.find(line) { cooling = found[1] }

            if let heading = headings.first(where: { $0.0.contains(line) }) {
                part = heading.1
                continue
            }
            if part == .sign { continue }
            if let found = conditionFound.find(line) {
                part = .condition
                let rest = found[1].trimmingCharacters(in: .whitespaces)
                if !rest.isEmpty { condition.append(rest) }
                continue
            }
            if let found = nextSteps.find(line) {
                part = .next
                let rest = found[1].trimmingCharacters(in: .whitespaces)
                if !rest.isEmpty { next.append(rest) }
                continue
            }
            if part == .top || part == .issue || part == .work, let room = listRoom.find(line) ?? tableRoom.find(line) {
                rooms.append(SummaryRoom(
                    room: room[1].trimmingCharacters(in: CharacterSet(charactersIn: ":;").union(.whitespaces)),
                    measured: room[2].replacingOccurrences(of: #"\s*[-–—~]+\s*"#, with: " – ", options: .regularExpression)
                        .trimmingCharacters(in: .whitespaces),
                    design: room[3],
                    cooling: room[4]
                ))
                part = .work
                continue
            }
            switch part {
            case .top:
                if let found = clientProperty.find(line) {
                    let pieces = found[1].split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
                        .map { $0.trimmingCharacters(in: .whitespaces) }
                    if customer.isEmpty { customer = pieces.first ?? "" }
                    if property.isEmpty { property = pieces.count > 1 ? pieces[1] : "" }
                }
                if customer.isEmpty, let found = customerLabel.find(line) { customer = found[1].trimmingCharacters(in: .whitespaces) }
                if property.isEmpty, let found = propertyLabel.find(line) { property = found[1].trimmingCharacters(in: .whitespaces) }
                if date.isEmpty, let found = dateTime.find(line) { date = found[1].trimmingCharacters(in: .whitespaces) }
            case .issue:
                issue.append(line)
            case .work:
                if perRoom.contains(line) { break }
                if rooms.isEmpty && !verifiedTotal.contains(line) { work.append(line) } else { afterRooms.append(line) }
            case .materials:
                materials.append(line)
            case .findings, .condition:
                condition.append(line)
            case .next:
                next.append(line)
            case .sign:
                break
            }
        }
        // A total can be split over two lines of the page ("Cooling" / "Target: 1,203").
        let whole = rows.map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
        if design.isEmpty, let found = designTotal.find(whole) { design = found[1] }
        if cooling.isEmpty, let found = coolingTarget.find(whole) { cooling = found[1] }
        // The line under the rooms: "Verified total ... (Note: Hall register not listed)."
        if let found = note.find(afterRooms.joined(separator: " ")) {
            totalNote = found[1].trimmingCharacters(in: CharacterSet(charactersIn: ")].").union(.whitespaces))
        }

        // A placeholder left in a template ("[Date] | [Start Time – End Time]") is not an answer.
        func real(_ text: String) -> String {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return placeholder.matches(trimmed) ? "" : trimmed
        }
        func joined(_ lines: [String]) -> String {
            real(lines.joined(separator: " ").replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression))
        }

        return ScannedSummary(
            summary: ServiceSummary(
                propertyModel: real(property),
                dateTime: real(date),
                issue: joined(issue),
                workPerformed: joined(work),
                designTotal: design,
                coolingTarget: cooling,
                rooms: rooms,
                totalNote: totalNote,
                materials: materials.map(real).filter { !$0.isEmpty }.joined(separator: "\n"),
                conditionFound: joined(condition),
                nextSteps: joined(next)
            ),
            customer: real(customer)
        )
    }

    /// Puts what was scanned into the form without wiping what is there. A box that already has
    /// text keeps it. A scanned room is added unless a room with that name is already listed.
    /// Returns the new form and how many boxes and rooms were filled.
    public static func merge(_ current: ServiceSummary, scanned: ServiceSummary, newID: () -> String) -> (summary: ServiceSummary, boxes: Int, rooms: Int) {
        var boxes = 0
        func pick(_ mine: String, _ theirs: String) -> String {
            let blank: (String) -> Bool = { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            if !blank(mine) || blank(theirs) { return mine }
            boxes += 1
            return theirs
        }
        func key(_ room: SummaryRoom) -> String { room.room.trimmingCharacters(in: .whitespaces).lowercased() }
        let known = Set(current.rooms.map(key).filter { !$0.isEmpty })
        let added = scanned.rooms.filter { $0.hasText && !known.contains(key($0)) }.map { room -> SummaryRoom in
            var copy = room
            copy.id = newID()
            return copy
        }
        var merged = current
        merged.propertyModel = pick(current.propertyModel, scanned.propertyModel)
        merged.dateTime = pick(current.dateTime, scanned.dateTime)
        merged.issue = pick(current.issue, scanned.issue)
        merged.workPerformed = pick(current.workPerformed, scanned.workPerformed)
        merged.designTotal = pick(current.designTotal, scanned.designTotal)
        merged.coolingTarget = pick(current.coolingTarget, scanned.coolingTarget)
        if !added.isEmpty { merged.rooms = current.rooms.filter { $0.hasText } + added }
        merged.totalNote = pick(current.totalNote, scanned.totalNote)
        merged.materials = pick(current.materials, scanned.materials)
        merged.conditionFound = pick(current.conditionFound, scanned.conditionFound)
        merged.nextSteps = pick(current.nextSteps, scanned.nextSteps)
        return (merged, boxes, added.count)
    }

    public static func filledMessage(boxes: Int, rooms: Int) -> String {
        var parts: [String] = []
        if boxes > 0 { parts.append(boxes == 1 ? "1 box" : "\(boxes) boxes") }
        if rooms > 0 { parts.append(rooms == 1 ? "1 room" : "\(rooms) rooms") }
        if parts.isEmpty { return "Nothing new was found to fill in." }
        return "Filled in \(parts.joined(separator: " and ")). Check them over before saving."
    }
}
