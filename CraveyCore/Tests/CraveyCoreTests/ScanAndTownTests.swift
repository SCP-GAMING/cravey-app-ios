import XCTest
@testable import CraveyCore

/// The same cases the Android app tests, so both phones read a work order the same way.
final class CustomerScanTests: XCTestCase {
    func testReadsTheMockWorkOrderOwnerBlock() {
        let found = CustomerScan.parseRows([
            "Dee Smith", "Owner Information:", "Jane Doe", "123 Main St", "Anytown, USA 12345",
            "Phone(H): 555-555-5555", "Phone(C):", "Phone(W):", "Email:",
        ])
        XCTAssertEqual(found.name, "Jane Doe")
        XCTAssertEqual(found.address, "123 Main St")
        XCTAssertEqual(found.cityState, "Anytown")
        XCTAssertEqual(found.phone, "555-555-5555")
    }

    func testCityStateZipBecomesCityCommaState() {
        let found = CustomerScan.parseRows(["Owner Information:", "Pat Lee", "88 Pine Rd", "Douglas, GA 31533", "Phone(H): (912) 555-0142"])
        XCTAssertEqual(found.address, "88 Pine Rd")
        XCTAssertEqual(found.cityState, "Douglas, GA")
        XCTAssertEqual(found.phone, "(912) 555-0142")
    }

    func testAStateWithoutACommaStillGetsOne() {
        XCTAssertEqual(CustomerScan.formatCityState("Douglas GA 31533"), "Douglas, GA")
        XCTAssertEqual(CustomerScan.formatCityState("Douglas, ga"), "Douglas, GA")
        XCTAssertEqual(CustomerScan.formatCityState("Fort Mill, SC 29708-1234"), "Fort Mill, SC")
        XCTAssertEqual(CustomerScan.formatCityState("Fort Mill"), "Fort Mill")
        XCTAssertEqual(CustomerScan.formatCityState("  "), "")
        // A period where the comma belongs, as printed on a real repair order.
        XCTAssertEqual(CustomerScan.formatCityState("Lake Park. GA 31636"), "Lake Park, GA")
    }

    func testASecondAddressRowStaysWithTheStreet() {
        let found = CustomerScan.parseRows(["Owner Information:", "Pat Lee", "88 Pine Rd", "Lot 12", "Douglas, GA 31533"])
        XCTAssertEqual(found.address, "88 Pine Rd, Lot 12")
        XCTAssertEqual(found.cityState, "Douglas, GA")
    }

    func testOneRowWithTheWholeAddressIsSplitAtTheTown() {
        let found = CustomerScan.parseRows(["Owner Information:", "Pat Lee", "88 Pine Rd, Douglas, GA 31533"])
        XCTAssertEqual(found.address, "88 Pine Rd")
        XCTAssertEqual(found.cityState, "Douglas, GA")
    }

    func testTheNameCanSitOnTheLabelRow() {
        let found = CustomerScan.parseRows(["Owner Information: Pat Lee", "88 Pine Rd", "Douglas, GA 31533"])
        XCTAssertEqual(found.name, "Pat Lee")
        XCTAssertEqual(found.address, "88 Pine Rd")
    }

    func testHomePhoneRules() {
        let blank = ["Owner Information:", "Pat Lee", "88 Pine Rd", "Douglas, GA", "Phone(H):", "Phone(C): 912-555-0100", "Email:"]
        XCTAssertEqual(CustomerScan.parseRows(blank).phone, "")
        let nextRow = ["Owner Information:", "Pat Lee", "88 Pine Rd", "Douglas, GA", "Phone(H):", "912-555-0142", "Phone(C):"]
        XCTAssertEqual(CustomerScan.parseRows(nextRow).phone, "912-555-0142")
    }

    func testAMisreadLabelStillCounts() {
        XCTAssertEqual(CustomerScan.parseRows(["Owner lnformation:", "Pat Lee", "88 Pine Rd", "Douglas, GA"]).name, "Pat Lee")
    }

