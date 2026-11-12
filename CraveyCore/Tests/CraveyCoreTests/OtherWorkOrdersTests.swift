import XCTest
@testable import CraveyCore

/// Every name, address, and number here is made up.
final class OtherWorkOrdersTests: XCTestCase {
    private let franklinRows = [
        "FRANKLIN HOMES",
        "Authorization",
        "Service Tech: VIN Number: ALFHJ-405-18448-ABC",
        "Work Order #: 210900 Retail Customer: HOLT, Dana",
        "Date of Mfg Shipment: 10/23/2025 12:00:00 AM Physical Address: 321 Juniper Church Rd",
        "Date of Retail Sale: 11/19/2025 12:00:00 AM Physical City, State, Zip: Claxton, GA 30417",
        "Retailer: Hilltop Home Center, Inc. - Cell Phone: 229-555-0142",
        "Statesboro",
        "Ship To Street: 9627 US-301 Home Phone:",
        "Ship To City, State, Zip: Statesboro, GA 30458",
        "Main Phone:",
        "Service Items Requested",
        "Issue Number: 947373",
        "Issue Description: repair broken shower tiles and grout where needed",
        "Retail Customer Initial:",
    ]

    private let claytonRows = [
        "WO-02612470 / Asset:SOU020813ALAB",
        "Work Order Information",
        "Home Building Facility: 944 | CLAYTON ADDISON Home Center: 149797 | HILLTOP HOME CENTER, LLC Manufactured Date: 02/03/26",
        "Case #: 03185477 Sold Date: 3/17/2026",
        "Case Type: HBF Service Home Center Address: 3107 N ST E; VIDALIA, GA 30474 Performed Date:",
        "Model Number: 44BOU28724BH26 Created Date: 10/23/26 10:10 AM",
        "Serial Number: SOU020813ALAB Home Center Phone Number: (229) 555-0199 SLA Start Date:",
        "Subject: FACTORY SERVICE- SAM REED Print Date: 10/23/26 10:10 AM",
        "Service Contact Information",
        "Account Name: Dana Holt Service Contact Number:",
        "Current Address: 321 Juniper Road; Alamo, GA 30411 Account Contact Number (H): 2295550111",
        "Service Contact: Dana Holt Account Contact Number (C): 2295550142",
        "Work Order Line Items",
        "1 MASTER SHOWER HAS CRACKED TILE DAMAGED IN TRANSIT X 160-Primary Bath 0.00",
    ]

    func testReadsAFranklinAuthorizationPage() {
        XCTAssertEqual(
            OtherWorkOrders.parse(franklinRows),
            ScannedCustomer(name: "Dana Holt", address: "321 Juniper Church Rd", cityState: "Claxton, GA", phone: "229-555-0142", workOrder: "18448")
        )
    }

    func testFranklinUsesTheHomePhoneOnlyWhenThereIsNoCell() {
        let noCell = franklinRows.map { row -> String in
            if row.hasPrefix("Retailer:") { return "Retailer: Hilltop Home Center, Inc. - Cell Phone:" }
            if row.hasPrefix("Ship To Street:") { return "Ship To Street: 9627 US-301 Home Phone: (229) 555-0177" }
            return row
        }
        XCTAssertEqual(OtherWorkOrders.parse(noCell)?.phone, "(229) 555-0177")
        let both = franklinRows.map { $0.hasPrefix("Ship To Street:") ? "Ship To Street: 9627 US-301 Home Phone: 229-555-0177" : $0 }
        XCTAssertEqual(OtherWorkOrders.parse(both)?.phone, "229-555-0142")
    }

    func testFranklinStillReadsWhenThePhoneDropsTheColons() {
        let found = OtherWorkOrders.parse([
            "Service Tech VIN Number ALFHJ-405-18448-ABC",
            "Work Order # 210900 Retail Customer HOLT, Dana",
            "Physical Address 321 Juniper Church Rd",
            "Physical City, State, Zip Claxton, GA 30417",
            "Cell Phone 229-555-0142",
        ])
        XCTAssertEqual(found?.name, "Dana Holt")
        XCTAssertEqual(found?.address, "321 Juniper Church Rd")
        XCTAssertEqual(found?.cityState, "Claxton, GA")
        XCTAssertEqual(found?.workOrder, "18448")
    }

