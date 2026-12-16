import XCTest
@testable import CraveyCore

final class TruckStatusTests: XCTestCase {
    func testCount() {
        XCTAssertTrue(stillOnTruck(status: JobStatuses.inProgress, onWeekReport: false))
        XCTAssertTrue(stillOnTruck(status: nil, onWeekReport: false))
        XCTAssertFalse(stillOnTruck(status: JobStatuses.completed, onWeekReport: false))
        XCTAssertFalse(stillOnTruck(status: JobStatuses.needsReturn, onWeekReport: true))
    }

    func testTexts() {
        XCTAssertEqual(checkInText(truck: "2", finishedToday: 2, left: 3), "Dispatch: Truck 2 finished 2 today, 3 stops left.")
        XCTAssertEqual(checkInText(truck: "", finishedToday: 1, left: 1), "Dispatch: Finished 1 today, 1 stop left.")
        XCTAssertEqual(triggerText(truck: "2", window: "Thu PM"), "Dispatch: Truck 2 \u{2014} 2-STOP TRIGGER \u{2014} READY TO PRE-STAGE. Return Thu PM.")
        let why = heavySummary(["Mold", "Active leak"], note: " under sink ")
        XCTAssertEqual(why, "active leak, mold, under sink")
        XCTAssertEqual(heavyText(truck: "Blue truck", workOrder: "72394", summary: why), "Dispatch: Blue truck HEAVY STOP on 72394 \u{2014} active leak, mold, under sink.")
    }

    func testDiary() {
        let today = parseISODay("2026-12-15")!
        let log = TruckLogFile(done: [TruckDone(workOrder: "OLD", date: "2026-09-01")])
            .marking("72394", today: today).marking("72394", today: today).marking("71788", today: today)
        XCTAssertEqual(log.finishedOn(today), ["72394", "71788"])
        var sent = log
        sent.triggerSent = true
        XCTAssertTrue(sent.afterCount(2).triggerSent)
        XCTAssertFalse(sent.afterCount(3).triggerSent)
    }

    func testReturnJobs() {
        XCTAssertEqual(nextReturnName("72394") { _ in false }, "Return1-72394")
        XCTAssertEqual(nextReturnName("72394") { $0 == "Return1-72394" }, "Return2-72394")
        XCTAssertEqual(nextReturnName("Return1-72394") { _ in false }, "Return2-72394")
        let source = JobDraft(workOrder: "72394", customerName: "Sam", problems: [
            ProblemEntry(id: "a", complaint: "Leak", done: true),
            ProblemEntry(id: "b", complaint: "Door"),
        ], status: JobStatuses.completed, heavyStop: "mold")
        let next = returnDraft(source, name: "Return1-72394")
        XCTAssertEqual(next.problems.map(\.complaint), ["Door"])
        XCTAssertEqual(next.returnOf, "72394")
        XCTAssertEqual(next.status, JobStatuses.inProgress)
        XCTAssertTrue(hasOpenWork(source))
        XCTAssertFalse(allWorkDone(source))
    }

    func testOldFilesStillOpen() throws {
        let json = #"{"workOrder":"1","problems":[{"id":"a","complaint":"x"}]}"#
        let draft = try JSONDecoder().decode(JobDraft.self, from: Data(json.utf8))
        XCTAssertEqual(draft.problems.first?.done, false)
        XCTAssertEqual(draft.heavyStop, "")
    }
}
