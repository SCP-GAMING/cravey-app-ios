import XCTest
@testable import CraveyCore

/// The sample sheet here uses a made-up customer and home.
final class ServiceSummaryTests: XCTestCase {
    private let listSheet = """
    Work Order Summary
    Work Order #: 1059
    Client / Property: Holt | Hilltop Homes (Model # 16763N-BRAVO)
    Date / Time: [Date] | [Start Time – End Time]
    Technician: Sam
    Status: Completed
    Issue Reported
    Airflow balancing and CFM measurement/verification for manufactured home HVAC system
    (Overhead Grad Flex for Ext Package Unit, 3-ton cooling / 12.0 kW electric heat).
    Work Performed
    Performed room-by-room airflow (CFM) measurements across supply registers and
    compared against Manual J / design engineering targets (Design Total: 1,217 CFM;
    Cooling Target: 1,203 CFM).
    Recorded actual measured airflow readings per room:
    Living Room / Dining Room: 256 – 270 CFM (Design: 296 / Cooling: 305)
    Master Bedroom (Bedroom #1): 180 CFM (Design: 202 / Cooling: 213)
    Bedroom #2: 111 CFM (Design: 108 / Cooling: 116)
    Bedroom #3: 88 CFM (Design: 141 / Cooling: 141)
    Kitchen: 93 CFM (Design: 102 / Cooling: 110)
    Bath #1: 80 CFM (Design: 109 / Cooling: 93)
    Bath #2: 124 CFM (Design: 101 / Cooling: 117)
    Utility: 57 CFM (Design: 95 / Cooling: 107)
    Verified total measured supply airflow at ~989 – 1,003 CFM across measured registers
    (Note: Hall register [Design: 63 CFM] not listed in handwritten notes).
    Materials & Equipment Used
    Digital Airflow Capture Hood / Anemometer
    [List any dampers adjusted or materials used]
    Findings & Recommendations
    Condition Found: Overall measured register airflow (~989–1,003 CFM) is slightly
    below the 1,203 CFM cooling design target.
    Next Steps / Follow-Up: Monitor airflow in Bedroom #3 and Utility; adjust branch
    dampers if additional airflow is needed.
    Sign-Off
    Technician Signature: ______________________ Date: __________
    Client Signature: __________________________ Date: __________
    """.components(separatedBy: "\n")

    private let rooms = [
        SummaryRoom(room: "Living Room / Dining Room", measured: "256 – 270", design: "296", cooling: "305"),
        SummaryRoom(room: "Master Bedroom (Bedroom #1)", measured: "180", design: "202", cooling: "213"),
        SummaryRoom(room: "Bedroom #2", measured: "111", design: "108", cooling: "116"),
        SummaryRoom(room: "Bedroom #3", measured: "88", design: "141", cooling: "141"),
        SummaryRoom(room: "Kitchen", measured: "93", design: "102", cooling: "110"),
        SummaryRoom(room: "Bath #1", measured: "80", design: "109", cooling: "93"),
        SummaryRoom(room: "Bath #2", measured: "124", design: "101", cooling: "117"),
        SummaryRoom(room: "Utility", measured: "57", design: "95", cooling: "107"),
    ]

    func testAddsUpTheMeasuredAirflowCountingBothEndsOfARange() {
        XCTAssertEqual(SummaryTotals.measuredTotal(rooms), "989 – 1,003 CFM")
        XCTAssertEqual(SummaryTotals.measuredTotal(Array(rooms[1...2])), "291 CFM")
        XCTAssertEqual(SummaryTotals.measuredTotal([SummaryRoom(room: "Hall", measured: "n/a")]), "")
        XCTAssertEqual(SummaryTotals.measuredTotal([]), "")
    }

    func testABareNumberPrintsWithCfm() {
        XCTAssertEqual(SummaryTotals.measuredCell("111"), "111 CFM")
        XCTAssertEqual(SummaryTotals.measuredCell("256 – 270"), "256 – 270 CFM")
        XCTAssertEqual(SummaryTotals.measuredCell("111 CFM"), "111 CFM")
        XCTAssertEqual(SummaryTotals.measuredCell("blocked"), "blocked")
        XCTAssertEqual(SummaryTotals.measuredCell("  "), "")
    }