    func testAPhotoWithoutTheOwnerBlockFindsNothingButAPhone() {
        let found = CustomerScan.parseRows(["Something else", "Phone(H): 912-555-0142"])
        XCTAssertEqual(found.name, "")
        XCTAssertEqual(found.address, "")
        XCTAssertEqual(found.cityState, "")
        XCTAssertEqual(found.phone, "912-555-0142")
        XCTAssertTrue(CustomerScan.parseRows(["nothing useful here"]).isEmpty)
    }

    func testReadsAHomeownerEmailPrintoutWithNoOwnerLabel() {
        let found = CustomerScan.parseRows([
            "CAUTION: This email originated fr", "This Message Is From an Exte", "This message came from outside you",
            "Dana Holt", "321 A Juniper Lane", "Lake Park, Ga 31636", "229-555-0142",
            "Was not enough hot water pip", "popoff pipe to reach side of ho", "Also the bathroom door in Mo",
        ])
        XCTAssertEqual(found.name, "Dana Holt")
        XCTAssertEqual(found.address, "321 A Juniper Lane")
        XCTAssertEqual(found.cityState, "Lake Park, GA")
        XCTAssertEqual(found.phone, "229-555-0142")
    }

    func testLoosePhotos() {
        let noName = CustomerScan.parseRows(["This message came from outside you", "88 Pine Rd", "Douglas, GA 31533", "Cell: (912) 555-0142"])
        XCTAssertEqual(noName.name, "")
        XCTAssertEqual(noName.address, "88 Pine Rd")
        XCTAssertEqual(noName.cityState, "Douglas, GA")
        XCTAssertEqual(noName.phone, "(912) 555-0142")

        let apartment = CustomerScan.parseRows(["Pat Lee", "88 Pine Rd", "Apt 3", "Douglas, GA 31533"])
        XCTAssertEqual(apartment.name, "Pat Lee")
        XCTAssertEqual(apartment.address, "88 Pine Rd, Apt 3")

        XCTAssertEqual(CustomerScan.parseRows(["88 Pine Rd", "Douglas, GA"]).cityState, "Douglas, GA")
        XCTAssertEqual(CustomerScan.parseRows(["Thanks, Hi", "Douglas, GA"]).cityState, "")
        XCTAssertEqual(CustomerScan.parseRows(["Hello, Zz 12345"]).cityState, "")

        XCTAssertEqual(CustomerScan.parseRows(["Please call before you arrive", "88 Pine Rd", "Douglas, GA 31533"]).name, "")
        XCTAssertEqual(CustomerScan.parseRows(["Pat Lee", "88 Pine Rd", "Douglas, GA 31533", "Phone(W): 912-555-0100"]).phone, "")
    }

    func testTheCavcoLayoutStillWinsWhenALooseAddressAlsoAppears() {
        let found = CustomerScan.parseRows([
            "Dana Holt", "321 A Juniper Lane", "Lake Park, Ga 31636",
            "Owner Information:", "Jane Doe", "123 Main St", "Anytown, USA 12345", "Phone(H): 555-555-5555",
        ])
        XCTAssertEqual(found.name, "Jane Doe")
        XCTAssertEqual(found.address, "123 Main St")
        XCTAssertEqual(found.phone, "555-555-5555")
    }

    func testPiecesOnTheSamePrintedRowAreJoinedLeftToRight() {
        let found = CustomerScan.parse([
            OcrLine(text: "555-555-5555", left: 580, top: 985, right: 900, bottom: 1030),
            OcrLine(text: "Phone(H):", left: 290, top: 980, right: 525, bottom: 1028),
            OcrLine(text: "Owner Information:", left: 290, top: 500, right: 735, bottom: 545),
            OcrLine(text: "Jane Doe", left: 288, top: 575, right: 500, bottom: 620),
            OcrLine(text: "123 Main St", left: 288, top: 730, right: 570, bottom: 775),
            OcrLine(text: "Anytown, USA 12345", left: 285, top: 815, right: 795, bottom: 860),
        ])
        XCTAssertEqual(found.name, "Jane Doe")
        XCTAssertEqual(found.address, "123 Main St")
        XCTAssertEqual(found.cityState, "Anytown")
        XCTAssertEqual(found.phone, "555-555-5555")
    }

