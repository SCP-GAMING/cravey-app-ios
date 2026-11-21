import XCTest
@testable import CraveyCore

final class ServerAccountTests: XCTestCase {
    private let active = ServerAccount(id: "id1", name: "Tom Tech", email: "tom@example.com", status: "active", role: "member", side: "home")
    private var waiting: ServerAccount {
        var copy = active
        copy.status = "pending"
        return copy
    }
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let day: TimeInterval = 24 * 60 * 60

    private func input(
        hasServer: Bool = true, reached: Bool = true, live: Bool = true, lastKnownLive: Bool = true,
        signedIn: Bool = true, account: ServerAccount?, daysLater: Double = 0
    ) -> GateInput {
        GateInput(hasServer: hasServer, reached: reached, live: live, lastKnownLive: lastKnownLive, signedIn: signedIn,
                  account: account, checkedAt: start, now: start.addingTimeInterval(daysLater * day))
    }

    func testWithNoServerAddressNothingIsAsked() {
        XCTAssertEqual(SignInGate.decide(input(hasServer: false, signedIn: false, account: nil)), .open)
    }

    func testBeforeTheServerIsLiveTheAppOpensWithoutASignIn() {
        XCTAssertEqual(SignInGate.decide(input(live: false, signedIn: false, account: nil)), .open)
    }

    func testOnceLiveOnlyAnActiveSignedInAccountGetsIn() {
        XCTAssertEqual(SignInGate.decide(input(signedIn: false, account: nil)), .signInNeeded)
        XCTAssertEqual(SignInGate.decide(input(account: waiting)), .waiting)
        XCTAssertEqual(SignInGate.decide(input(account: active)), .open)
        var blocked = active
        blocked.status = "blocked"
        XCTAssertEqual(SignInGate.decide(input(account: blocked)), .signInNeeded)
    }

    func testWhenALiveServerIsDownARecentSignInKeepsWorkingAndNothingElseDoes() {
        XCTAssertEqual(SignInGate.decide(input(reached: false, account: active, daysLater: 3)), .open)
        XCTAssertEqual(SignInGate.decide(input(reached: false, account: active, daysLater: 30)), .serverDown)
        XCTAssertEqual(SignInGate.decide(input(reached: false, signedIn: false, account: nil)), .serverDown)
        XCTAssertEqual(SignInGate.decide(input(reached: false, account: waiting)), .serverDown)
        // A server that was never live locks nobody out when it can't be reached.
        XCTAssertEqual(SignInGate.decide(input(reached: false, lastKnownLive: false, signedIn: false, account: nil)), .open)
    }

    func testAddressesAreTidiedAndPlainHttpStaysInsideTheOffice() {
        XCTAssertEqual(ServerAddress.normalize(" 192.168.1.50:5080/ "), "http://192.168.1.50:5080")
        XCTAssertEqual(ServerAddress.normalize("cravey-nas:5080"), "http://cravey-nas:5080")
        XCTAssertEqual(ServerAddress.normalize("cravey.example.com"), "https://cravey.example.com")
        XCTAssertEqual(ServerAddress.normalize("https://cravey.example.com/"), "https://cravey.example.com")
        XCTAssertEqual(ServerAddress.normalize("   "), "")
        XCTAssertEqual(ServerAddress.normalize("not an address"), "")

        XCTAssertTrue(ServerAddress.isSafeToUse("http://192.168.1.50:5080"))
        XCTAssertTrue(ServerAddress.isSafeToUse("https://cravey.example.com"))
        XCTAssertFalse(ServerAddress.isSafeToUse("http://cravey.example.com"))
        XCTAssertFalse(ServerAddress.isSafeToUse("http://8.8.8.8:5080"))
        XCTAssertTrue(ServerAddress.isPrivateHost("172.20.1.4"))
        XCTAssertFalse(ServerAddress.isPrivateHost("172.40.1.4"))
    }

    func testTheServersAnswersAreRead() throws {
        let decoder = JSONDecoder()
        let status = try decoder.decode(ServerStatusInfo.self, from: Data(#"{"name":"Cravey Server","version":"1.5.0","live":true,"setupNeeded":false}"#.utf8))
        XCTAssertTrue(status.live)
        // Some other web page answering on that address is not a Cravey Server.
        XCTAssertNil(try? decoder.decode(ServerStatusInfo.self, from: Data(#"{"hello":"world"}"#.utf8)))

        let signIn = try decoder.decode(SignInAnswer.self, from: Data(
            #"{"token":"abc123","account":{"id":"id1","name":"Tom Tech","email":"tom@example.com","status":"pending","role":"member","side":"home","can":[],"history":[]},"status":"pending","problem":""}"#.utf8))
        XCTAssertEqual(signIn.token, "abc123")
        XCTAssertEqual(signIn.account?.name, "Tom Tech")
        XCTAssertEqual(signIn.account?.isWaiting, true)

        let no = try decoder.decode(ServerAnswer.self, from: Data(#"{"ok":false,"problem":"This account is blocked. Talk to the office.","text":"blocked"}"#.utf8))
        XCTAssertEqual(no.problem, "This account is blocked. Talk to the office.")
        XCTAssertEqual(no.text, "blocked")

        let inbox = try decoder.decode([ReceivedWorkOrder].self, from: Data(
            #"[{"id":"w1","jobNumber":"72123","title":"Pat Lee","note":"","fromId":"x","fromName":"Jerry Boss","fromSide":"home","sentAt":"2026-11-20T12:00:00+00:00","fileName":"72123.zip","size":2048,"toOffice":false,"toNames":["Tom Tech"],"received":false}]"#.utf8))
        XCTAssertEqual(inbox.count, 1)
        XCTAssertEqual(inbox[0].jobNumber, "72123")
        XCTAssertTrue(inbox[0].isJobZip)

        let stored = try JSONEncoder().encode(active)
        XCTAssertEqual(try decoder.decode(ServerAccount.self, from: stored), active)
    }
}
