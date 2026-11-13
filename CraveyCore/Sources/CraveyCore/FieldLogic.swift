import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

// MARK: - Home search

public enum HomeStatusFilter: String, CaseIterable, Sendable {
    case all
    case inProgress
    case completed
    case needsReturn
    case imported
}

public func passesStatus(_ status: String?, filter: HomeStatusFilter, imported: Bool = false) -> Bool {
    switch filter {
    case .all: return true
    case .inProgress: return status == JobStatuses.inProgress
    case .completed: return status == JobStatuses.completed
    case .needsReturn: return status == JobStatuses.needsReturn
    case .imported: return imported
    }
}

public struct StatusCounts: Equatable, Sendable {
    public var all: Int
    public var inProgress: Int
    public var completed: Int
    public var needsReturn: Int
    public var imported: Int
}

public func statusCounts(statuses: [String?], importedFlags: [Bool]) -> StatusCounts {
    StatusCounts(
        all: statuses.count,
        inProgress: statuses.filter { $0 == JobStatuses.inProgress }.count,
        completed: statuses.filter { $0 == JobStatuses.completed }.count,
        needsReturn: statuses.filter { $0 == JobStatuses.needsReturn }.count,
        imported: importedFlags.filter { $0 }.count
    )
}

public struct IndexedField: Equatable, Sendable {
    public var label: String
    public var onCard: Bool
    public var allowSnippet: Bool
    public var normalized: String
    public var raw: String
}

public struct JobSearchRecord: Equatable, Sendable {
    public var contentsLoaded: Bool
    public var fields: [IndexedField]
    public var phoneDigits: String
    public var address: String
}

public struct SearchSnippet: Equatable, Sendable {
    public var lead: String
    public var bold: String
    public var tail: String
}

public struct SearchMatch: Equatable, Sendable {
    public var matched: Bool
    public var caption: String?
    public var snippet: SearchSnippet?
}

public enum JobSearch {
    public static let snippetBudget = 40

    public static func cardOnly(workOrder: String, folderName: String, customer: String, city: String) -> JobSearchRecord {
        JobSearchRecord(
            contentsLoaded: false,
            fields: cardFields(workOrder: workOrder, folderName: folderName, customer: customer, city: city),
            phoneDigits: "",
            address: ""
        )
    }