    func testASpokenRoomLandsInTheFourBoxes() {
        XCTAssertEqual(
            SummarySpeech.parseRoom("bedroom 2 measured 111 design 108 cooling 116"),
            SummaryRoom(room: "Bedroom 2", measured: "111", design: "108", cooling: "116")
        )
        XCTAssertEqual(
            SummarySpeech.parseRoom("living room measured 256 to 270 design 296 cooling 305"),
            SummaryRoom(room: "Living room", measured: "256 – 270", design: "296", cooling: "305")
        )
        XCTAssertEqual(
            SummarySpeech.parseRoom("Kitchen, cooling 110 measured 93"),
            SummaryRoom(room: "Kitchen", measured: "93", design: "", cooling: "110")
        )
        XCTAssertEqual(
            SummarySpeech.parseRoom("bath 1 80 109 93"),
            SummaryRoom(room: "Bath 1", measured: "80", design: "109", cooling: "93")
        )
        XCTAssertEqual(SummarySpeech.parseRoom("master bedroom"), SummaryRoom(room: "Master bedroom"))
        XCTAssertEqual(SummarySpeech.parseRoom("  "), SummaryRoom())
    }

    func testReadsTheListStyleSheet() {
        let found = SummaryScan.parse(listSheet)
        XCTAssertEqual(found.customer, "Holt")
        let summary = found.summary
        XCTAssertEqual(summary.propertyModel, "Hilltop Homes (Model # 16763N-BRAVO)")
        XCTAssertEqual(summary.dateTime, "")
        XCTAssertEqual(summary.designTotal, "1,217")
        XCTAssertEqual(summary.coolingTarget, "1,203")
        XCTAssertEqual(summary.rooms, rooms)
        XCTAssertTrue(summary.issue.hasPrefix("Airflow balancing and CFM"))
        XCTAssertTrue(summary.issue.hasSuffix("12.0 kW electric heat)."))
        XCTAssertTrue(summary.workPerformed.hasPrefix("Performed room-by-room airflow"))
        XCTAssertTrue(summary.workPerformed.hasSuffix("Cooling Target: 1,203 CFM)."))
        XCTAssertEqual(summary.totalNote, "Hall register [Design: 63 CFM] not listed in handwritten notes")
        XCTAssertEqual(summary.materials, "Digital Airflow Capture Hood / Anemometer")
        XCTAssertTrue(summary.conditionFound.hasPrefix("Overall measured register airflow"))
        XCTAssertTrue(summary.nextSteps.hasPrefix("Monitor airflow in Bedroom #3"))
        XCTAssertTrue(summary.nextSteps.hasSuffix("is needed."))
    }

    func testReadsThisAppsOwnPrintedSummary() {
        let page = """
        SERVICE SUMMARY WORK ORDER 1059
        Customer Holt
        Address 321 Juniper Lane
        JOB DETAILS
        Property / model Hilltop Homes (Model # 16763N-BRAVO)
        Date / time November 3, 2026
        Status Completed
        ISSUE REPORTED
        Airflow balancing for the HVAC system.
        WORK PERFORMED
        Measured every supply register. Design total: 1,217 CFM. Cooling target: 1,203 CFM.
        ROOM MEASURED DESIGN COOLING
        Living Room / Dining Room 256 – 270 CFM 296 305
        Bedroom #2 111 CFM 108 116
        The Cravey App Page 1 of 2
        MATERIALS & EQUIPMENT USED
        Capture hood
        Foil tape
        FINDINGS & RECOMMENDATIONS
        CONDITION FOUND
        Bedroom #3 is reading low.
        NEXT STEPS / FOLLOW-UP
        Check the flex duct.
        SIGN-OFF
        Technician signature
        """.components(separatedBy: "\n")
        let found = SummaryScan.parse(page)
        XCTAssertEqual(found.customer, "Holt")
        XCTAssertEqual(found.summary.propertyModel, "Hilltop Homes (Model # 16763N-BRAVO)")
        XCTAssertEqual(found.summary.dateTime, "November 3, 2026")
        XCTAssertEqual(found.summary.issue, "Airflow balancing for the HVAC system.")
        XCTAssertEqual(found.summary.rooms, [rooms[0], rooms[2]])
        XCTAssertEqual(found.summary.designTotal, "1,217")
        XCTAssertEqual(found.summary.materials, "Capture hood\nFoil tape")
        XCTAssertEqual(found.summary.conditionFound, "Bedroom #3 is reading low.")
        XCTAssertEqual(found.summary.nextSteps, "Check the flex duct.")
    }

