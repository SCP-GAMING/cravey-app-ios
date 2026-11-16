import CoreLocation
import CraveyCore
import Foundation
import Network

@MainActor
final class NetworkMonitor: ObservableObject {
    @Published var online = true
    private let monitor = NWPathMonitor()
    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            DispatchQueue.main.async { self?.online = path.status == .satisfied }
        }
        monitor.start(queue: DispatchQueue(label: "cravey.network"))
    }
}

struct GeoHit: Identifiable, Equatable {
    let id = UUID()
    var label: String
    var lat: Double
    var lng: Double
}

enum AddressLookup {
    private static var lastNominatim = Date.distantPast

    static func lookup(_ raw: String) async throws -> [GeoHit] {
        let query = singleLine(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        if query.isEmpty { return [] }
        // The phone's own lookup reports "nothing found" as an error. That must not stop the
        // second lookup from running, so any failure here just counts as no results.
        let local = (try? await phoneLookup(query)) ?? []
        let kept = local.filter { isContinentalUS(countryCode: $0.country, admin: $0.admin, latitude: $0.lat, longitude: $0.lng) }
        if !kept.isEmpty { return kept.map { GeoHit(label: $0.label, lat: $0.lat, lng: $0.lng) } }
        return try await nominatim(query)
    }

    private static func phoneLookup(_ query: String) async throws -> [(label: String, lat: Double, lng: Double, country: String?, admin: String?)] {
        let geocoder = CLGeocoder()
        let region = CLCircularRegion(
            center: CLLocationCoordinate2D(latitude: 39.8, longitude: -98.5),
            radius: 2_500_000,
            identifier: "continental-us"
        )
        let marks: [CLPlacemark] = try await withCheckedThrowingContinuation { continuation in
            geocoder.geocodeAddressString(query, in: region) { marks, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: marks ?? [])
                }
            }
        }
        return marks.compactMap { mark in
            guard let loc = mark.location else { return nil }
            let label = [mark.name, mark.locality, mark.administrativeArea].compactMap { $0 }.joined(separator: ", ")
            return (label.isEmpty ? query : label, loc.coordinate.latitude, loc.coordinate.longitude, mark.isoCountryCode, mark.administrativeArea)
        }
    }

    static func nominatim(_ query: String) async throws -> [GeoHit] {
        let wait = 1 - Date().timeIntervalSince(lastNominatim)
        if wait > 0 { try await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
        lastNominatim = Date()
        var parts = URLComponents(string: "https://nominatim.openstreetmap.org/search")!
        parts.queryItems = [
            URLQueryItem(name: "format", value: "jsonv2"),
            URLQueryItem(name: "addressdetails", value: "1"),
            URLQueryItem(name: "countrycodes", value: "us"),
            URLQueryItem(name: "limit", value: "5"),
            URLQueryItem(name: "q", value: query),
        ]
        var request = URLRequest(url: parts.url!)
        request.setValue("com.fieldjobkit.app/1.22.0", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw LookupError.offline
        }
        let rows = (try JSONSerialization.jsonObject(with: data) as? [[String: Any]]) ?? []
        var hits: [GeoHit] = []
        for row in rows {
            guard let lat = Double(row["lat"] as? String ?? ""), let lng = Double(row["lon"] as? String ?? "") else { continue }
            let address = row["address"] as? [String: Any]
            let admin = (address?["state"] as? String) ?? ""
            let country = (address?["country_code"] as? String)?.uppercased()
            if !isContinentalUS(countryCode: country, admin: admin, latitude: lat, longitude: lng) { continue }
            let hit = GeoHit(label: (row["display_name"] as? String) ?? query, lat: lat, lng: lng)
            hits.append(hit)
            if hits.count == 5 { break }
        }
        if hits.isEmpty, rows.contains(where: { row in
            let lat = Double(row["lat"] as? String ?? "") ?? 0
            let lng = Double(row["lon"] as? String ?? "") ?? 0
            return !isContinentalUS(countryCode: "US", admin: nil, latitude: lat, longitude: lng)
        }) {
            throw LookupError.outside
        }
        return hits
    }

    enum LookupError: LocalizedError {
        case offline, outside, missing
        var errorDescription: String? {
            switch self {
            case .offline: return "No internet connection. Connect and try again."
            case .outside: return "That address isn't in the continental US."
            case .missing: return "We couldn't find that address. Check the street, city, and state."
            }
        }
    }
}