    func testAFranklinCustomerSectionAloneHasNoJobNumber() {
        let found = OtherWorkOrders.parse(franklinRows.filter { !$0.contains("VIN Number") })
        XCTAssertEqual(found?.workOrder, "")
        XCTAssertEqual(found?.name, "Dana Holt")
    }

    func testReadsAClaytonWorkOrder() {
        XCTAssertEqual(
            OtherWorkOrders.parse(claytonRows),
            ScannedCustomer(name: "Dana Holt", address: "321 Juniper Road", cityState: "Alamo, GA", phone: "229-555-0142", workOrder: "20813")
        )
    }

    func testClaytonGoesByTheServiceContactWhenItDiffersFromTheAccount() {
        let rows = claytonRows.map { row -> String in
            if row.hasPrefix("Service Contact:") { return "Service Contact: Robin Vale Account Contact Number (C): 2295550142" }
            if row.hasPrefix("Account Name:") { return "Account Name: Dana Holt Service Contact Number: 229-555-0188" }
            return row
        }
        XCTAssertEqual(OtherWorkOrders.parse(rows)?.name, "Robin Vale")
        XCTAssertEqual(OtherWorkOrders.parse(rows)?.phone, "229-555-0188")
    }

    func testClaytonFallsBackToTheAccountNameAndTheHomeNumber() {
        let rows = claytonRows.map { $0.hasPrefix("Service Contact:") ? "Service Contact: Account Contact Number (C):" : $0 }
        XCTAssertEqual(OtherWorkOrders.parse(rows)?.name, "Dana Holt")
        XCTAssertEqual(OtherWorkOrders.parse(rows)?.phone, "229-555-0111")
    }

    func testClaytonNeverTakesTheHomeCenterAndUsesTheAssetLineAsABackup() {
        let found = OtherWorkOrders.parse(claytonRows)
        XCTAssertFalse(found?.address.uppercased().contains("VIDALIA") ?? true)
        XCTAssertFalse(found?.phone.contains("0199") ?? true)
        XCTAssertEqual(OtherWorkOrders.parse(claytonRows.filter { !$0.hasPrefix("Serial Number:") })?.workOrder, "20813")
    }

    func testTheJobNumberIsTheLastFiveDigitsOfTheLastRun() {
        XCTAssertEqual(OtherWorkOrders.lastFiveDigits("SOU020813ALAB"), "20813")
        XCTAssertEqual(OtherWorkOrders.lastFiveDigits("SOU123456ALAB"), "23456")
        XCTAssertEqual(OtherWorkOrders.lastFiveDigits("ALFHJ-405-18448-ABC"), "18448")
        XCTAssertEqual(OtherWorkOrders.lastFiveDigits("ABC4321X"), "4321")
        XCTAssertEqual(OtherWorkOrders.lastFiveDigits("ABC12"), "")
        XCTAssertEqual(OtherWorkOrders.lastFiveDigits(""), "")
    }

    func testANamePrintedLastNameFirstIsTurnedAround() {
        XCTAssertEqual(OtherWorkOrders.firstNameFirst("HOLT, Dana"), "Dana Holt")
        XCTAssertEqual(OtherWorkOrders.firstNameFirst("Dana Holt"), "Dana Holt")
        XCTAssertEqual(OtherWorkOrders.firstNameFirst("HOLT, DANA LEE"), "Dana Lee Holt")
        XCTAssertEqual(OtherWorkOrders.firstNameFirst(""), "")
    }

    func testTheClaytonAddressSplitsAtTheSemicolonOrTheTown() {
        for printed in ["321 Juniper Road; Alamo, GA 30411", "321 Juniper Road: Alamo, GA 30411", "321 Juniper Road, Alamo, GA 30411"] {
            let split = OtherWorkOrders.splitStreetAndTown(printed)
            XCTAssertEqual(split.street, "321 Juniper Road", printed)
            XCTAssertEqual(split.town, "Alamo, GA 30411", printed)
        }
        XCTAssertEqual(OtherWorkOrders.splitStreetAndTown("321 Juniper Road").street, "321 Juniper Road")
        XCTAssertEqual(OtherWorkOrders.splitStreetAndTown("321 Juniper Road").town, "")
    }