    func testASmudgedRoomLineIsLeftOutNotGuessed() {
        let found = SummaryScan.parse([
            "Work Performed",
            "Bedroom #2: 111 CFM (Design: 108 / Cooling: 116)",
            "Bath #1: 80 CFM (Dasixn: 109 / Coolinx: 93)",
            "Rath #1: 20 CEM /Dasim: 100",
            "Utility; 57 CFM (Design; 95/Cooling; 107)",
        ])
        XCTAssertEqual(found.summary.rooms.map(\.room), ["Bedroom #2", "Bath #1", "Utility"])
        XCTAssertEqual(found.summary.rooms.last?.measured, "57")
    }

    func testAPageThatIsNotASummaryGivesNothing() {
        XCTAssertTrue(SummaryScan.parse(["Owner Information:", "Dana Holt", "321 A Juniper Lane", "Claxton, GA 30417"]).isEmpty)
        XCTAssertTrue(SummaryScan.parse([]).isEmpty)
    }

    func testScannedValuesFillBlanksAndNeverReplaceWhatWasTyped() {
        let current = ServiceSummary(
            issue: "Typed by the tech",
            rooms: [SummaryRoom(id: "a", room: "Kitchen", measured: "90"), SummaryRoom(id: "b")]
        )
        let scanned = SummaryScan.parse(listSheet).summary
        var next = 0
        let merged = SummaryScan.merge(current, scanned: scanned) {
            defer { next += 1 }
            return "new\(next)"
        }
        XCTAssertEqual(merged.summary.issue, "Typed by the tech")
        XCTAssertEqual(merged.summary.designTotal, "1,217")
        XCTAssertEqual(merged.rooms, 7)
        XCTAssertEqual(merged.summary.rooms.count, 8)
        XCTAssertEqual(merged.summary.rooms.first, SummaryRoom(id: "a", room: "Kitchen", measured: "90"))
        XCTAssertEqual(merged.summary.rooms[1].id, "new0")
        XCTAssertEqual(merged.boxes, 8)
        XCTAssertEqual(SummaryScan.filledMessage(boxes: 8, rooms: 7), "Filled in 8 boxes and 7 rooms. Check them over before saving.")

        let again = SummaryScan.merge(merged.summary, scanned: scanned) { "y" }
        XCTAssertEqual(again.summary, merged.summary)
        XCTAssertEqual(again.boxes, 0)
        XCTAssertEqual(again.rooms, 0)
    }

    func testTheSummaryTravelsInTheJobFileAndOldJobsStillOpen() throws {
        var draft = JobDraft(workOrder: "72123", folderName: "72123")
        draft.summary = ServiceSummary(propertyModel: "Hilltop Homes", rooms: [SummaryRoom(id: "r1", room: "Kitchen", measured: "93", design: "102", cooling: "110")])
        let data = try JSONEncoder().encode(draft)
        let back = try JSONDecoder().decode(JobDraft.self, from: data)
        XCTAssertEqual(back.summary, draft.summary)
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let saved = object?["summary"] as? [String: Any]
        XCTAssertEqual(saved?["propertyModel"] as? String, "Hilltop Homes")
        XCTAssertEqual((saved?["rooms"] as? [[String: Any]])?.first?["measured"] as? String, "93")

        let old = try JSONDecoder().decode(JobDraft.self, from: Data(#"{"workOrder":"1","folderName":"1"}"#.utf8))
        XCTAssertEqual(old.summary, ServiceSummary())
        let odd = try JSONDecoder().decode(JobDraft.self, from: Data(#"{"workOrder":"1","folderName":"1","summary":"oops"}"#.utf8))
        XCTAssertEqual(odd.summary, ServiceSummary())
        XCTAssertEqual(summaryProgress(draft.summary), "1 room listed.")
        XCTAssertEqual(summaryProgress(ServiceSummary()), "Not started.")
    }
}