    public static func fromParts(
        draft: JobDraft,
        checklist: [ChecklistItem],
        materials: MaterialsFile,
        receipts: [ReceiptEntry] = []
    ) -> JobSearchRecord {
        let phoneDigits = draft.customerPhone.filter(\.isNumber)
        let notes = join(draft.problems.map(\.notes).joined(separator: "\n"), draft.rewrites.map(\.details).joined(separator: "\n"), materials.notes)
        let fields = cardFields(
            workOrder: draft.workOrder,
            folderName: draft.folderName,
            customer: draft.customerName,
            city: draft.cityState
        ) + [
            hidden("address", draft.customerAddress, allowSnippet: false),
            hidden("phone", phoneDigits, allowSnippet: false),
            hidden("technicians", join(draft.technician1, draft.technician2), allowSnippet: true),
            hidden("date", draft.reportDate, allowSnippet: true),
            hidden("work description", draft.problems.map(\.complaint).joined(separator: "\n"), allowSnippet: true),
            hidden("notes", notes, allowSnippet: true),
            hidden("solution", draft.problems.map(\.solution).joined(separator: "\n"), allowSnippet: true),
            hidden("materials", materials.items.map(\.text).joined(separator: "\n"), allowSnippet: true),
            hidden("checklist", checklist.map(\.text).joined(separator: "\n"), allowSnippet: true),
            hidden("rewrite", draft.rewrites.map { join($0.part, $0.reason) }.joined(separator: "\n"), allowSnippet: true),
            hidden("photo caption", draft.reportPhotos.map { join($0.tag ?? "", $0.caption) }.joined(separator: "\n"), allowSnippet: true),
            hidden("receipts", receipts.map { join($0.vendor, $0.category, $0.note) }.joined(separator: "\n"), allowSnippet: true),
        ].filter { !$0.normalized.isEmpty }
        return JobSearchRecord(contentsLoaded: true, fields: fields, phoneDigits: phoneDigits, address: draft.customerAddress.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    public static func forDestination(workOrder: String, folderName: String, customer: String, city: String, address: String) -> JobSearchRecord {
        let addressField = IndexedField(
            label: "address",
            onCard: true,
            allowSnippet: false,
            normalized: normalizeSearchText(address),
            raw: ""
        )
        let fields = cardFields(workOrder: workOrder, folderName: folderName, customer: customer, city: city)
            + [addressField].filter { !$0.normalized.isEmpty }
        return JobSearchRecord(contentsLoaded: true, fields: fields, phoneDigits: "", address: address.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    public static func searchTokens(_ query: String) -> [String] {
        normalizeSearchText(query).split(separator: " ").map(String.init).filter { !$0.isEmpty }
    }

    public static func normalizeSearchText(_ raw: String) -> String {
        var out = ""
        var pendingSpace = false
        for ch in raw.lowercased() {
            if ch.isLetter || ch.isNumber {
                if pendingSpace && !out.isEmpty { out.append(" ") }
                pendingSpace = false
                out.append(ch)
            } else if !out.isEmpty {
                pendingSpace = true
            }
        }
        return out
    }

    public static func match(_ record: JobSearchRecord, query: String) -> SearchMatch {
        let tokens = searchTokens(query)
        if tokens.isEmpty { return SearchMatch(matched: true, caption: nil, snippet: nil) }
        let hits = tokens.map { token in record.fields.filter { fieldHit($0, token: token, phoneDigits: record.phoneDigits) } }
        if hits.contains(where: \.isEmpty) { return SearchMatch(matched: false, caption: nil, snippet: nil) }
        guard let hiddenAt = tokens.indices.first(where: { index in hits[index].allSatisfy { !$0.onCard } }) else {
            return SearchMatch(matched: true, caption: nil, snippet: nil)
        }
        let field = hits[hiddenAt][0]
        let snippet = field.allowSnippet ? snippetAround(field.raw, token: tokens[hiddenAt], address: record.address, phoneDigits: record.phoneDigits) : nil
        return SearchMatch(matched: true, caption: "Matched in \(field.label)", snippet: snippet)
    }

    private static func cardFields(workOrder: String, folderName: String, customer: String, city: String) -> [IndexedField] {
        [
            IndexedField(label: "work order", onCard: true, allowSnippet: false, normalized: normalizeSearchText(join(workOrder, folderName)), raw: ""),
            IndexedField(label: "customer", onCard: true, allowSnippet: false, normalized: normalizeSearchText(customer), raw: ""),
            IndexedField(label: "city", onCard: true, allowSnippet: false, normalized: normalizeSearchText(city), raw: ""),
        ].filter { !$0.normalized.isEmpty }
    }

    private static func hidden(_ label: String, _ raw: String, allowSnippet: Bool) -> IndexedField {
        IndexedField(label: label, onCard: false, allowSnippet: allowSnippet, normalized: normalizeSearchText(raw), raw: allowSnippet ? raw : "")
    }

    private static func fieldHit(_ field: IndexedField, token: String, phoneDigits: String) -> Bool {
        if field.normalized.split(separator: " ").contains(where: { $0.contains(token) }) { return true }
        return field.label == "phone" && !token.isEmpty && token.allSatisfy(\.isNumber) && phoneDigits.contains(token)
    }

    private static func join(_ parts: String...) -> String {
        parts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    private static func snippetAround(_ raw: String, token: String, address: String, phoneDigits: String) -> SearchSnippet? {
        let flat = raw.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
        if flat.isEmpty { return nil }
        let lower = flat.lowercased()
        let needle = token.lowercased()
        guard let range = lower.range(of: needle) else { return nil }
        var start = lower.distance(from: lower.startIndex, to: range.lowerBound)
        var end = lower.distance(from: lower.startIndex, to: range.upperBound)
        let chars = Array(lower)
        while start > 0 && (chars[start - 1].isLetter || chars[start - 1].isNumber) { start -= 1 }
        while end < chars.count && (chars[end].isLetter || chars[end].isNumber) { end += 1 }
        let wordLength = end - start
        let shownStart: Int
        let shownEnd: Int
        if wordLength >= snippetBudget {
            shownStart = start
            shownEnd = start + snippetBudget
        } else {
            let extra = snippetBudget - wordLength
            var from = max(0, start - extra / 2)
            var to = min(flat.count, end + (extra - (start - from)))
            if to - from < snippetBudget { from = max(0, to - snippetBudget) }
            shownStart = from
            shownEnd = min(flat.count, to)
        }
        let shown = String(flat[flat.index(flat.startIndex, offsetBy: shownStart)..<flat.index(flat.startIndex, offsetBy: shownEnd)])
        if snippetLeaks(shown, address: address, phoneDigits: phoneDigits) { return nil }
        let boldStart = min(max(0, start - shownStart), shown.count)
        let boldEnd = min(max(boldStart, end - shownStart), shown.count)
        let lead = (shownStart > 0 ? "..." : "") + String(shown.prefix(boldStart))
        let bold = String(shown[shown.index(shown.startIndex, offsetBy: boldStart)..<shown.index(shown.startIndex, offsetBy: boldEnd)])
        let tail = String(shown.suffix(shown.count - boldEnd)) + (shownEnd < flat.count ? "..." : "")
        if bold.isEmpty { return nil }
        return SearchSnippet(lead: lead, bold: bold, tail: tail)
    }

    private static func snippetLeaks(_ shown: String, address: String, phoneDigits: String) -> Bool {
        let addr = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if addr.count >= 4 && shown.range(of: addr, options: .caseInsensitive) != nil { return true }
        let addrNorm = normalizeSearchText(addr)
        let shownNorm = normalizeSearchText(shown)
        if addrNorm.count >= 8 && shownNorm.contains(String(addrNorm.prefix(min(12, addrNorm.count)))) { return true }
        if phoneDigits.count >= 4 && shown.filter(\.isNumber).contains(phoneDigits) { return true }
        return false
    }
}

// MARK: - Map box

public enum ContinentalUs {
    public static let south = 24.3
    public static let north = 49.6
    public static let west = -125.5
    public static let east = -66.5
}

public enum GeorgiaBounds {
    public static let north = 35.0
    public static let south = 30.3
    public static let east = -80.8
    public static let west = -85.7
}

public enum MapTiles {
    public static let host = "https://tile.openstreetmap.org/{z}/{x}/{y}.png"
}

public let osrmBaseURL = "https://router.project-osrm.org"

public func pinScale(zoom: Double, minZoom: Double) -> Double {
    let span = (17.0 - minZoom) > 0.01 ? (17.0 - minZoom) : 1
    return min(1, max(0, (zoom - minZoom) / span))
}

public func pinRadius(zoom: Double, minZoom: Double) -> Double { 3 + 9 * pinScale(zoom: zoom, minZoom: minZoom) }
public func pinLabelSize(zoom: Double, minZoom: Double) -> Double { 8 + 6 * pinScale(zoom: zoom, minZoom: minZoom) }
public func homeStarSize(zoom: Double, minZoom: Double) -> Double { 6 + 14 * pinScale(zoom: zoom, minZoom: minZoom) }

private let excludedAdmins: Set<String> = [
    "ak", "alaska", "hi", "hawaii", "pr", "puerto rico", "gu", "guam",
    "vi", "virgin islands", "u.s. virgin islands", "us virgin islands",
    "as", "american samoa", "mp", "northern mariana islands", "um", "u.s. minor outlying islands",
]

public func isContinentalUS(countryCode: String?, admin: String?, latitude: Double, longitude: Double) -> Bool {
    guard (ContinentalUs.south...ContinentalUs.north).contains(latitude) else { return false }
    guard (ContinentalUs.west...ContinentalUs.east).contains(longitude) else { return false }
    let adminKey = admin?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
    if excludedAdmins.contains(adminKey) { return false }
    let code = countryCode?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() ?? ""
    if code.isEmpty || code == "US" { return true }
    return false
}

// MARK: - Planner

public enum PlanDay: String, CaseIterable, Codable, Sendable {
    case monday = "MON"
    case tuesday = "TUE"
    case wednesday = "WED"
    case thursday = "THU"
    case friday = "FRI"

    public var label: String {
        switch self {
        case .monday: return "Monday"
        case .tuesday: return "Tuesday"
        case .wednesday: return "Wednesday"
        case .thursday: return "Thursday"
        case .friday: return "Friday"
        }
    }

    public static func fromStored(_ value: String?) -> PlanDay? {
        switch value?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "mon", "monday": return .monday
        case "tue", "tuesday": return .tuesday
        case "wed", "wednesday": return .wednesday
        case "thu", "thursday": return .thursday
        case "fri", "friday": return .friday
        default: return nil
        }
    }
}

public struct PlannerEntry: Codable, Equatable, Sendable, Identifiable {
    public var workOrder: String
    public var address: String
    public var lat: Double
    public var lng: Double
    public var day: String?
    public var homeMiles: Double?
    public var homeMinutes: Int?
    public var homeSource: String?
    public var homeKey: String?
    public var id: String { workOrder }

    public init(
        workOrder: String,
        address: String,
        lat: Double,
        lng: Double,
        day: String? = nil,
        homeMiles: Double? = nil,
        homeMinutes: Int? = nil,
        homeSource: String? = nil,
        homeKey: String? = nil
    ) {
        self.workOrder = workOrder
        self.address = address
        self.lat = lat
        self.lng = lng
        self.day = day
        self.homeMiles = homeMiles
        self.homeMinutes = homeMinutes
        self.homeSource = homeSource
        self.homeKey = homeKey
    }
}

public struct DayRoutePlan: Codable, Equatable, Sendable {
    public var day: String
    public var order: [String]
    public var returnHome: Bool
    public var skipped: [String]

    public init(day: String, order: [String] = [], returnHome: Bool = true, skipped: [String] = []) {
        self.day = day
        self.order = order
        self.returnHome = returnHome
        self.skipped = skipped
    }
}

public struct PlannerFile: Codable, Equatable, Sendable {
    public var weekStart: String
    public var entries: [PlannerEntry]
    public var dayPlans: [DayRoutePlan]

    public init(weekStart: String = "", entries: [PlannerEntry] = [], dayPlans: [DayRoutePlan] = []) {
        self.weekStart = weekStart
        self.entries = entries
        self.dayPlans = dayPlans
    }
}

public func sameWorkOrder(_ raw: String, _ other: String) -> Bool {
    (WorkOrderNames.key(raw) ?? raw) == (WorkOrderNames.key(other) ?? other)
}

public func duplicatePlannerPinMessage(_ number: String) -> String {
    "A planner pin for \(number) already exists."
}

public func weekStartISO(_ date: Date = Date(), calendar: Calendar = sundayCalendar()) -> String {
    isoDay(currentWeekStart(date, calendar: calendar))
}

public func currentWeekStart(_ date: Date = Date(), calendar: Calendar = sundayCalendar()) -> Date {
    let comps = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
    return calendar.date(from: comps) ?? calendar.startOfDay(for: date)
}

public func plannerWeekDays(weekStart: String, now: Date = Date()) -> [(PlanDay, Date)] {
    let sunday = parseISODay(weekStart) ?? currentWeekStart(now)
    return PlanDay.allCases.enumerated().map { index, day in
        (day, Calendar.current.date(byAdding: .day, value: index + 1, to: sunday) ?? sunday)
    }
}

public func formatPlannerDate(_ date: Date) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "MMM d"
    return formatter.string(from: date)
}

public func resetPlannerWeek(_ file: PlannerFile, now: Date = Date()) -> PlannerFile {
    let current = isoDay(currentWeekStart(now))
    let entries = file.entries.map { entry -> PlannerEntry in
        var copy = entry
        copy.day = PlanDay.fromStored(entry.day)?.rawValue
        return copy
    }
    let plans = file.dayPlans.compactMap { plan -> DayRoutePlan? in
        guard let day = PlanDay.fromStored(plan.day) else { return nil }
        var copy = plan
        copy.day = day.rawValue
        return copy
    }
    if file.weekStart.isEmpty || parseISODay(file.weekStart) == nil {
        return PlannerFile(weekStart: current, entries: entries, dayPlans: plans)
    }
    if file.weekStart < current {
        return PlannerFile(weekStart: current)
    }
    return PlannerFile(weekStart: file.weekStart, entries: entries, dayPlans: plans)
}

public func decodePlanner(_ data: Data) -> PlannerFile {
    let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    if object?["entries"] != nil || object?["weekStart"] != nil, let modern = try? JSONDecoder().decode(PlannerFile.self, from: data) {
        return modern
    }
    struct Legacy: Decodable { var pins: [LegacyPin] }
    struct LegacyPin: Decodable {
        var workOrder: String
        var address: String
        var latitude: Double
        var longitude: Double
        var day: String?
    }
    if object?["pins"] != nil, let legacy = try? JSONDecoder().decode(Legacy.self, from: data) {
        let entries = legacy.pins.map {
            PlannerEntry(
                workOrder: $0.workOrder,
                address: $0.address,
                lat: $0.latitude,
                lng: $0.longitude,
                day: PlanDay.fromStored($0.day)?.rawValue
            )
        }
        return PlannerFile(weekStart: weekStartISO(), entries: entries)
    }
    return (try? JSONDecoder().decode(PlannerFile.self, from: data)) ?? PlannerFile(weekStart: weekStartISO())
}

public func orderedDayStops(_ entries: [PlannerEntry], plan: DayRoutePlan) -> [PlannerEntry] {
    guard let day = PlanDay.fromStored(plan.day) else { return [] }
    let todays = entries.filter { PlanDay.fromStored($0.day) == day }
    var byKey: [String: PlannerEntry] = [:]
    var keyOrder: [String] = []
    for entry in todays {
        let key = WorkOrderNames.key(entry.workOrder) ?? entry.workOrder
        if byKey[key] == nil {
            byKey[key] = entry
            keyOrder.append(key)
        }
    }
    var ordered: [PlannerEntry] = []
    var seen = Set<String>()
    for raw in plan.order {
        let key = WorkOrderNames.key(raw) ?? raw
        if let entry = byKey[key], seen.insert(key).inserted { ordered.append(entry) }
    }
    for key in keyOrder where seen.insert(key).inserted {
        if let entry = byKey[key] { ordered.append(entry) }
    }
    return ordered
}

public func sundayCalendar() -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.locale = Locale(identifier: "en_US_POSIX")
    calendar.firstWeekday = 1
    calendar.timeZone = .current
    return calendar
}

public func isoDay(_ date: Date) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = .current
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter.string(from: date)
}

public func parseISODay(_ text: String) -> Date? {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = .current
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter.date(from: text)
}

// MARK: - Road miles (driving only for the log; labeled fallback only for pins and the checker)

public let routeDriving = "driving"
public let routeStraight = "straight"
public let routeFailed = "failed"
private let metersPerMile = 1609.344

public func roundMiles(_ miles: Double) -> Double {
    (miles * 10).rounded() / 10
}

public func milesFromMeters(_ meters: Double) -> Double {
    roundMiles(meters / metersPerMile)
}

public func minutesFromSeconds(_ seconds: Double) -> Int {
    if !seconds.isFinite || seconds <= 0 { return 0 }
    return max(1, Int((seconds / 60).rounded()))
}

public func greatCircleMiles(fromLat: Double, fromLng: Double, toLat: Double, toLng: Double) -> Double {
    let earth = 3958.7613
    let dLat = (toLat - fromLat) * .pi / 180
    let dLng = (toLng - fromLng) * .pi / 180
    let lat1 = fromLat * .pi / 180
    let lat2 = toLat * .pi / 180
    let a = sin(dLat / 2) * sin(dLat / 2) + cos(lat1) * cos(lat2) * sin(dLng / 2) * sin(dLng / 2)
    let c = 2 * atan2(sqrt(a), sqrt(1 - a))
    return roundMiles(earth * c)
}

public func homeCacheKey(lat: Double, lng: Double) -> String {
    String(format: "%.5f,%.5f", locale: Locale(identifier: "en_US_POSIX"), lat, lng)
}

public func formatMiles(_ miles: Double) -> String {
    String(format: "%.1f mi", locale: Locale(identifier: "en_US_POSIX"), miles)
}

public func homeChipCaption(_ entry: PlannerEntry, homeKey: String?) -> String? {
    guard let homeKey else { return nil }
    if entry.homeSource == routeFailed && entry.homeKey == homeKey { return "Tap to retry" }
    if entry.homeKey != homeKey || entry.homeMiles == nil || entry.homeSource == nil { return "..." }
    let miles = formatMiles(entry.homeMiles ?? 0)
    return entry.homeSource == routeStraight ? "\(miles) (straight-line)" : miles
}

public func pinMenuHeader(_ entry: PlannerEntry, homeKey: String?) -> String {
    switch homeChipCaption(entry, homeKey: homeKey) {
    case nil: return "\(entry.workOrder) · \(entry.address)"
    case "...", "Tap to retry": return "\(entry.workOrder) · \(homeChipCaption(entry, homeKey: homeKey) ?? "")"
    default: return "\(entry.workOrder) · \(homeChipCaption(entry, homeKey: homeKey) ?? "") from home"
    }
}

public func osrmCoordinate(lat: Double, lng: Double) -> String {
    String(format: "%.6f,%.6f", locale: Locale(identifier: "en_US_POSIX"), lng, lat)
}

public func osrmRouteURL(fromLat: Double, fromLng: Double, toLat: Double, toLng: Double) -> String {
    "\(osrmBaseURL)/route/v1/driving/\(osrmCoordinate(lat: fromLat, lng: fromLng));\(osrmCoordinate(lat: toLat, lng: toLng))?overview=false"
}

public func osrmTableURL(originLat: Double, originLng: Double, destinations: [(Double, Double)]) -> String {
    var coords = [osrmCoordinate(lat: originLat, lng: originLng)]
    coords += destinations.map { osrmCoordinate(lat: $0.0, lng: $0.1) }
    return "\(osrmBaseURL)/table/v1/driving/\(coords.joined(separator: ";"))?sources=0&annotations=distance,duration"
}

// MARK: - Mileage

public let mileageDay = "day_route"
public let mileageManual = "manual"
public let sourceRoad = "road"
public let sourceHand = "hand"
public let statusOK = "ok"
public let statusPending = "pending"
public let pillRoad = "Road miles"
public let pillHand = "Entered by hand"
public let pillWaiting = "Waiting for connection"

public struct MileageStop: Codable, Equatable, Sendable {
    public var label: String
    public var address: String
    public var lat: Double
    public var lng: Double
    public init(label: String = "", address: String = "", lat: Double = 0, lng: Double = 0) {
        self.label = label
        self.address = address
        self.lat = lat
        self.lng = lng
    }
}

public struct MileageLeg: Codable, Equatable, Sendable {
    public var from: String
    public var to: String
    public var meters: Double
    public var seconds: Double
    public init(from: String = "", to: String = "", meters: Double = 0, seconds: Double = 0) {
        self.from = from
        self.to = to
        self.meters = meters
        self.seconds = seconds
    }
}

public struct MileageEntry: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var date: String
    public var type: String
    public var purpose: String
    public var stops: [MileageStop]
    public var legs: [MileageLeg]
    public var totalMiles: Double?
    public var source: String
    public var status: String
    public var note: String

