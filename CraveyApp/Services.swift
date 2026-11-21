import CoreLocation
import CraveyCore
import Foundation
import Network
import Security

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
        request.setValue("com.fieldjobkit.app/1.22.1", forHTTPHeaderField: "User-Agent")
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
        request.setValue("com.fieldjobkit.app/1.22.1", forHTTPHeaderField: "User-Agent")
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

// MARK: - Office server

// Signing in to the Cravey Server. None of this runs until a server address has been typed
// into Settings. With no address the app is exactly as it was: no sign-in, no account, and
// nothing sent anywhere.

/// The server said no, or couldn't be reached. The message is written for the person holding the phone.
struct ServerProblem: LocalizedError {
    var message: String
    var code: Int = 0
    var status: String = ""
    var errorDescription: String? { message }
    var signInNeeded: Bool { code == 401 }
}

/// This phone's sign-in to the Cravey Server: the address, the sign-in token, and what the
/// server last said about the account. The token is kept in the iPhone's Keychain. The
/// password is never kept.
@MainActor
final class ServerSession: ObservableObject {
    static let shared = ServerSession()

    /// The server address from Settings. Blank means no server is set up and nothing is asked.
    @Published private(set) var url: String
    @Published private(set) var account: ServerAccount?
    /// Whether the server said a sign-in is required, the last time it answered.
    @Published private(set) var live: Bool
    @Published private(set) var gate: GateState = .open
    /// Words for the person when the server couldn't be reached.
    @Published private(set) var message = ""
    /// True when the server answered the last check.
    @Published private(set) var reached = false
    private var checkedAt: Date?
    private var lastCheckStarted = Date.distantPast

    private static let urlKey = "server_url"
    private static let accountKey = "server_account"
    private static let liveKey = "server_live"
    private static let checkedKey = "server_checked_at"
    private static let keychainService = "com.fieldjobkit.app.server"
    private static let keychainAccount = "token"

    var hasServer: Bool { !url.isEmpty }
    var signedIn: Bool { !token.isEmpty }
    var canSend: Bool { hasServer && signedIn && account?.isActive == true }

    private init() {
        let defaults = UserDefaults.standard
        url = defaults.string(forKey: Self.urlKey) ?? ""
        live = defaults.bool(forKey: Self.liveKey)
        let saved = defaults.double(forKey: Self.checkedKey)
        checkedAt = saved > 0 ? Date(timeIntervalSince1970: saved) : nil
        if let data = defaults.data(forKey: Self.accountKey) {
            account = try? JSONDecoder().decode(ServerAccount.self, from: data)
        }
        if token.isEmpty { account = nil }
        // Until the server is asked, go by what is already known. Someone with no sign-in on
        // a live server sees the sign-in page straight away.
        if url.isEmpty || !live {
            gate = .open
        } else if let account, !token.isEmpty {
            gate = account.isWaiting ? .waiting : SignInGate.decide(GateInput(
                hasServer: true, reached: false, live: live, lastKnownLive: live, signedIn: true,
                account: account, checkedAt: checkedAt, now: Date()))
        } else {
            gate = .signInNeeded
        }
    }

