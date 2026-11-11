import Foundation
import XCTest
@testable import CraveyCore

final class CrossPlatformTests: XCTestCase {
    private var fixture: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/sample-job.zip")
    }

    func testImportsAndroidSampleZip() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let job = root.appendingPathComponent("WO-1044", isDirectory: true)
        let written = try JobZip.importAllowed(from: fixture, into: job, freeBytes: 50_000_000)
        XCTAssertGreaterThan(written, 0)
        let draft = try JobCodec.decode(Data(contentsOf: job.appendingPathComponent("job.json")))
        XCTAssertEqual(draft.workOrder, "WO-1044")
        XCTAssertEqual(draft.folderName, "WO-1044")
        XCTAssertEqual(draft.customerName, "Ada Brooks")
        XCTAssertEqual(draft.customerAddress, "18 Peachtree St, Atlanta, GA 30303")
        XCTAssertEqual(draft.customerPhone, "(404) 555-0199")
        XCTAssertEqual(draft.cityState, "Atlanta, GA")
        XCTAssertEqual(draft.technician1, "Sam Lee")
        XCTAssertEqual(draft.technician2, "Riley Chen")
        XCTAssertEqual(draft.reportDate, "October 22, 2026")
        XCTAssertEqual(draft.status, JobStatuses.inProgress)
        XCTAssertEqual(draft.problems.first?.complaint, "No cooling")
        XCTAssertEqual(draft.rewrites.first?.part, "Contactor")
        XCTAssertEqual(draft.reportPhotos.first?.fileName, "door.jpg")
        XCTAssertEqual(draft.reportPhotos.first?.tag, "BEFORE")
        let raw = try JSONSerialization.jsonObject(with: Data(contentsOf: job.appendingPathComponent("job.json"))) as? [String: Any]
        XCTAssertEqual(raw?["officeNote"] as? String, "keep-me")
        let saved = try JobCodec.encode(draft, previous: Data(contentsOf: job.appendingPathComponent("job.json")))
        let again = try JSONSerialization.jsonObject(with: saved) as? [String: Any]
        XCTAssertEqual(again?["officeNote"] as? String, "keep-me")
        XCTAssertEqual(again?["status"] as? String, "IN_PROGRESS")
        XCTAssertTrue(FileManager.default.fileExists(atPath: job.appendingPathComponent("Photos/door.jpg").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: job.appendingPathComponent("Videos/clip_compressed.mp4").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: job.appendingPathComponent("Receipts/home-depot.jpg").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: job.appendingPathComponent("PDFs/WO-1044_WorkOrder.pdf").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: job.appendingPathComponent(".nomedia").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: job.appendingPathComponent("equipment.json").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: job.appendingPathComponent("receipts.json").path))
        let receipts = try JobCodec.decodeReceipts(Data(contentsOf: job.appendingPathComponent("receipts.json")))
        XCTAssertEqual(receipts.first?.amountCents, 4832)
        XCTAssertEqual(receipts.first?.vendor, "Home Depot")
        XCTAssertEqual(receipts.first?.category, "Materials")
        let doorDate = try job.appendingPathComponent("Photos/door.jpg").resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        XCTAssertNotNil(doorDate)
    }

    func testExportMatchesAndroidZipLayout() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let store = JobStore(root: root)
        let folder = try store.createJob(folderName: "WO-88")
        var draft = try store.read(folder: folder)
        draft.workOrder = "WO-88"
        draft.customerName = "Ada Brooks"
        draft.customerAddress = "18 Peachtree St"
        draft.customerPhone = "4045550199"
        draft.cityState = "Atlanta, GA"
        draft.status = JobStatuses.completed
        draft.reportPhotos = [ReportPhoto(fileName: "door.jpg", tag: "AFTER", caption: "Door")]
        try store.write(draft, to: folder)
        try Data([0xFF, 0xD8, 0xFF, 0xD9]).write(to: folder.appendingPathComponent("Photos/door.jpg"))
        try Data("pdf".utf8).write(to: folder.appendingPathComponent("PDFs/WO-88_WorkOrder.pdf"))
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("Imported"), withIntermediateDirectories: true)
        try Data("no".utf8).write(to: folder.appendingPathComponent("Imported/secret.txt"))
        try Data("junk".utf8).write(to: folder.appendingPathComponent(".DS_Store"))
        let zip = root.appendingPathComponent("WO-88.zip")
        try JobZip.exportJob(folder: folder, to: zip)
        let layout = try JobZip.readLayout(zip)
        XCTAssertTrue(layout.names.contains("WO-88/job.json"))
        XCTAssertTrue(layout.names.contains("WO-88/Photos/door.jpg"))
        XCTAssertTrue(layout.names.contains("WO-88/.nomedia"))
        XCTAssertFalse(layout.names.contains { $0.contains("Imported") || $0.contains(".DS_Store") })
        let object = try JSONSerialization.jsonObject(with: layout.jobJSON ?? Data()) as? [String: Any]
        for key in ["version", "workOrder", "folderName", "cityState", "customerName", "customerAddress", "customerPhone", "technician1", "technician2", "reportDate", "problems", "rewrites", "reportPhotos", "status"] {
            XCTAssertNotNil(object?[key], key)
        }
        XCTAssertEqual(object?["status"] as? String, "COMPLETED")
        XCTAssertEqual(object?["customerPhone"] as? String, "4045550199")
    }

    func testSearchRequiresEveryWordAndKeepsThePhoneOffTheCard() {
        let record = JobSearch.fromParts(
            draft: JobDraft(
                workOrder: "WO-1",
                folderName: "WO-1",
                customerName: "Ada",
                customerAddress: "18 Secret Street",
                customerPhone: "4045550199",
                problems: [ProblemEntry(complaint: "refrigerator warm")]
            ),
            checklist: [],
            materials: MaterialsFile()
        )
        XCTAssertTrue(JobSearch.match(record, query: "refrig").matched)
        XCTAssertEqual(JobSearch.match(record, query: "refrig").caption, "Matched in work description")
        XCTAssertFalse(JobSearch.match(record, query: "4045550199 ada missing").matched)
        XCTAssertTrue(JobSearch.match(record, query: "404555").matched)
        XCTAssertNil(JobSearch.match(record, query: "secret").snippet)
    }

    func testSundayResetClearsPinsButNotAFutureWeek() {
        let file = PlannerFile(weekStart: "2020-01-05", entries: [PlannerEntry(workOrder: "A", address: "x", lat: 33, lng: -84)])
        let cleared = resetPlannerWeek(file, now: Date(timeIntervalSince1970: 1_767_225_600))
        XCTAssertTrue(cleared.entries.isEmpty)
        let future = PlannerFile(weekStart: "2999-01-04", entries: file.entries)
        XCTAssertEqual(resetPlannerWeek(future, now: Date()).entries.count, 1)
    }

    func testReceiptTileAndMoveNames() {
        let entries = [ReceiptEntry(fileName: "a.jpg", vendor: "Home Depot", amountCents: 4832, category: "Materials")]
        XCTAssertEqual(receiptTileSubtitle(photoNames: ["a.jpg"], entries: entries), "1 receipt - $48.32")
        XCTAssertEqual(movedFileName("door.jpg", taken: { $0 == "door.jpg" }), "door_2.jpg")
        XCTAssertEqual(formatDollars(1_234_56), "$1,234.56")
    }
}
