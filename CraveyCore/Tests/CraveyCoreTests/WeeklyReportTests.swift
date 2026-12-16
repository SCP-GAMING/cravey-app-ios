import XCTest
@testable import CraveyCore

final class WeeklyReportTests: XCTestCase {
    private let sunday = parseISODay("2026-12-13")!

    func testRangeAndFileName() {
        XCTAssertEqual(reportRangeLabel(sunday), "Dec 14 \u{2013} Dec 18, 2026")
        XCTAssertEqual(reportFileName(sunday), "Weekly Report Dec 14 - Dec 18 2026.pdf")
        let crossing = parseISODay("2026-12-27")!
        XCTAssertEqual(reportRangeLabel(crossing), "Dec 28, 2026 \u{2013} Jan 1, 2027")
        XCTAssertEqual(reportFileName(crossing), "Weekly Report Dec 28 2026 - Jan 1 2027.pdf")
    }

    func testDayLabels() {
        XCTAssertEqual(reportDaysLabel([]), "Day not set")
        XCTAssertEqual(reportDaysLabel(["TUE", "MON"]), "Mon, Tue")
        XCTAssertEqual(reportDaysLabel(["WED", "MON", "TUE", "FRI"]), "Mon \u{2013} Wed, Fri")
        XCTAssertEqual(reportDaysLabel(["MON", "TUE", "WED"], long: true), "Monday \u{2013} Wednesday")
        XCTAssertEqual(reportDayDates(sunday, ["WED", "MON"]), "Dec 14, Dec 16")
    }

    func testAddingAndOrder() {
        let report = WeeklyReportFile(weekStart: "2026-12-13")
        let wednesday = report.adding("72123", today: parseISODay("2026-12-16")!, lat: nil, lng: nil)
        XCTAssertEqual(wednesday.jobs.first?.days, ["WED"])
        let saturday = report.adding("72123", today: parseISODay("2026-12-19")!, lat: nil, lng: nil)
        XCTAssertEqual(saturday.jobs.first?.days, [])
        XCTAssertEqual(wednesday.adding("72123", today: Date(), lat: nil, lng: nil).jobs.count, 1)
        let mixed = WeeklyReportFile(weekStart: "2026-12-13", jobs: [
            WeeklyReportJob(workOrder: "A", days: ["THU"]),
            WeeklyReportJob(workOrder: "B"),
            WeeklyReportJob(workOrder: "C", days: ["TUE", "WED"]),
        ])
        XCTAssertEqual(mixed.ordered().map(\.workOrder), ["C", "A", "B"])
        XCTAssertEqual(mixed.withDays("A", ["FRI", "MON", "MON"]).jobs.first?.days, ["MON", "FRI"])
        XCTAssertEqual(mixed.removing("B").jobs.map(\.workOrder), ["A", "C"])
    }

    func testReadsAndroidFile() throws {
        let json = #"{"version":1,"weekStart":"2026-12-13","jobs":[{"workOrder":"72123","days":["MON"],"lat":30.1,"lng":-90.2}],"notes":"Hi"}"#
        let file = try JSONDecoder().decode(WeeklyReportFile.self, from: Data(json.utf8))
        XCTAssertEqual(file.jobs.first?.lat, 30.1)
        XCTAssertEqual(file.notes, "Hi")
    }

    func testReceiptsAndTechs() {
        XCTAssertTrue(receiptInWeek(date: "2026-12-18", saved: Date.distantPast, weekStart: sunday))
        XCTAssertFalse(receiptInWeek(date: "2026-12-20", saved: Date.distantPast, weekStart: sunday))
        XCTAssertTrue(receiptInWeek(date: "", saved: parseISODay("2026-12-15")!, weekStart: sunday))
        XCTAssertNil(reportTechnicians([" ", ""]))
        XCTAssertEqual(reportTechnicians(["Sam", "Lee", "sam"]), "Techs: Sam, Lee")
    }

    func testOnlyCheckedWorkIsListed() {
        let items = [ReportWorkItem(key: "a", text: "Leak"), ReportWorkItem(key: "#1", text: "Door"), ReportWorkItem(key: "c", text: "Vent")]
        XCTAssertEqual(chosenWork(items, done: []), items)
        XCTAssertEqual(chosenWork(items, done: ["a", "c"]).map(\.text), ["Leak", "Vent"])
        XCTAssertEqual(chosenWork(items, done: ["gone"]), items)
        XCTAssertEqual(reportWorkKey(" ", 2), "#2")
        let report = WeeklyReportFile(jobs: [WeeklyReportJob(workOrder: "A")]).withDone("A", ["a", "a"])
        XCTAssertEqual(report.jobs.first?.done, ["a"])
    }
}
