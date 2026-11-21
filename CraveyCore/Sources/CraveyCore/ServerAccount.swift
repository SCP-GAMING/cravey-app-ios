import Foundation

// Accounts on the Cravey Server, as the phone sees them. Everything in this file is plain
// rules and text handling, so it can be tested without a phone or a server.
//
// The app only talks to the server when a server address has been typed into Settings.
// With no address, none of this runs and nobody is asked to sign in.

/// One account as the server reports it.
public struct ServerAccount: Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var email: String
    public var status: String
    public var role: String
    public var side: String

    public init(id: String, name: String, email: String, status: String, role: String, side: String) {
        self.id = id
        self.name = name
        self.email = email
        self.status = status
        self.role = role
        self.side = side
    }

    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        id = try box.decodeIfPresent(String.self, forKey: .id) ?? ""
        name = try box.decodeIfPresent(String.self, forKey: .name) ?? ""
        email = try box.decodeIfPresent(String.self, forKey: .email) ?? ""
        status = try box.decodeIfPresent(String.self, forKey: .status) ?? ""
        role = try box.decodeIfPresent(String.self, forKey: .role) ?? ""
        side = try box.decodeIfPresent(String.self, forKey: .side) ?? ""
    }

    public var isActive: Bool { status == "active" }
    public var isWaiting: Bool { status == "pending" }

    /// Short words for the account's standing, for the Settings screen.
    public var standing: String {
        switch status {
        case "active":
            switch role {
            case "owner": return "master login"
            case "admin": return "admin"
            default: return "active"
            }
        case "pending": return "waiting for the office to let you in"
        case "blocked": return "blocked"
        case "banned": return "closed"
        case "declined": return "not accepted"
        default: return status
        }
    }
}

public struct ServerStatusInfo: Decodable, Equatable, Sendable {
    public var name: String
    public var version: String
    public var live: Bool
    public var setupNeeded: Bool

    enum CodingKeys: String, CodingKey { case name, version, live, setupNeeded }

    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        name = try box.decodeIfPresent(String.self, forKey: .name) ?? ""
        version = try box.decodeIfPresent(String.self, forKey: .version) ?? ""
        // Anything can answer on an address. A Cravey Server always says whether it is live.
        live = try box.decode(Bool.self, forKey: .live)
        setupNeeded = try box.decode(Bool.self, forKey: .setupNeeded)
    }
}

public struct SignInAnswer: Decodable, Sendable {
    public var token: String
    public var account: ServerAccount?

    enum CodingKeys: String, CodingKey { case token, account }

    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        token = try box.decodeIfPresent(String.self, forKey: .token) ?? ""
        account = try box.decodeIfPresent(ServerAccount.self, forKey: .account)
        if account?.id.isEmpty == true { account = nil }
    }
}

/// The server's plain answer when there is nothing else to return, or when it says no.
public struct ServerAnswer: Decodable, Sendable {
    public var ok: Bool
    public var problem: String
    public var text: String

    enum CodingKeys: String, CodingKey { case ok, problem, text }

    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        ok = try box.decodeIfPresent(Bool.self, forKey: .ok) ?? false
        problem = try box.decodeIfPresent(String.self, forKey: .problem) ?? ""
        text = try box.decodeIfPresent(String.self, forKey: .text) ?? ""
    }
}

/// A work order someone sent to this person through the server.
public struct ReceivedWorkOrder: Decodable, Identifiable, Equatable, Sendable {
    public var id: String
    public var jobNumber: String
    public var title: String
    public var note: String
    public var fromName: String
    public var fileName: String
    public var size: Int64
    public var received: Bool

    enum CodingKeys: String, CodingKey { case id, jobNumber, title, note, fromName, fileName, size, received }

    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        id = try box.decode(String.self, forKey: .id)
        jobNumber = try box.decodeIfPresent(String.self, forKey: .jobNumber) ?? ""
        title = try box.decodeIfPresent(String.self, forKey: .title) ?? ""
        note = try box.decodeIfPresent(String.self, forKey: .note) ?? ""
        fromName = try box.decodeIfPresent(String.self, forKey: .fromName) ?? ""
        fileName = try box.decodeIfPresent(String.self, forKey: .fileName) ?? ""
        size = try box.decodeIfPresent(Int64.self, forKey: .size) ?? 0
        received = try box.decodeIfPresent(Bool.self, forKey: .received) ?? false
    }

    public var isJobZip: Bool { fileName.lowercased().hasSuffix(".zip") }
}