    /// The top of a Cavco repair order, photographed whole: four columns side by side.
    private func repairOrderPage() -> [OcrLine] {
        func line(_ text: String, _ left: Int, _ top: Int, _ width: Int? = nil) -> OcrLine {
            OcrLine(text: text, left: left, top: top, right: left + (width ?? text.count * 6), bottom: top + 12)
        }
        return [
            line("Print Date 11/09/2026", 18, 26), line("RO-Repair Order", 337, 26), line("Page 1 of 2", 703, 26),
            line("Work Order Number: 2026-1234567-00", 37, 60), line("Entered By: Dee Smith", 445, 60),
            line("Work Order Date: 11/09/2026", 37, 81), line("Cont/Tech: Sam Arden", 445, 81),
            line("Serial #:", 445, 101), line("CAV260GA26-72123A", 539, 101),
            line("Make/Model: 260TS-The Summit-32764P", 445, 122),
            line("Mfg Date: 10/13/2026", 445, 143),
            line("Plant:", 28, 170), line("Dealer:", 250, 170), line("Ship To:", 428, 170),
            line("Owner Information:", 610, 170, 90),
            line("Cavco Manufacturing, LLC", 28, 186), line("HILLTOP HOMES, INC.", 250, 186),
            line("Hilltop Homes, Inc.", 428, 186), line("Dana Holt", 610, 186),
            line("Cavco Douglas", 28, 203), line("1200 MILL POND RD.", 250, 203),
            line("1200 Mill Pond Road SW", 428, 203, 130),
            line("1515 Kellogg Drive", 28, 219), line("DOUGLAS, GA 31533", 250, 219),
            line("Douglas, GA 31533", 428, 219), line("321 A Juniper Lane", 610, 217),
            line("Douglas,GA 31535", 28, 236), line("Lake Park. GA 31636", 610, 234),
            line("Phone: (800) 555-0100", 28, 253), line("Ph: 912-555-0110", 250, 253),
            line("Ph: 912-555-0110", 428, 253),
            line("Fax: (866) 555-0101", 28, 270), line("Fax: 912-555-0111", 250, 270),
            line("Fax: 912-555-0111", 428, 270), line("Phone(H): 229-555-0142", 613, 267),
            line("info@hilltophomes.example", 250, 287), line("office@hilltophomes.example", 428, 287),
            line("Phone(C):", 613, 284), line("Phone(W):", 613, 300), line("Email:", 613, 317),
            line("Responsibility Code", 645, 368), line("Production", 640, 386), line("Customer", 730, 386),
        ]
    }

    func testAWholeRepairOrderPageGivesTheJobNumberAndOnlyTheOwnersColumn() {
        let scanned = CustomerScan.parse(repairOrderPage())
        XCTAssertEqual(scanned.workOrder, "72123")
        XCTAssertEqual(scanned.name, "Dana Holt")
        XCTAssertEqual(scanned.address, "321 A Juniper Lane")
        XCTAssertEqual(scanned.cityState, "Lake Park, GA")
        XCTAssertEqual(scanned.phone, "229-555-0142")
    }

    func testATiltedPageStillKeepsToTheOwnersColumn() {
        // Each row lower on the page sits a little further left, as in a photo taken at a slant.
        let tilted = repairOrderPage().map { line -> OcrLine in
            var moved = line
            moved.left -= line.top / 8
            moved.right -= line.top / 8
            return moved
        }
        let scanned = CustomerScan.parse(tilted)
        XCTAssertEqual(scanned.name, "Dana Holt")
        XCTAssertEqual(scanned.address, "321 A Juniper Lane")
        XCTAssertEqual(scanned.cityState, "Lake Park, GA")
    }