    func testACavcoPageOrAPlainNoteIsLeftToTheOtherReader() {
        XCTAssertNil(OtherWorkOrders.parse(["Owner Information:", "Dana Holt", "321 A Juniper Lane", "Claxton, GA 30417", "Phone(H): 229-555-0142"]))
        XCTAssertNil(OtherWorkOrders.parse(["Dana Holt", "321 A Juniper Lane", "Claxton, GA 30417"]))
    }

    func testFranklinFillsInFromThePagesShapeWhenLabelsAreMissed() {
        let rows = [
            "FRANKLIN HOMES",
            "Authorization",
            "Service Tech: ALFHJ-405-18448-ABC",
            "Work Order #: 210900 HOLT, Dana",
            "Date of Mfg Shipment: 10/23/2025 12:00:00 AM 321 Juniper Church Rd",
            "11/19/2025 12:00:00 AM = Claxton, GA 30417",
            "Retailer: Hilltop Home Center, Inc. - Cell Phone:",
            "229-555-0142",
            "Statesboro",
            "Ship To Street: 9627 US-301",
            "Ship To City, State, Zip: Statesboro, GA 30458",
        ]
        XCTAssertEqual(
            OtherWorkOrders.parse(rows),
            ScannedCustomer(name: "Dana Holt", address: "321 Juniper Church Rd", cityState: "Claxton, GA", phone: "229-555-0142", workOrder: "18448")
        )
    }

    func testABlankFranklinPhoneBoxNeverBorrowsTheRowBelow() {
        let rows = franklinRows.map { $0.hasPrefix("Retailer:") ? "Retailer: Hilltop Home Center, Inc. - Cell Phone:" : $0 }
        XCTAssertEqual(OtherWorkOrders.parse(rows)?.phone, "")
    }

    func testClaytonStillReadsWhenLabelsAreCutShortOrMisread() {
        let rows = [
            "WO-02612470 / Asset:SOU020813ALAB",
            "Case Type: HBF Service Home Center Address: 3107 N ST E; VIDALIA, GA 30474 Performed Date:",
            "Serial Number: $00020813ALAB Home Center Phone (229) 555-0199 SLA Start Date:",
            "Number:",
            "Account Name: Sam Reed Service Contact Number:",
            "Current 321 Juniper Road; Alamo, GA 30411 Account Contact Number (H): 2295550111",
            "Service Conta Dana Holt Account Contact Number (C): 2295550142",
        ]
        XCTAssertEqual(
            OtherWorkOrders.parse(rows),
            ScannedCustomer(name: "Dana Holt", address: "321 Juniper Road", cityState: "Alamo, GA", phone: "229-555-0142", workOrder: "20813")
        )
        let noLabel = rows.map { $0.replacingOccurrences(of: "Current 321", with: "321") }
        XCTAssertEqual(OtherWorkOrders.parse(noLabel)?.address, "321 Juniper Road")
        XCTAssertEqual(OtherWorkOrders.parse(noLabel)?.cityState, "Alamo, GA")
    }

    private func claytonWithSerial(_ box: String, asset: String = "SOU020813ALAB") -> [String] {
        claytonRows.map { row -> String in
            if row.hasPrefix("WO-") { return "WO-02612470 / Asset:\(asset)" }
            if row.hasPrefix("Serial Number:") { return "Serial Number: \(box) Home Center Phone Number: (229) 555-0199 SLA Start Date:" }
            return row
        }
    }

    func testAMisreadSerialBoxIsCorrectedFromTheAssetCopy() {
        for box in ["SOU02081BALAB", "SOU02081 3ALAB", "SOU02081", "SOUO20813ALAB"] {
            XCTAssertEqual(OtherWorkOrders.parse(claytonWithSerial(box))?.workOrder, "20813", box)
        }
    }

    func testASplitOrMisreadAssetCopyDoesNotSpoilAGoodSerialBox() {
        XCTAssertEqual(OtherWorkOrders.parse(claytonWithSerial("SOU020813ALAB", asset: "SOU02081 3ALAB"))?.workOrder, "20813")
        XCTAssertEqual(OtherWorkOrders.parse(claytonWithSerial("SOU020813ALAB", asset: "S0U02O8I3ALAB"))?.workOrder, "20813")
    }

    func testASplitSerialIsJoinedWhenItIsTheOnlyCopy() {
        let rows = claytonWithSerial("SOU02081 3ALAB").filter { !$0.hasPrefix("WO-") }
        XCTAssertEqual(OtherWorkOrders.parse(rows)?.workOrder, "20813")
    }