    public init(
        id: String,
        date: String,
        type: String,
        purpose: String = "",
        stops: [MileageStop] = [],
        legs: [MileageLeg] = [],
        totalMiles: Double? = nil,
        source: String,
        status: String,
        note: String = ""
    ) {
        self.id = id
        self.date = date
        self.type = type
        self.purpose = purpose
        self.stops = stops
        self.legs = legs
        self.totalMiles = totalMiles
        self.source = source
        self.status = status
        self.note = note
    }
}

public struct MileageFile: Codable, Equatable, Sendable {
    public var entries: [MileageEntry]
    public init(entries: [MileageEntry] = []) { self.entries = entries }
}

public func clipPurpose(_ raw: String) -> String { String(singleLine(raw).prefix(80)).trimmingCharacters(in: .whitespacesAndNewlines) }
public func clipNote(_ raw: String) -> String { String(singleLine(raw).prefix(240)).trimmingCharacters(in: .whitespacesAndNewlines) }

public func parseHandMiles(_ raw: String) -> Double? {
    let value = Double(raw.trimmingCharacters(in: .whitespacesAndNewlines))
    guard let value, value.isFinite, value >= 0, value <= 2_000 else { return nil }
    return roundMiles(value)
}

public func mileageHeadline(_ entry: MileageEntry) -> String {
    if !entry.purpose.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return entry.purpose }
    if entry.type == mileageDay {
        let stops = entry.stops.filter { $0.label.caseInsensitiveCompare("Home") != .orderedSame }.count
        return "Day route - \(stops) stops"
    }
    return "Trip"
}