    func testTheJobNumberIsTheEndOfTheSerialWithoutItsLetter() {
        XCTAssertEqual(CustomerScan.numberFromSerial("CAV260GA26-72123A"), "72123")
        XCTAssertEqual(CustomerScan.numberFromSerial("CAV260GA26-72123AB"), "72123")
        XCTAssertEqual(CustomerScan.numberFromSerial("CAV260GA26-72123"), "72123")
        XCTAssertEqual(CustomerScan.numberFromSerial("CAV260GA26 - 72123A"), "72123")
        XCTAssertEqual(CustomerScan.numberFromSerial("CAV260GA26"), "")
        XCTAssertEqual(CustomerScan.numberFromSerial("CAV260GA26-A"), "")
    }

    func testTheSerialIsFoundHoweverItsRowWasRead() {
        XCTAssertEqual(CustomerScan.serialWorkOrder(["Serial #: CAV260GA26-72123A"]), "72123")
        XCTAssertEqual(CustomerScan.serialWorkOrder(["Cont/Tech: Sam Arden", "Serial# CAV260GA26\u{2013}72123A Make"]), "72123")
        XCTAssertEqual(CustomerScan.serialWorkOrder(["Serial : CAV260GA26-72123A"]), "72123")
        // Label cut off, but the serial's shape is still there.
        XCTAssertEqual(CustomerScan.serialWorkOrder(["# CAV260GA26-72123A"]), "72123")
    }

    func testTheWorkOrderNumberLineIsNeverUsedAsTheJobNumber() {
        XCTAssertEqual(CustomerScan.serialWorkOrder(["Work Order Number: 2026-1234567-00", "Mfg Date: 10/13/2026"]), "")
        XCTAssertEqual(CustomerScan.serialWorkOrder(["Make/Model: 260TS-The Summit-32764P"]), "")
    }

    func testAPhotoOfOnlyTheOwnerSectionHasNoJobNumberAndStillReadsTheCustomer() {
        let scanned = CustomerScan.parse(repairOrderPage().filter { $0.left >= 600 && (160...330).contains($0.top) })
        XCTAssertEqual(scanned.workOrder, "")
        XCTAssertEqual(scanned.name, "Dana Holt")
        XCTAssertEqual(scanned.cityState, "Lake Park, GA")
    }
}

final class TownCheckTests: XCTestCase {
    private let street = "486 Sheppard Ave"
    private let town = "Claxton, GA"

    private func rate(_ street: String, _ town: String, _ place: String) -> TownMatch {
        TownCheck.rate(street: street, cityState: town, placeAddress: place)
    }

    func testTheSameStreetInAnotherTownIsElsewhere() {
        XCTAssertEqual(rate(street, town, "486 Sheppard Ave, Quitman, GA 31643, USA"), .elsewhere)
        XCTAssertEqual(rate(street, town, "486, Sheppard Avenue, Quitman, Brooks County, Georgia, 31643, United States"), .elsewhere)
        // The right town name in the wrong state is still the wrong town.
        XCTAssertEqual(rate(street, town, "486 Sheppard Ave, Claxton, TN 37716, USA"), .elsewhere)
    }

    func testTheRightTownAndHouseNumberIsExact() {
        XCTAssertEqual(rate(street, town, "486 Sheppard Ave, Claxton, GA 30417, USA"), .exact)
        XCTAssertEqual(rate(street, town, "486, Sheppard Avenue, Claxton, Evans County, Georgia, 30417, United States"), .exact)
        XCTAssertEqual(rate(street, "Claxton Ga", "486 Sheppard Ave, City of Claxton, GA 30417"), .exact)
        XCTAssertEqual(rate(street, "Claxton, Georgia", "486 Sheppard Ave, Claxton, GA 30417, USA"), .exact)
    }

    func testTheRightTownWithoutTheStreetIsTownOnly() {
        XCTAssertEqual(rate(street, town, "Claxton, GA, USA"), .townOnly)
        XCTAssertEqual(rate(street, town, "Oak St, Claxton, GA 30417, USA"), .townOnly)
    }