    func testWhenNoCopyHasTheFullShapeTheLongerRunOfDigitsWins() {
        XCTAssertEqual(OtherWorkOrders.parse(claytonWithSerial("SOU02081BALAB", asset: "5OU020813ALA8"))?.workOrder, "20813")
    }

    func testTheModelNumberIsNeverTakenForTheSerial() {
        let rows = claytonRows.filter { !$0.hasPrefix("WO-") && !$0.hasPrefix("Serial Number:") }
        XCTAssertEqual(OtherWorkOrders.parse(rows)?.workOrder, "")
    }

    private func line(_ text: String, _ left: Int, _ top: Int) -> OcrLine {
        OcrLine(text: text, left: left, top: top, right: left + text.count * 6, bottom: top + 12)
    }

    private func claytonPage() -> [OcrLine] {
        [
            line("WO-02612470 / Asset:SOU020813ALAB", 10, 10),
            line("Serial Number:", 20, 120), line("SOU020813ALAB", 140, 120),
            line("Home Center Phone", 300, 114), line("Number:", 300, 128), line("(229) 555-0199", 430, 120),
            line("Service Contact Information", 10, 170),
            line("Account Name:", 20, 200), line("Dana Holt", 140, 200), line("Service Contact Number:", 480, 200),
            line("Current Address:", 20, 220), line("321 Juniper Road; Alamo, GA 30411", 140, 220),
            line("Account Contact Number (H):", 480, 220), line("2295550111", 700, 220),
            line("Service Contact:", 20, 240), line("Dana Holt", 140, 240),
            line("Account Contact Number (C):", 480, 240), line("2295550142", 700, 240),
        ]
    }

    private let claytonExpected = ScannedCustomer(
        name: "Dana Holt", address: "321 Juniper Road", cityState: "Alamo, GA", phone: "229-555-0142", workOrder: "20813"
    )

    func testAClaytonPageReadsFromThePiecesThePhoneFinds() {
        XCTAssertEqual(CustomerScan.parse(claytonPage()), claytonExpected)
    }

    func testAPagePhotographedOnItsSideStillReadsEitherWayRound() {
        let upward = claytonPage().map { OcrLine(text: $0.text, left: $0.top, top: 1000 - $0.right, right: $0.bottom, bottom: 1000 - $0.left) }
        XCTAssertEqual(CustomerScan.parse(upward), claytonExpected)
        let downward = claytonPage().map { OcrLine(text: $0.text, left: 1000 - $0.bottom, top: $0.left, right: 1000 - $0.top, bottom: $0.right) }
        XCTAssertEqual(CustomerScan.parse(downward), claytonExpected)
    }

    func testAFranklinPageReadsFromThePiecesThePhoneFinds() {
        let page = [
            line("Authorization", 300, 10),
            line("Service Tech:", 10, 40), line("VIN Number:", 400, 40), line("ALFHJ-405-18448-ABC", 600, 40),
            line("Work Order #:", 10, 60), line("210900", 250, 60), line("Retail Customer:", 400, 60), line("HOLT, Dana", 600, 60),
            line("Date of Mfg Shipment:", 10, 80), line("10/23/2025 12:00:00 AM", 220, 80),
            line("Physical Address:", 400, 80), line("321 Juniper Church Rd", 600, 80),
            line("Date of Retail Sale:", 10, 100), line("11/19/2025 12:00:00 AM", 220, 100),
            line("Physical City, State, Zip:", 400, 100), line("Claxton, GA 30417", 600, 100),
            line("Retailer:", 10, 127), line("Hilltop Home Center, Inc. -", 220, 120), line("Statesboro", 250, 134),
            line("Cell Phone:", 400, 127), line("229-555-0142", 600, 127),
            line("Ship To Street:", 10, 155), line("9627 US-301", 250, 155), line("Home Phone:", 400, 155),
            line("Ship To City, State, Zip:", 10, 175), line("Statesboro, GA 30458", 230, 175),
        ]
        XCTAssertEqual(
            CustomerScan.parse(page),
            ScannedCustomer(name: "Dana Holt", address: "321 Juniper Church Rd", cityState: "Claxton, GA", phone: "229-555-0142", workOrder: "18448")
        )
    }
}