public func mileagePill(_ entry: MileageEntry) -> String {
    if entry.status == statusPending { return pillWaiting }
    if entry.source == sourceHand { return pillHand }
    return pillRoad
}

public func summedMiles(_ entries: [MileageEntry]) -> Double {
    roundMiles(entries.filter { $0.status == statusOK }.reduce(0) { $0 + ($1.totalMiles ?? 0) })
}

public func handMileageEntry(id: String, date: String, purpose: String, note: String, miles: Double) -> MileageEntry {
    MileageEntry(id: id, date: date, type: mileageManual, purpose: clipPurpose(purpose), totalMiles: miles, source: sourceHand, status: statusOK, note: clipNote(note))
}

// MARK: - Directions

public struct MapDirection: Equatable, Sendable {
    public var originLat: Double
    public var originLng: Double
    public var destLat: Double
    public var destLng: Double
    public var waypoints: [(Double, Double)]
    public init(originLat: Double, originLng: Double, destLat: Double, destLng: Double, waypoints: [(Double, Double)]) {
        self.originLat = originLat
        self.originLng = originLng
        self.destLat = destLat
        self.destLng = destLng
        self.waypoints = waypoints
    }

    // Tuples can't be compared automatically, so compare them by hand.
    public static func == (lhs: MapDirection, rhs: MapDirection) -> Bool {
        lhs.originLat == rhs.originLat && lhs.originLng == rhs.originLng
            && lhs.destLat == rhs.destLat && lhs.destLng == rhs.destLng
            && lhs.waypoints.count == rhs.waypoints.count
            && zip(lhs.waypoints, rhs.waypoints).allSatisfy { $0.0 == $1.0 && $0.1 == $1.1 }
    }
}