    func testTheRightStreetInTheRightTownWithoutTheHouseNumberIsStreet() {
        XCTAssertEqual(rate(street, town, "Sheppard Ave, Claxton, GA 30417, USA"), .street)
        XCTAssertEqual(rate(street, town, "Sheppard Avenue, Claxton, Evans County, Georgia, 30417, United States"), .street)
        XCTAssertEqual(rate("1200 N Duval St Lot 4", town, "North Duval Street, Claxton, GA 30417, USA"), .street)
        // The house number hiding inside the ZIP code does not count as found.
        XCTAssertEqual(rate(street, town, "Sheppard Ave, Claxton, GA 30486, USA"), .street)
    }

    func testAStreetNamedAfterTheTownIsNotConfusedWithTheTown() {
        XCTAssertEqual(rate("12 Claxton Rd", town, "Claxton, GA, USA"), .townOnly)
        XCTAssertEqual(rate("12 Claxton Rd", town, "Claxton Rd, Claxton, GA 30417, USA"), .street)
    }

    func testANumberedHighwayKeepsItsNumber() {
        XCTAssertEqual(rate("8800 Hwy 301", town, "US Highway 301, Claxton, GA 30417, USA"), .street)
        XCTAssertEqual(rate("8800 Hwy 301", town, "US Highway 280, Claxton, GA 30417, USA"), .townOnly)
    }

    func testTheBestResultWinsAndSaysWhichOne() {
        let results = [
            "486 Sheppard Ave, Quitman, GA 31643, USA",
            "Claxton, GA, USA",
            "486 Sheppard Ave, Claxton, GA 30417, USA",
        ]
        let best = TownCheck.best(street: street, cityState: town, placeAddresses: results)
        XCTAssertEqual(best?.match, .exact)
        XCTAssertEqual(best?.index, 2)
        let streetOnly = TownCheck.best(street: street, cityState: town, placeAddresses: ["Claxton, GA, USA", "Sheppard Ave, Claxton, GA 30417, USA"])
        XCTAssertEqual(streetOnly?.match, .street)
        XCTAssertEqual(streetOnly?.index, 1)
        XCTAssertNil(TownCheck.best(street: street, cityState: town, placeAddresses: []))
    }

    func testCityAndStateAreSplitHoweverTheyWereTyped() {
        XCTAssertEqual(TownCheck.splitCityState("Claxton, GA").city, "Claxton")
        XCTAssertEqual(TownCheck.splitCityState("Claxton, GA").state, "GA")
        XCTAssertEqual(TownCheck.splitCityState("Lake Park Ga").city, "Lake Park")
        XCTAssertEqual(TownCheck.splitCityState("Lake Park Ga").state, "Ga")
        XCTAssertEqual(TownCheck.splitCityState("Claxton").state, "")
        XCTAssertTrue(TownCheck.isStateAbbreviation("ga"))
        XCTAssertFalse(TownCheck.isStateAbbreviation("zz"))
    }
}

final class PhotoMarkupTests: XCTestCase {
    func testOnlyTheFourKnownLabelsAreKept() {
        XCTAssertEqual(PhotoLabels.normalize("BEFORE"), "BEFORE")
        XCTAssertEqual(PhotoLabels.normalize("SERIAL PLATE"), "SERIAL PLATE")
        XCTAssertNil(PhotoLabels.normalize("before"))
        XCTAssertNil(PhotoLabels.normalize("LEAK"))
        XCTAssertNil(PhotoLabels.normalize(nil))
        XCTAssertEqual(
            PhotoLabels.cleaned(["a.jpg": "DAMAGE", "b.jpg": "LEAK", "../c.jpg": "AFTER", "": "AFTER"]),
            ["a.jpg": "DAMAGE"]
        )
        XCTAssertEqual(PhotoLabels.choices.map { PhotoLabels.display($0) }, ["Before", "After", "Damage", "Serial plate"])
        XCTAssertEqual(PhotoLabels.display("LEAK"), "")
    }