enum RoadRouter {
    static func route(fromLat: Double, fromLng: Double, toLat: Double, toLng: Double) async -> (miles: Double, minutes: Int)? {
        guard let url = URL(string: osrmRouteURL(fromLat: fromLat, fromLng: fromLng, toLat: toLat, toLng: toLng)) else { return nil }
        var request = URLRequest(url: url)
        request.setValue("com.fieldjobkit.app/1.22.0", forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (object["code"] as? String) == "Ok",
              let routes = object["routes"] as? [[String: Any]],
              let first = routes.first,
              let meters = first["distance"] as? Double,
              let seconds = first["duration"] as? Double
        else { return nil }
        return (milesFromMeters(meters), minutesFromSeconds(seconds))
    }
}

@MainActor
final class PlannerModel: ObservableObject {
    @Published var file = PlannerFile()
    @Published var slotA: PlannerEntry?
    @Published var slotB: PlannerEntry?
    @Published var pairMiles: String?
    @Published var pairMinutes: String?
    @Published var adjusting: PlannerEntry?
    @Published var expanded = false
    let directory: URL

    init(directory: URL) {
        self.directory = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        load()
    }

    private var url: URL { directory.appendingPathComponent("planner.json") }

    func load() {
        guard let data = try? Data(contentsOf: url) else {
            file = PlannerFile(weekStart: weekStartISO())
            return
        }
        file = resetPlannerWeek(decodePlanner(data))
        save()
    }

    func save() {
        file = resetPlannerWeek(file)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(file) else { return }
        let tmp = directory.appendingPathComponent("planner.json.tmp")
        let bak = directory.appendingPathComponent("planner.json.bak")
        if FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.removeItem(at: bak)
            try? FileManager.default.copyItem(at: url, to: bak)
        }
        // If the new copy can't be written (a full phone), the saved file is left as it is.
        guard (try? data.write(to: tmp, options: .atomic)) != nil else { return }
        if FileManager.default.fileExists(atPath: url.path) { try? FileManager.default.removeItem(at: url) }
        try? FileManager.default.moveItem(at: tmp, to: url)
    }

    func checkSunday() {
        let next = resetPlannerWeek(file)
        if next != file {
            file = next
            slotA = nil
            slotB = nil
            save()
        }
    }

    func upsert(_ entry: PlannerEntry, replacingDay: Bool) {
        if let index = file.entries.firstIndex(where: { sameWorkOrder($0.workOrder, entry.workOrder) }) {
            var existing = file.entries[index]
            let day = replacingDay ? entry.day : existing.day
            existing.address = entry.address
            existing.lat = entry.lat
            existing.lng = entry.lng
            existing.workOrder = entry.workOrder
            existing.day = day
            existing.homeMiles = nil
            existing.homeMinutes = nil
            existing.homeSource = nil
            file.entries[index] = existing
        } else {
            file.entries.append(entry)
        }
        save()
    }

    func removePin(_ workOrder: String) {
        file.entries.removeAll { sameWorkOrder($0.workOrder, workOrder) }
        if sameWorkOrder(slotA?.workOrder ?? "", workOrder) { slotA = nil }
        if sameWorkOrder(slotB?.workOrder ?? "", workOrder) { slotB = nil }
        save()
    }

    func renamePin(from: String, to: String) -> String? {
        guard let index = file.entries.firstIndex(where: { sameWorkOrder($0.workOrder, from) }) else { return nil }
        if file.entries.contains(where: { sameWorkOrder($0.workOrder, to) && !sameWorkOrder($0.workOrder, from) }) {
            return duplicatePlannerPinMessage(to)
        }
        file.entries[index].workOrder = to
        save()
        return nil
    }

    func setDay(_ workOrder: String, day: PlanDay?) {
        guard let index = file.entries.firstIndex(where: { sameWorkOrder($0.workOrder, workOrder) }) else { return }
        file.entries[index].day = day?.rawValue
        save()
    }
}

@MainActor
final class MileageModel: ObservableObject {
    @Published var file = MileageFile()
    @Published var month = Date()
    let directory: URL
    init(directory: URL) {
        self.directory = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        load()
    }
    private var url: URL { directory.appendingPathComponent("mileage_log.json") }
    func load() {
        if let data = try? Data(contentsOf: url), let decoded = try? JSONDecoder().decode(MileageFile.self, from: data) {
            file = decoded
        }
    }
    func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(file) else { return }
        let tmp = directory.appendingPathComponent("mileage_log.json.tmp")
        let bak = directory.appendingPathComponent("mileage_log.json.bak")
        if FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.removeItem(at: bak)
            try? FileManager.default.copyItem(at: url, to: bak)
        }
        // If the new copy can't be written (a full phone), the saved file is left as it is.
        guard (try? data.write(to: tmp, options: .atomic)) != nil else { return }
        if FileManager.default.fileExists(atPath: url.path) { try? FileManager.default.removeItem(at: url) }
        try? FileManager.default.moveItem(at: tmp, to: url)
    }
    func add(_ entry: MileageEntry) {
        file.entries.append(entry)
        save()
    }
    func delete(_ id: String) {
        file.entries.removeAll { $0.id == id }
        save()
    }
}

enum SupportFiles {
    static func directory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent("FieldJobKit", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    static func caches() -> URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
    }
}