public func needsMapsChunkNotice(stopCount: Int) -> Bool { stopCount > 9 }

public func mapDirections(homeLat: Double, homeLng: Double, stops: [(Double, Double)], returnHome: Bool) -> [MapDirection] {
    if stops.isEmpty { return [] }
    var remaining = stops
    var legs: [MapDirection] = []
    var origin = (homeLat, homeLng)
    while !remaining.isEmpty {
        let take = Array(remaining.prefix(9))
        remaining.removeFirst(take.count)
        if remaining.isEmpty && returnHome {
            legs.append(MapDirection(originLat: origin.0, originLng: origin.1, destLat: homeLat, destLng: homeLng, waypoints: take))
        } else {
            let dest = take.last ?? origin
            legs.append(MapDirection(originLat: origin.0, originLng: origin.1, destLat: dest.0, destLng: dest.1, waypoints: Array(take.dropLast())))
            origin = dest
        }
    }
    return legs
}

public func googleMapsWebURL(originLat: Double, originLng: Double, destLat: Double, destLng: Double, waypoints: [(Double, Double)]) -> String {
    func coord(_ lat: Double, _ lng: Double) -> String {
        String(format: "%.6f,%.6f", locale: Locale(identifier: "en_US_POSIX"), lat, lng)
    }
    func enc(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? value
    }
    var base = "https://www.google.com/maps/dir/?api=1&origin=\(enc(coord(originLat, originLng)))&destination=\(enc(coord(destLat, destLng)))&travelmode=driving"
    if !waypoints.isEmpty {
        let joined = waypoints.map { coord($0.0, $0.1) }.joined(separator: "|")
        base += "&waypoints=\(enc(joined))"
    }
    return base
}

