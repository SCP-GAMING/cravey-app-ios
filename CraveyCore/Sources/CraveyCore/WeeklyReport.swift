import Foundation

/// One job on a weekly report. `days` holds PlanDay raw values (MON...FRI).
public struct WeeklyReportJob: Codable, Equatable, Sendable, Identifiable {
    public var workOrder: String
    public var days: [String]
    public var lat: Double?
    public var lng: Double?
    /// Keys of the work items finished this week. Empty means every item is listed.
    public var done: [String]
    public var id: String { workOrder }

    public init(workOrder: String = "", days: [String] = [], lat: Double? = nil, lng: Double? = nil, done: [String] = []) {
        self.workOrder = workOrder
        self.days = days
        self.lat = lat
        self.lng = lng
        self.done = done
    }

    enum CodingKeys: String, CodingKey { case workOrder, days, lat, lng, done }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        workOrder = (try? c.decode(String.self, forKey: .workOrder)) ?? ""
        days = (try? c.decode([String].self, forKey: .days)) ?? []
        lat = try? c.decodeIfPresent(Double.self, forKey: .lat)
        lng = try? c.decodeIfPresent(Double.self, forKey: .lng)
        done = (try? c.decode([String].self, forKey: .done)) ?? []
    }
}

/// One week's report. `weekStart` is the Sunday that opens the week, as yyyy-MM-dd.
/// Same file shape as the Android app.
public struct WeeklyReportFile: Codable, Equatable, Sendable {
    public var version: Int
    public var weekStart: String
    public var jobs: [WeeklyReportJob]
    public var notes: String

    public init(version: Int = 1, weekStart: String = "", jobs: [WeeklyReportJob] = [], notes: String = "") {
        self.version = version
        self.weekStart = weekStart
        self.jobs = jobs
        self.notes = notes
    }

    enum CodingKeys: String, CodingKey { case version, weekStart, jobs, notes }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = (try? c.decode(Int.self, forKey: .version)) ?? 1
        weekStart = (try? c.decode(String.self, forKey: .weekStart)) ?? ""
        jobs = (try? c.decode([WeeklyReportJob].self, forKey: .jobs)) ?? []
        notes = (try? c.decode(String.self, forKey: .notes)) ?? ""
    }

    public func has(_ workOrder: String) -> Bool {
        jobs.contains { sameWorkOrder($0.workOrder, workOrder) }
    }

    /// Adds a job, with today as its day when today is Monday-Friday of this week.
    public func adding(_ workOrder: String, today: Date, lat: Double?, lng: Double?, calendar: Calendar = sundayCalendar()) -> WeeklyReportFile {
        if has(workOrder) { return self }
        var day: String?
        if weekStart == isoDay(currentWeekStart(today, calendar: calendar)) {
            let weekday = calendar.component(.weekday, from: today) // 1 = Sunday
            if (2...6).contains(weekday) { day = PlanDay.allCases[weekday - 2].rawValue }
        }
        var next = self
        next.jobs.append(WeeklyReportJob(
            workOrder: workOrder.trimmingCharacters(in: .whitespacesAndNewlines),
            days: day.map { [$0] } ?? [],
            lat: lat,
            lng: lng
        ))
        return next
    }

    public func removing(_ workOrder: String) -> WeeklyReportFile {
        var next = self
        next.jobs.removeAll { sameWorkOrder($0.workOrder, workOrder) }
        return next
    }

    public func withDays(_ workOrder: String, _ days: [String]) -> WeeklyReportFile {
        var next = self
        for index in next.jobs.indices where sameWorkOrder(next.jobs[index].workOrder, workOrder) {
            next.jobs[index].days = cleanReportDays(days)
        }
        return next
    }

    public func withDone(_ workOrder: String, _ done: [String]) -> WeeklyReportFile {
        var next = self
        var seen = Set<String>()
        let clean = done.filter { seen.insert($0).inserted }
        for index in next.jobs.indices where sameWorkOrder(next.jobs[index].workOrder, workOrder) {
            next.jobs[index].done = clean
        }
        return next
    }

    public func withPlace(_ workOrder: String, lat: Double, lng: Double) -> WeeklyReportFile {
        var next = self
        for index in next.jobs.indices where sameWorkOrder(next.jobs[index].workOrder, workOrder) {
            next.jobs[index].lat = lat
            next.jobs[index].lng = lng
        }
        return next
    }

    /// Printed order: by first day worked, jobs with no day last, then by when added.
    public func ordered() -> [WeeklyReportJob] {
        jobs.enumerated().sorted { a, b in
            let da = firstDayIndex(a.element.days)
            let db = firstDayIndex(b.element.days)
            return da == db ? a.offset < b.offset : da < db
        }.map(\.element)
    }

    private func firstDayIndex(_ days: [String]) -> Int {
        guard let first = cleanReportDays(days).first, let day = PlanDay.fromStored(first) else { return 99 }
        return PlanDay.allCases.firstIndex(of: day) ?? 99
    }
}