    // The Keychain keeps the token readable only by this app on this iPhone.
    private static func keychainQuery() -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: keychainService,
         kSecAttrAccount as String: keychainAccount]
    }

    var token: String {
        var query = Self.keychainQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var found: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    private func saveToken(_ value: String) {
        SecItemDelete(Self.keychainQuery() as CFDictionary)
        if value.isEmpty { return }
        var item = Self.keychainQuery()
        item[kSecValueData as String] = Data(value.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
    }

    private func saveAccount(_ value: ServerAccount?) {
        account = value
        if let value, let data = try? JSONEncoder().encode(value) {
            UserDefaults.standard.set(data, forKey: Self.accountKey)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.accountKey)
        }
    }

    /// Saves the address from Settings. A different server means a different sign-in.
    /// Returns false when what was typed isn't an address.
    func setURL(_ typed: String) -> Bool {
        let clean = ServerAddress.normalize(typed)
        if !typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && clean.isEmpty { return false }
        if clean == url { return true }
        saveToken("")
        saveAccount(nil)
        url = clean
        live = false
        checkedAt = nil
        reached = false
        message = ""
        gate = .open
        lastCheckStarted = .distantPast
        UserDefaults.standard.set(clean, forKey: Self.urlKey)
        UserDefaults.standard.set(false, forKey: Self.liveKey)
        UserDefaults.standard.removeObject(forKey: Self.checkedKey)
        return true
    }

    func signedInAs(token: String, account: ServerAccount) {
        saveToken(token)
        saveAccount(account)
    }

    func signOutHere() {
        saveToken("")
        saveAccount(nil)
    }

    /// Asks the server whether this phone's sign-in is still good, and works out whether the
    /// app may be used. Does nothing when no server address is set.
    /// With `force` false it asks at most once a minute.
    func check(force: Bool = true) async {
        guard hasServer else {
            gate = .open
            return
        }
        if !force && Date().timeIntervalSince(lastCheckStarted) < 60 { return }
        lastCheckStarted = Date()
        let client = ServerClient(baseURL: url, token: token)
        let status: ServerStatusInfo
        do {
            status = try await client.status()
        } catch {
            reached = false
            message = error.localizedDescription
            gate = SignInGate.decide(GateInput(
                hasServer: true, reached: false, live: live, lastKnownLive: live, signedIn: signedIn,
                account: account, checkedAt: checkedAt, now: Date()))
            return
        }

        if signedIn {
            do {
                saveAccount(try await client.me())
            } catch let problem as ServerProblem where problem.signInNeeded || problem.code == 403 {
                // Signed out by the server: blocked, banned, removed, or the sign-in ran out.
                signOutHere()
            } catch {
                // Keep what was known. The next check sorts it out.
            }
        }

        reached = true
        message = ""
        live = status.live
        checkedAt = Date()
        UserDefaults.standard.set(status.live, forKey: Self.liveKey)
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.checkedKey)
        gate = SignInGate.decide(GateInput(
            hasServer: true, reached: true, live: status.live, lastKnownLive: status.live, signedIn: signedIn,
            account: account, checkedAt: checkedAt, now: Date()))
    }
}

/// Talks to the Cravey Server. Every call is something the person asked for, or the check
/// that their sign-in is still good.
struct ServerClient {
    var baseURL: String
    var token: String = ""

    /// The name this phone gives the server, so a person can tell their sign-ins apart.
    static let deviceName = "iPhone"

    private func makeRequest(_ path: String, method: String, timeout: TimeInterval = 30) throws -> URLRequest {
        guard ServerAddress.isSafeToUse(baseURL) else {
            throw ServerProblem(message: "That address starts with http and is outside the office network, so passwords could be read on the way. Use the https address.")
        }
        guard let url = URL(string: baseURL + "/" + path) else {
            throw ServerProblem(message: "That doesn't look like a server address.")
        }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if !token.isEmpty { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        return request
    }

    /// Turns the server's "no" into words, or returns the data when it said yes.
    private func checked(_ data: Data, _ response: URLResponse) throws -> Data {
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if (200...299).contains(code) { return data }
        let answer = try? JSONDecoder().decode(ServerAnswer.self, from: data)
        var words = answer?.problem ?? ""
        if words.isEmpty {
            switch code {
            case 401: words = "Sign in again."
            case 403: words = "This account isn't allowed to do that."
            case 404: words = "The server doesn't have that. Check the server address."
            case 413: words = "That file is too large for the server."
            case 429: words = "Too many tries. Wait a minute and try again."
            default: words = "The server had a problem (\(code))."
            }
        }
        throw ServerProblem(message: words, code: code, status: answer?.text ?? "")
    }

    private func send(_ request: URLRequest) async throws -> Data {
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            return try checked(data, response)
        } catch let problem as ServerProblem {
            throw problem
        } catch {
            throw ServerProblem(message: "Can't reach the server at \(baseURL).")
        }
    }