// Navigate opens the place in a maps app the way a search does, so the address can be checked
// there before a trip is started. None of these links starts driving directions.

private func mapsPoint(_ lat: Double, _ lng: Double) -> String {
    String(format: "%.6f,%.6f", locale: Locale(identifier: "en_US_POSIX"), lat, lng)
}

private func mapsQuery(_ value: String) -> String {
    var allowed = CharacterSet.urlQueryAllowed
    allowed.remove(charactersIn: "&+=?#")
    return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
}

/// With coordinates, a pin at that exact spot named with the address. Without, a search for the address.
public func appleMapsURL(lat: Double?, lng: Double?, address: String) -> URL? {
    let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
    if let lat, let lng {
        let point = mapsPoint(lat, lng)
        let name = trimmed.isEmpty ? point : trimmed
        return URL(string: "https://maps.apple.com/?ll=\(point)&q=\(mapsQuery(name))")
    }
    guard !trimmed.isEmpty else { return nil }
    return URL(string: "https://maps.apple.com/?q=\(mapsQuery(trimmed))")
}

public func googleMapsAppURL(lat: Double?, lng: Double?, address: String) -> URL? {
    if let lat, let lng {
        let point = mapsPoint(lat, lng)
        return URL(string: "comgooglemaps://?q=\(point)&center=\(point)")
    }
    let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    return URL(string: "comgooglemaps://?q=\(mapsQuery(trimmed))")
}

public func wazeURL(lat: Double?, lng: Double?, address: String) -> URL? {
    if let lat, let lng {
        return URL(string: "waze://?ll=\(mapsPoint(lat, lng))")
    }
    let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    return URL(string: "waze://?q=\(mapsQuery(trimmed))")
}

public func googleMapsAppDayURL(originLat: Double, originLng: Double, destLat: Double, destLng: Double, waypoints: [(Double, Double)]) -> URL? {
    func coord(_ lat: Double, _ lng: Double) -> String {
        String(format: "%.6f,%.6f", locale: Locale(identifier: "en_US_POSIX"), lat, lng)
    }
    var parts = [coord(originLat, originLng)]
    parts += waypoints.map { coord($0.0, $0.1) }
    parts.append(coord(destLat, destLng))
    let daddr = parts.dropFirst().joined(separator: "+to:")
    let saddr = parts[0]
    let encodedS = saddr.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? saddr
    let encodedD = daddr.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? daddr
    return URL(string: "comgooglemaps://?saddr=\(encodedS)&daddr=\(encodedD)&directionsmode=driving")
}

// MARK: - Money and receipts

public func formatDollars(_ cents: Int) -> String {
    let negative = cents < 0
    let absValue = abs(cents)
    let dollars = absValue / 100
    let frac = absValue % 100
    let formatter = NumberFormatter()
    // The plain "POSIX" locale leaves the commas out, so $1,234.56 printed as $1234.56.
    formatter.locale = Locale(identifier: "en_US")
    formatter.numberStyle = .decimal
    formatter.usesGroupingSeparator = true
    formatter.groupingSeparator = ","
    formatter.groupingSize = 3
    formatter.maximumFractionDigits = 0
    let grouped = formatter.string(from: NSNumber(value: dollars)) ?? "\(dollars)"
    let body = "$\(grouped).\(String(format: "%02d", frac))"
    return negative ? "-" + body : body
}

public func centsToPlain(_ cents: Int) -> String {
    let dollars = cents / 100
    let frac = abs(cents % 100)
    return "\(dollars).\(String(format: "%02d", frac))"
}

public func acceptAmountText(_ raw: String) -> String? {
    var filtered = ""
    var seenDot = false
    var fracDigits = 0
    for ch in raw {
        if ch == "," || ch == "$" || ch == " " { continue }
        if ch.isNumber && !seenDot { filtered.append(ch); continue }
        if ch.isNumber && seenDot && fracDigits < 2 {
            filtered.append(ch)
            fracDigits += 1
            continue
        }
        if ch == "." && !seenDot {
            seenDot = true
            filtered.append(".")
        }
    }
    if filtered.isEmpty { return "" }
    let value = Double(filtered) ?? 0
    if value > 1_000_000 { return nil }
    return filtered
}

public func centsFromAmountText(_ raw: String) -> Int? {
    let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if text.isEmpty { return nil }
    guard let value = Double(text), value.isFinite, value >= 0, value <= 1_000_000 else { return nil }
    return Int((value * 100).rounded())
}

public struct JobReceiptSummary: Equatable, Sendable {
    public var count: Int
    public var totalCents: Int
    public var missing: Int
    public var categories: [(String, Int)]
    public var anyAmount: Bool

    // Tuples can't be compared automatically, so compare them by hand.
    public static func == (lhs: JobReceiptSummary, rhs: JobReceiptSummary) -> Bool {
        lhs.count == rhs.count && lhs.totalCents == rhs.totalCents && lhs.missing == rhs.missing
            && lhs.anyAmount == rhs.anyAmount
            && lhs.categories.count == rhs.categories.count
            && zip(lhs.categories, rhs.categories).allSatisfy { $0.0 == $1.0 && $0.1 == $1.1 }
    }
}