public enum ServerAddress {
    /// Tidies what was typed into a full address with no slash on the end, or "" when it is not
    /// an address. With no http:// or https:// typed, an address inside the office network gets
    /// http and anything else gets https.
    public static func normalize(_ typed: String) -> String {
        var text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        while text.hasSuffix("/") { text.removeLast() }
        if text.isEmpty || text.contains(where: { $0.isWhitespace }) { return "" }
        let lower = text.lowercased()
        if !lower.hasPrefix("http://") && !lower.hasPrefix("https://") {
            text = (isPrivateHost(hostOf(text)) ? "http://" : "https://") + text
        }
        return hostOf(afterScheme(text)).isEmpty ? "" : text
    }

    private static func afterScheme(_ address: String) -> String {
        guard let range = address.range(of: "://") else { return address }
        return String(address[range.upperBound...])
    }

    /// The host part of "host:port/path".
    public static func hostOf(_ addressWithoutScheme: String) -> String {
        let hostAndPort = addressWithoutScheme.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
        let host = hostAndPort.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
        return host.trimmingCharacters(in: .whitespaces)
    }

    /// True for addresses that only exist inside a home or office network: this phone itself,
    /// 10.x.x.x, 192.168.x.x, 172.16 to 172.31, names ending in .local, and names with no dot.
    public static func isPrivateHost(_ host: String) -> Bool {
        let name = host.trimmingCharacters(in: .whitespaces).lowercased()
        if name.isEmpty { return false }
        if name == "localhost" || name.hasSuffix(".local") || !name.contains(".") { return true }
        let parts = name.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard parts.count == 4, let a = parts[0], let b = parts[1], parts[2] != nil, parts[3] != nil else { return false }
        return a == 10 || a == 127 || (a == 192 && b == 168) || (a == 172 && (16...31).contains(b))
    }

    /// Plain http is only allowed inside the office network. Anywhere else a password could be
    /// read on the way, so the app refuses and asks for an https address.
    public static func isSafeToUse(_ address: String) -> Bool {
        let lower = address.lowercased()
        if lower.hasPrefix("https://") { return true }
        if !lower.hasPrefix("http://") { return false }
        return isPrivateHost(hostOf(afterScheme(address)))
    }
}

public enum GateState: Equatable, Sendable {
    /// Carry on: no server is set up, the server isn't live yet, or the person is signed in and active.
    case open
    /// The server is live and nobody is signed in on this phone.
    case signInNeeded
    /// Signed up, and waiting for the office to let them in.
    case waiting
    /// The server is live and can't be reached, and there is no recent sign-in to go on.
    case serverDown
}

public struct GateInput: Sendable {
    public var hasServer: Bool
    /// True when the server answered just now.
    public var reached: Bool
    /// What the server said just now. Only meaningful when `reached`.
    public var live: Bool
    /// What the server said the last time it answered.
    public var lastKnownLive: Bool
    public var signedIn: Bool
    public var account: ServerAccount?
    public var checkedAt: Date?
    public var now: Date

    public init(hasServer: Bool, reached: Bool, live: Bool, lastKnownLive: Bool, signedIn: Bool, account: ServerAccount?, checkedAt: Date?, now: Date) {
        self.hasServer = hasServer
        self.reached = reached
        self.live = live
        self.lastKnownLive = lastKnownLive
        self.signedIn = signedIn
        self.account = account
        self.checkedAt = checkedAt
        self.now = now
    }
}

public enum SignInGate {
    /// How long someone who was signed in and active can keep working when a live server can't be reached.
    public static let offlineGrace: TimeInterval = 14 * 24 * 60 * 60

    /// Decides whether the app may be used right now. The same rules as the office programs:
    ///  - no server address: always open;
    ///  - the server says it isn't live yet: open, signing in is optional;
    ///  - the server is live: only an active, signed-in account gets in;
    ///  - live but unreachable: a sign-in that was good within 14 days keeps working.
    public static func decide(_ input: GateInput) -> GateState {
        if !input.hasServer { return .open }
        if !input.reached {
            if !input.lastKnownLive { return .open }
            var recent = false
            if input.signedIn, input.account?.isActive == true, let checked = input.checkedAt {
                recent = input.now.timeIntervalSince(checked) <= offlineGrace
            }
            return recent ? .open : .serverDown
        }
        if !input.live { return .open }
        guard input.signedIn, let account = input.account else { return .signInNeeded }
        if account.isWaiting { return .waiting }
        return account.isActive ? .open : .signInNeeded
    }
}