    private func read<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw ServerProblem(message: "That address answered, but it isn't a Cravey Server. Check the server address.")
        }
    }

    private func post(_ path: String, body: [String: String]? = nil) async throws -> Data {
        var request = try makeRequest(path, method: "POST")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        return try await send(request)
    }

    func status() async throws -> ServerStatusInfo {
        var request = try makeRequest("api/status", method: "GET", timeout: 8)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        return try read(ServerStatusInfo.self, try await send(request))
    }

    func signIn(email: String, password: String) async throws -> SignInAnswer {
        try read(SignInAnswer.self, try await post("api/signin", body: ["email": email, "password": password, "device": Self.deviceName]))
    }

    func signUp(name: String, email: String, password: String) async throws -> SignInAnswer {
        // The phone apps are for the company's own people. The office confirms it when it lets them in.
        try read(SignInAnswer.self, try await post("api/signup", body: ["name": name, "email": email, "password": password, "side": "home", "device": Self.deviceName]))
    }

    func me() async throws -> ServerAccount {
        var request = try makeRequest("api/me", method: "GET")
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let account = try read(ServerAccount.self, try await send(request))
        if account.id.isEmpty { throw ServerProblem(message: "That address answered, but it isn't a Cravey Server. Check the server address.") }
        return account
    }

    func signOut() async throws {
        _ = try await post("api/signout")
    }

    func changePassword(current: String, new: String) async throws {
        _ = try await post("api/me/password", body: ["current": current, "new": new])
    }

    func inbox() async throws -> [ReceivedWorkOrder] {
        var request = try makeRequest("api/workorders/inbox", method: "GET")
        request.cachePolicy = .reloadIgnoringLocalCacheData
        return try read([ReceivedWorkOrder].self, try await send(request))
    }

    func markReceived(_ id: String) async throws {
        _ = try await post("api/workorders/\(Self.encode(id))/received")
    }

    /// Sends a job zip to the office. Returns the name it was saved under.
    func uploadJob(_ zip: URL) async throws -> String {
        var request = try makeRequest("api/jobs?fileName=\(Self.encode(zip.lastPathComponent))", method: "POST", timeout: 600)
        request.setValue("application/zip", forHTTPHeaderField: "Content-Type")
        do {
            let (data, response) = try await URLSession.shared.upload(for: request, fromFile: zip)
            return try read(ServerAnswer.self, try checked(data, response)).text
        } catch let problem as ServerProblem {
            throw problem
        } catch {
            throw ServerProblem(message: "The job didn't finish sending. Check the connection and try again.")
        }
    }

    /// Downloads a received work order's file and returns where it was saved.
    func download(_ order: ReceivedWorkOrder) async throws -> URL {
        let request = try makeRequest("api/workorders/\(Self.encode(order.id))/file", method: "GET", timeout: 600)
        do {
            let (temp, response) = try await URLSession.shared.download(for: request)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard (200...299).contains(code) else {
                _ = try checked((try? Data(contentsOf: temp)) ?? Data(), response)
                throw ServerProblem(message: "The server had a problem (\(code)).", code: code)
            }
            var name = (order.fileName as NSString).lastPathComponent
            if name.trimmingCharacters(in: .whitespaces).isEmpty { name = "work order.pdf" }
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("received-\(order.id)", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let dest = folder.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: dest.path) { try FileManager.default.removeItem(at: dest) }
            try FileManager.default.moveItem(at: temp, to: dest)
            return dest
        } catch let problem as ServerProblem {
            throw problem
        } catch {
            throw ServerProblem(message: "The file didn't finish downloading. Check the connection and try again.")
        }
    }

    private static func encode(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}