public func jobReceiptSummary(photoNames: [String], entries: [ReceiptEntry]) -> JobReceiptSummary {
    // Two rows for one photo must never crash the screen. The first one is used.
    let byName = Dictionary(entries.map { ($0.fileName, $0) }, uniquingKeysWith: { first, _ in first })
    var total = 0
    var missing = 0
    var any = false
    var sums = Dictionary(uniqueKeysWithValues: ReceiptCategories.choices.map { ($0, 0) })
    var uncategorized = 0
    for name in photoNames {
        guard let cents = byName[name]?.amountCents else {
            missing += 1
            continue
        }
        any = true
        total += cents
        let category = byName[name]?.category.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if sums[category] != nil {
            sums[category, default: 0] += cents
        } else {
            uncategorized += cents
        }
    }
    var listed: [(String, Int)] = ReceiptCategories.choices.compactMap { category in
        let cents = sums[category] ?? 0
        return cents == 0 ? nil : (category, cents)
    }
    if uncategorized != 0 { listed.append(("No category", uncategorized)) }
    return JobReceiptSummary(count: photoNames.count, totalCents: total, missing: missing, categories: listed, anyAmount: any)
}

public func receiptStampLines(
    workOrder: String,
    customer: String,
    cityState: String,
    date: String,
    technician1: String,
    technician2: String
) -> [String] {
    let who = [customer, cityState].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: " · ")
    let techs = [technician1, technician2].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: ", ")
    var lines = [workOrder.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Work order" : workOrder.trimmingCharacters(in: .whitespacesAndNewlines)]
    if !who.isEmpty { lines.append(who) }
    let day = date.trimmingCharacters(in: .whitespacesAndNewlines)
    if !day.isEmpty { lines.append(day) }
    if !techs.isEmpty { lines.append("Tech: \(techs)") }
    return lines
}

public func importedFileName(_ original: String, taken: (String) -> Bool) -> String {
    let safe = original.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "file" : original.trimmingCharacters(in: .whitespacesAndNewlines)
    let parts = {
        let name = safe
        guard let dot = name.lastIndex(of: "."), name.distance(from: name.startIndex, to: dot) > 0 else { return (name, "") }
        return (String(name[..<dot]), String(name[dot...]))
    }()
    let first = "\(parts.0)_imported\(parts.1)"
    if !taken(safe) { return safe }
    if !taken(first) { return first }
    var n = 2
    while n < 10_000 {
        let candidate = "\(parts.0)_imported_\(n)\(parts.1)"
        if !taken(candidate) { return candidate }
        n += 1
    }
    return first
}

public func receiptTileSubtitle(photoNames: [String], entries: [ReceiptEntry]) -> String {
    let summary = jobReceiptSummary(photoNames: photoNames, entries: entries)
    if !summary.anyAmount { return "Receipt photos are compressed and stamped with the work order and the job details." }
    let label = summary.count == 1 ? "1 receipt" : "\(summary.count) receipts"
    return "\(label) - \(formatDollars(summary.totalCents))"
}

public func receiptExportStem(date: String, workOrder: String, vendor: String, cents: Int?) -> String {
    func token(_ raw: String) -> String {
        let cleaned = raw.map { ch -> Character in
            if ch.isLetter || ch.isNumber || ch == "-" { return ch }
            return "-"
        }
        let collapsed = String(cleaned).replacingOccurrences(of: "-+", with: "-", options: .regularExpression)
        return collapsed.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }
    let day = date.isEmpty ? "nodate" : token(date)
    var parts = [day, token(workOrder), token(vendor)].filter { !$0.isEmpty }
    if let cents { parts.append(centsToPlain(cents)) }
    let stem = parts.joined(separator: "_")
    return stem.isEmpty ? "receipt" : stem
}

public func updatedLabel(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
    if calendar.isDate(date, inSameDayAs: now) { return "Updated today" }
    if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
        return "Updated yesterday"
    }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "MMM d, yyyy"
    return "Updated \(formatter.string(from: date))"
}

// MARK: - Import rules

public struct ImportReviewState: Codable, Equatable, Sendable {
    public var hidden: Bool
    public var movableAtReview: Int
    public init(hidden: Bool = false, movableAtReview: Int = 0) {
        self.hidden = hidden
        self.movableAtReview = movableAtReview
    }
}

public func showImportedPill(movable: Int, review: ImportReviewState?) -> Bool {
    if movable <= 0 { return false }
    guard let review, review.hidden else { return true }
    return movable > review.movableAtReview
}

public func enoughFreeSpace(usableBytes: Int64, uncompressed: Int64) -> Bool {
    if usableBytes <= 0 { return true }
    if uncompressed < 0 { return false }
    let margin = uncompressed / 10
    let needed = uncompressed > Int64.max - margin ? Int64.max : uncompressed + margin
    return usableBytes >= needed
}

public func exceedsZipRatio(uncompressed: Int64, consumed: Int64) -> Bool {
    if uncompressed <= 0 { return false }
    if consumed <= 0 { return true }
    if consumed > Int64.max / Int64(JobImportRules.maxRatio) { return false }
    return uncompressed > consumed * Int64(JobImportRules.maxRatio)
}

public func separateJobName(base: String, taken: (String) -> Bool) -> String? {
    var n = 2
    while n < 10_000 {
        let suffix = "_\(n)"
        var stem = base
        if stem.count + suffix.count > 64 {
            stem = String(stem.prefix(64 - suffix.count)).trimmingCharacters(in: CharacterSet(charactersIn: " ._"))
        }
        if stem.isEmpty { return nil }
        guard let candidate = WorkOrderNames.sanitize(stem + suffix) else { return nil }
        if !taken(candidate) { return candidate }
        n += 1
    }
    return nil
}