public let weeklyNotesLimit = 4_000

/// One work item on a job, keyed so a check survives edits to its wording.
public struct ReportWorkItem: Equatable, Sendable, Identifiable {
    public var key: String
    public var text: String
    /// The Done check on the job's Work order page.
    public var done: Bool
    public var id: String { key }
    public init(key: String, text: String, done: Bool = false) {
        self.key = key
        self.text = text
        self.done = done
    }
}

/// The item's id, or its place in the list for items saved before ids existed.
public func reportWorkKey(_ id: String, _ index: Int) -> String {
    let trimmed = id.trimmingCharacters(in: .whitespaces)
    return trimmed.isEmpty ? "#\(index)" : trimmed
}

/// Items checked done; with nothing checked every item counts, so a new user loses nothing.
public func chosenWork(_ items: [ReportWorkItem]) -> [ReportWorkItem] {
    let picked = items.filter(\.done)
    return picked.isEmpty ? items : picked
}

/// Days in Monday-to-Friday order, no repeats, unknown values dropped.
public func cleanReportDays(_ days: [String]) -> [String] {
    PlanDay.allCases.filter { day in days.contains { PlanDay.fromStored($0) == day } }.map(\.rawValue)
}

/// "Mon", "Mon, Wed", "Mon – Wed" for a run of three or more, or "Day not set".
public func reportDaysLabel(_ days: [String], long: Bool = false) -> String {
    let all = PlanDay.allCases
    let picked = all.filter { day in days.contains { PlanDay.fromStored($0) == day } }
    if picked.isEmpty { return "Day not set" }
    func name(_ day: PlanDay) -> String { long ? day.label : String(day.label.prefix(3)) }
    func index(_ day: PlanDay) -> Int { all.firstIndex(of: day) ?? 0 }
    var parts: [String] = []
    var i = 0
    while i < picked.count {
        var j = i
        while j + 1 < picked.count && index(picked[j + 1]) == index(picked[j]) + 1 { j += 1 }
        if j - i >= 2 {
            parts.append("\(name(picked[i])) \u{2013} \(name(picked[j]))")
        } else {
            for k in i...j { parts.append(name(picked[k])) }
        }
        i = j + 1
    }
    return parts.joined(separator: ", ")
}

private func reportFormatter(_ pattern: String) -> DateFormatter {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = .current
    formatter.dateFormat = pattern
    return formatter
}

private func reportDay(_ weekStart: Date, plus days: Int) -> Date {
    Calendar.current.date(byAdding: .day, value: days, to: weekStart) ?? weekStart
}

/// "Dec 14 – Dec 18, 2026", with both years when the week crosses New Year.
public func reportRangeLabel(_ weekStart: Date) -> String {
    let monday = reportDay(weekStart, plus: 1)
    let friday = reportDay(weekStart, plus: 5)
    let year = reportFormatter("yyyy")
    let short = reportFormatter("MMM d")
    let full = reportFormatter("MMM d, yyyy")
    if year.string(from: monday) == year.string(from: friday) {
        return "\(short.string(from: monday)) \u{2013} \(full.string(from: friday))"
    }
    return "\(full.string(from: monday)) \u{2013} \(full.string(from: friday))"
}

/// "Weekly Report Dec 14 - Dec 18 2026.pdf". Letters, digits, spaces and dashes only.
public func reportFileName(_ weekStart: Date) -> String {
    let monday = reportDay(weekStart, plus: 1)
    let friday = reportDay(weekStart, plus: 5)
    let year = reportFormatter("yyyy")
    let short = reportFormatter("MMM d")
    if year.string(from: monday) == year.string(from: friday) {
        return "Weekly Report \(short.string(from: monday)) - \(short.string(from: friday)) \(year.string(from: friday)).pdf"
    }
    return "Weekly Report \(short.string(from: monday)) \(year.string(from: monday)) - \(short.string(from: friday)) \(year.string(from: friday)).pdf"
}

/// The dates the picked days fall on: "Dec 14, Dec 16".
public func reportDayDates(_ weekStart: Date, _ days: [String]) -> String {
    let short = reportFormatter("MMM d")
    return PlanDay.allCases.enumerated()
        .filter { _, day in days.contains { PlanDay.fromStored($0) == day } }
        .map { index, _ in short.string(from: reportDay(weekStart, plus: index + 1)) }
        .joined(separator: ", ")
}

/// A receipt belongs to the week by its typed date, or else the day the photo was saved.
public func receiptInWeek(date: String, saved: Date, weekStart: Date) -> Bool {
    let day = parseISODay(date.trimmingCharacters(in: .whitespaces)) ?? saved
    let start = Calendar.current.startOfDay(for: weekStart)
    guard let end = Calendar.current.date(byAdding: .day, value: 7, to: start) else { return false }
    return day >= start && day < end
}

public func reportTechnicians(_ names: [String]) -> String? {
    var seen = Set<String>()
    let clean = names
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    if clean.isEmpty { return nil }
    return "Techs: " + clean.joined(separator: ", ")
}
