import Foundation

/// A job finished (status set to Completed) or put on the week's report, on a given day.
public struct TruckDone: Codable, Equatable, Sendable {
    public var workOrder: String
    public var date: String
    public init(workOrder: String = "", date: String = "") {
        self.workOrder = workOrder
        self.date = date
    }
}

/// The truck's small diary in the app's private files. Same shape as Android's truck-log.json.
public struct TruckLogFile: Codable, Equatable, Sendable {
    public var version: Int
    public var done: [TruckDone]
    public var triggerSent: Bool
    public var triggerWindow: String

    public init(version: Int = 1, done: [TruckDone] = [], triggerSent: Bool = false, triggerWindow: String = "") {
        self.version = version
        self.done = done
        self.triggerSent = triggerSent
        self.triggerWindow = triggerWindow
    }

    enum CodingKeys: String, CodingKey { case version, done, triggerSent, triggerWindow }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = (try? c.decode(Int.self, forKey: .version)) ?? 1
        done = (try? c.decode([TruckDone].self, forKey: .done)) ?? []
        triggerSent = (try? c.decode(Bool.self, forKey: .triggerSent)) ?? false
        triggerWindow = (try? c.decode(String.self, forKey: .triggerWindow)) ?? ""
    }

    /// Adds today's entry once per job per day and keeps the last 60 days.
    public func marking(_ workOrder: String, today: Date) -> TruckLogFile {
        let day = isoDay(today)
        let cutoff = Calendar.current.date(byAdding: .day, value: -60, to: Calendar.current.startOfDay(for: today)) ?? today
        var next = self
        next.done = done.filter { entry in
            guard let date = parseISODay(entry.date) else { return false }
            return date >= cutoff
        }
        if next.done.contains(where: { $0.date == day && sameWorkOrder($0.workOrder, workOrder) }) { return next }
        next.done.append(TruckDone(workOrder: workOrder.trimmingCharacters(in: .whitespacesAndNewlines), date: day))
        return next
    }

    public func finishedOn(_ today: Date) -> [String] {
        let day = isoDay(today)
        return done.filter { $0.date == day }.map(\.workOrder)
    }

    /// Clears the sent mark once the truck has more than two stops again (a new load).
    public func afterCount(_ left: Int) -> TruckLogFile {
        guard triggerSent && left > triggerStops else { return self }
        var next = self
        next.triggerSent = false
        next.triggerWindow = ""
        return next
    }
}

public let triggerStops = 2

/// A job counts as still on the truck until it is Completed or added to this week's report.
public func stillOnTruck(status: String?, onWeekReport: Bool) -> Bool {
    JobStatuses.parse(status) != JobStatuses.completed && !onWeekReport
}

/// "Truck 2" for a bare number, otherwise the name as typed.
public func truckLabel(_ raw: String) -> String {
    let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if name.isEmpty { return "" }
    return name.allSatisfy(\.isNumber) ? "Truck \(name)" : name
}

private func stopsText(_ count: Int) -> String { count == 1 ? "1 stop left" : "\(count) stops left" }

public func checkInText(truck: String, finishedToday: Int, left: Int) -> String {
    let label = truckLabel(truck)
    if label.isEmpty { return "Dispatch: Finished \(finishedToday) today, \(stopsText(left))." }
    return "Dispatch: \(label) finished \(finishedToday) today, \(stopsText(left))."
}

public func triggerText(truck: String, window: String) -> String {
    let label = truckLabel(truck)
    let start = label.isEmpty ? "Dispatch: 2-STOP TRIGGER" : "Dispatch: \(label) \u{2014} 2-STOP TRIGGER"
    let trimmed = window.trimmingCharacters(in: .whitespaces)
    return "\(start) \u{2014} READY TO PRE-STAGE.\(trimmed.isEmpty ? "" : " Return \(trimmed).")"
}

public let heavyReasons = [
    "Subfloor / decking",
    "Active leak",
    "HVAC / duct balancing",
    "Blower door",
    "Mold",
    "Missing parts",
    "Needs extra days",
]

public func heavySummary(_ reasons: Set<String>, note: String) -> String {
    let picked = heavyReasons.filter { reasons.contains($0) }.map { $0.lowercased() }
    let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
    return (picked + (trimmed.isEmpty ? [] : [trimmed])).joined(separator: ", ")
}

public func heavyText(truck: String, workOrder: String, summary: String) -> String {
    let label = truckLabel(truck)
    let who = label.isEmpty ? "" : " \(label)"
    let why = summary.trimmingCharacters(in: .whitespaces).isEmpty ? "" : " \u{2014} \(summary)"
    return "Dispatch:\(who) HEAVY STOP on \(workOrder.trimmingCharacters(in: .whitespaces))\(why)."
}

public let returnWindows: [String] = ["Mon", "Tue", "Wed", "Thu", "Fri"].flatMap { ["\($0) AM", "\($0) PM"] }

private func returnParts(_ workOrder: String) -> (Int, String)? {
    let text = workOrder.trimmingCharacters(in: .whitespaces)
    guard text.lowercased().hasPrefix("return"), let dash = text.firstIndex(of: "-") else { return nil }
    let digits = text[text.index(text.startIndex, offsetBy: 6)..<dash]
    guard let n = Int(digits), dash < text.index(before: text.endIndex) else { return nil }
    return (n, String(text[text.index(after: dash)...]))
}

public func returnBase(_ workOrder: String) -> String {
    returnParts(workOrder)?.1 ?? workOrder.trimmingCharacters(in: .whitespaces)
}

/// "Return1-72394", or the next free number when that folder already exists.
public func nextReturnName(_ workOrder: String, taken: (String) -> Bool) -> String {
    let base = returnBase(workOrder)
    var n = (returnParts(workOrder)?.0 ?? 0) + 1
    while taken("Return\(n)-\(base)") { n += 1 }
    return "Return\(n)-\(base)"
}

/// The new job: same customer and technicians, only the work not checked done, a fresh status.
public func returnDraft(_ source: JobDraft, name: String, today: Date = Date()) -> JobDraft {
    var next = source
    next.workOrder = name
    next.folderName = name
    next.reportDate = todayLabel(today)
    next.problems = source.problems.filter { $0.hasText && !$0.done }
    next.reportPhotos = []
    next.status = JobStatuses.inProgress
    next.summary = ServiceSummary()
    next.heavyStop = ""
    next.returnOf = source.workOrder.trimmingCharacters(in: .whitespaces)
    return next
}

public func allWorkDone(_ draft: JobDraft) -> Bool {
    let written = draft.problems.filter(\.hasText)
    return !written.isEmpty && written.allSatisfy(\.done)
}

public func hasOpenWork(_ draft: JobDraft) -> Bool {
    draft.problems.contains { $0.hasText && !$0.done }
}