public func senderToken(_ name: String) -> String {
    let cleaned = String(name.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }.prefix(40))
    return cleaned.isEmpty ? "import" : cleaned
}

public func importFolderName(date: String, technician1: String, taken: (String) -> Bool) -> String {
    let base = "\(date)_\(senderToken(technician1))"
    if !taken(base) { return base }
    var n = 2
    while n < 10_000 {
        let name = "\(base)_\(n)"
        if !taken(name) { return name }
        n += 1
    }
    return "\(base)_\(n)"
}

public func normalizeZipEntry(_ raw: String) -> String? {
    let swapped = raw.replacingOccurrences(of: "\\", with: "/")
    if swapped.contains("\u{0}") { return nil }
    let parts = swapped.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
    if parts.contains("..") { return nil }
    return parts.filter { !$0.isEmpty && $0 != "." }.joined(separator: "/")
}

public enum PdfPageBreak: Equatable { case stay, newPage, split }

public func pdfBreakFor(currentY: Double, blockHeight: Double, pageBottom: Double, fullBody: Double) -> PdfPageBreak {
    if blockHeight <= 0.01 { return .stay }
    if currentY + blockHeight <= pageBottom + 0.05 { return .stay }
    if blockHeight <= fullBody + 0.05 { return .newPage }
    return .split
}

public let storageLine = "New jobs are saved in On My iPhone > The Cravey App > FieldJobKit, where the Files app can open them."
/// The fine print at the bottom of every screen. `revised` is the day this build was made, so the
/// date moves on with every release by itself.
public func companyFooter(revised: String) -> String {
    "Cravey Contractors LLC- Revised on " + revised
}

/// The earliest date on record for the app. Change it here if the real start date is known.
public let appFirstBuilt = "10/24/2026"

/// A build day the way the footer and Settings show it: 11/12/2026, in Georgia time.
public func revisedDateText(_ built: Date) -> String {
    let format = DateFormatter()
    format.locale = Locale(identifier: "en_US_POSIX")
    format.timeZone = TimeZone(identifier: "America/New_York")
    format.dateFormat = "MM/dd/yyyy"
    return format.string(from: built)
}
public let appVersionLabel = "1.20.0"
public let galleryNote = "Photos and videos are compressed as they are saved. A photo or video taken with the camera gets a small work order number in the bottom right. Videos in this job are named with _compressed. The originals on your phone stay as they are. Check files to share or delete them. Delete removes the copy in this job. The original on your phone stays. Hold a file name to select it."

// MARK: - Navigation address

public enum NavigationTarget: Equatable, Sendable {
    /// The full address to hand to the maps app.
    case ready(String)
    case missingAddress
    /// The street address has no town, so a maps app could pick the same street in another town.
    case missingCity
}

private let usStateCodes: Set<String> = [
    "AL", "AK", "AZ", "AR", "CA", "CO", "CT", "DE", "FL", "GA", "HI", "ID", "IL", "IN", "IA", "KS",
    "KY", "LA", "ME", "MD", "MA", "MI", "MN", "MS", "MO", "MT", "NE", "NV", "NH", "NJ", "NM", "NY",
    "NC", "ND", "OH", "OK", "OR", "PA", "RI", "SC", "SD", "TN", "TX", "UT", "VT", "VA", "WA", "WV",
    "WI", "WY", "DC",
]

private let usStateNames: [String] = [
    "alabama", "alaska", "arizona", "arkansas", "california", "colorado", "connecticut", "delaware",
    "florida", "georgia", "hawaii", "idaho", "illinois", "indiana", "iowa", "kansas", "kentucky",
    "louisiana", "maine", "maryland", "massachusetts", "michigan", "minnesota", "mississippi",
    "missouri", "montana", "nebraska", "nevada", "new hampshire", "new jersey", "new mexico",
    "new york", "north carolina", "north dakota", "ohio", "oklahoma", "oregon", "pennsylvania",
    "rhode island", "south carolina", "south dakota", "tennessee", "texas", "utah", "vermont",
    "virginia", "washington", "west virginia", "wisconsin", "wyoming",
]

/// True when an address already ends with its town: a ZIP code, or a comma followed by a state.
public func addressHasTown(_ address: String) -> Bool {
    let text = singleLine(address).trimmingCharacters(in: .whitespacesAndNewlines)
    if text.range(of: #"\b\d{5}(-\d{4})?\s*$"#, options: .regularExpression) != nil { return true }
    guard let comma = text.lastIndex(of: ",") else { return false }
    let tail = text[text.index(after: comma)...]
        .trimmingCharacters(in: .whitespacesAndNewlines)
        .trimmingCharacters(in: CharacterSet(charactersIn: "."))
    if usStateCodes.contains(tail.uppercased()) { return true }
    let lower = tail.lowercased()
    return usStateNames.contains { lower == $0 || lower.hasSuffix(" " + $0) }
}

/// Joins the street address with the job's City and state box, so Navigate never guesses the town.
/// The city is left off only when the address already ends with it.
public func navigationTarget(address: String, cityState: String) -> NavigationTarget {
    let street = singleLine(address).trimmingCharacters(in: CharacterSet(charactersIn: " ,").union(.whitespacesAndNewlines))
    let town = singleLine(cityState).trimmingCharacters(in: CharacterSet(charactersIn: " ,").union(.whitespacesAndNewlines))
    if street.isEmpty { return .missingAddress }
    if town.isEmpty {
        return addressHasTown(street) ? .ready(street) : .missingCity
    }
    if street.lowercased().contains(town.lowercased()) { return .ready(street) }
    return .ready(street + ", " + town)
}