    func testSettingRenamingAndRemovingLabels() {
        let one = PhotoLabels.set([:], fileName: "a.jpg", code: PhotoLabels.before)
        XCTAssertEqual(one, ["a.jpg": "BEFORE"])
        XCTAssertEqual(PhotoLabels.set(one, fileName: "a.jpg", code: PhotoLabels.after), ["a.jpg": "AFTER"])
        XCTAssertEqual(PhotoLabels.set(one, fileName: "a.jpg", code: nil), [:])
        XCTAssertEqual(PhotoLabels.set(one, fileName: "a.jpg", code: "LEAK"), [:])
        XCTAssertEqual(PhotoLabels.set(one, fileName: "../x.jpg", code: PhotoLabels.after), one)

        let labels = ["a.jpg": "BEFORE", "b.jpg": "AFTER"]
        XCTAssertEqual(PhotoLabels.rename(labels, from: "a.jpg", to: "front.jpg"), ["b.jpg": "AFTER", "front.jpg": "BEFORE"])
        XCTAssertEqual(PhotoLabels.rename(labels, from: "zzz.jpg", to: "front.jpg"), labels)
        XCTAssertEqual(PhotoLabels.remove(labels, fileNames: ["a.jpg", "nope.jpg"]), ["b.jpg": "AFTER"])
    }

    func testLabelsAreSavedInJobJsonTheWayAndroidWritesThem() throws {
        var draft = JobDraft(workOrder: "72123", folderName: "72123")
        draft.photoLabels = ["photo.jpg": "SERIAL PLATE", "bad.jpg": "LEAK"]
        let data = try JobCodec.encode(draft)
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        XCTAssertEqual((object?["photoLabels"] as? [String: String])?["photo.jpg"], "SERIAL PLATE")
        let back = try JobCodec.decode(data)
        XCTAssertEqual(back.photoLabels, ["photo.jpg": "SERIAL PLATE"])
        // A job saved before labels existed still opens.
        let old = try JobCodec.decode(Data(#"{"workOrder":"1","folderName":"1"}"#.utf8))
        XCTAssertEqual(old.photoLabels, [:])
    }

    func testDamageAndSerialPlateAreKeptAsReportTags() {
        XCTAssertEqual(normalizeReportTag("DAMAGE"), "DAMAGE")
        XCTAssertEqual(normalizeReportTag("SERIAL PLATE"), "SERIAL PLATE")
        XCTAssertNil(normalizeReportTag("LEAK"))
    }

    func testPickingReportPhotosKeepsTheirOrderAndStartsNewOnesWithTheirLabel() {
        let existing = [
            ReportPhoto(fileName: "c.jpg", tag: "AFTER", caption: "Door"),
            ReportPhoto(fileName: "a.jpg", tag: nil, caption: "Wall"),
            ReportPhoto(fileName: "gone.jpg", tag: nil, caption: "Missing file"),
        ]
        let result = commitReportPhotoSelection(
            existing: existing,
            chosen: ["a.jpg", "b.jpg", "d.jpg"],
            available: ["a.jpg", "b.jpg", "c.jpg", "d.jpg"],
            labels: ["b.jpg": "DAMAGE", "d.jpg": "LEAK"]
        )
        XCTAssertEqual(result.map(\.fileName), ["a.jpg", "gone.jpg", "b.jpg", "d.jpg"])
        XCTAssertEqual(result[0].caption, "Wall")
        XCTAssertEqual(result[2].tag, "DAMAGE")
        XCTAssertNil(result[3].tag)
    }

    func testBubbleTextAndPlacement() {
        XCTAssertEqual(PhotoBubbles.cleanText("  Hot   water\noutlet  "), "Hot water outlet")
        XCTAssertEqual(PhotoBubbles.cleanText(String(repeating: "x", count: 200)).count, PhotoBubbles.maxText)
        XCTAssertEqual(PhotoBubbles.cleanText(" \n "), "")
        var seen = Set<Double>()
        for count in 0..<12 {
            let bubble = PhotoBubbles.newBubble(id: count, text: "Leak", alreadyThere: count)
            XCTAssertTrue((0...1).contains(bubble.labelY) && (0...1).contains(bubble.targetY))
            XCTAssertGreaterThanOrEqual(bubble.targetY, bubble.labelY)
            if count < 5 { seen.insert(bubble.labelY) }
        }
        XCTAssertEqual(seen.count, 5)
        let bubble = PhotoBubbles.newBubble(id: 1, text: "Leak", alreadyThere: 0)
        XCTAssertEqual(PhotoBubbles.moveLabel(bubble, dx: -5, dy: -5).labelX, 0)
        XCTAssertEqual(PhotoBubbles.moveTarget(bubble, dx: 5, dy: 5).targetY, 1)
    }

    func testTheMarkedCopyName() {
        XCTAssertEqual(PhotoBubbles.markedName("IMG_1.jpg"), "IMG_1 marked.jpg")
        XCTAssertEqual(PhotoBubbles.markedName("heater.png"), "heater marked.jpg")
        XCTAssertEqual(PhotoBubbles.markedName("heater"), "heater marked.jpg")
        XCTAssertEqual(PhotoBubbles.markedName(".jpg"), "photo marked.jpg")
        XCTAssertEqual(PhotoBubbles.markedName("IMG_1 marked.jpg"), "IMG_1 marked.jpg")
        XCTAssertEqual(PhotoBubbles.markedName("IMG_1 marked (2).jpg"), "IMG_1 marked.jpg")
    }
}

final class FinishCheckTests: XCTestCase {
    private let complete = FinishFacts(
        customerName: "Dana Holt", customerAddress: "321 A Juniper Lane", cityState: "Lake Park, GA",
        workOrderWritten: true, photoCount: 6, signaturesSaved: true, checklistTotal: 3, checklistDone: 3,
        status: "COMPLETED"
    )

    func testACompleteJobHasNothingToFlag() {
        XCTAssertEqual(FinishCheck.issues(complete), [])
        var needsReturn = complete
        needsReturn.status = "NEEDS_RETURN"
        XCTAssertEqual(FinishCheck.issues(needsReturn), [])
        var noChecklist = complete
        noChecklist.checklistTotal = 0
        noChecklist.checklistDone = 0
        XCTAssertEqual(FinishCheck.issues(noChecklist), [])
    }

    func testAnEmptyJobFlagsEverythingInPageOrder() {
        let empty = FinishFacts(
            customerName: "", customerAddress: "", cityState: "", workOrderWritten: false,
            photoCount: 0, signaturesSaved: false, checklistTotal: 2, checklistDone: 0, status: nil
        )
        XCTAssertEqual(FinishCheck.issues(empty), [.customer, .workOrder, .photos, .signatures, .checklist, .status])
        var inProgress = complete
        inProgress.status = "IN_PROGRESS"
        XCTAssertEqual(FinishCheck.issues(inProgress), [.status])
    }

    func testTheWordsSayExactlyWhatIsMissing() {
        var facts = complete
        facts.cityState = " "
        XCTAssertEqual(FinishCheck.describe(.customer, facts), "Customer city and state is blank")
        facts = complete
        facts.customerName = ""
        facts.customerAddress = ""
        XCTAssertEqual(FinishCheck.describe(.customer, facts), "Customer name and address are blank")
        facts.cityState = ""
        XCTAssertEqual(FinishCheck.describe(.customer, facts), "Customer name, address, and city and state are blank")
        facts = complete
        facts.checklistDone = 2
        XCTAssertEqual(FinishCheck.describe(.checklist, facts), "1 checklist item is not done")
        facts.checklistDone = 0
        XCTAssertEqual(FinishCheck.describe(.checklist, facts), "3 checklist items are not done")
    }
}
