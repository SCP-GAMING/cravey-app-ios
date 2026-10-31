import Foundation
import XCTest
@testable import CraveyCore

final class LogicTests: XCTestCase {
    func testSanitizeKeepsANormalWorkOrder() {
        XCTAssertEqual(WorkOrderNames.sanitize("  WO-12345  "), "WO-12345")
    }

    func testSanitizeReplacesCharactersFoldersCannotUse() {
        XCTAssertEqual(WorkOrderNames.sanitize("WO/12345"), "WO_12345")
        XCTAssertEqual(WorkOrderNames.sanitize("WO:12345*?"), "WO_12345")
    }

    func testSanitizeRejectsBlankAndDotNames() {
        XCTAssertNil(WorkOrderNames.sanitize("   "))
        XCTAssertNil(WorkOrderNames.sanitize(".."))
        XCTAssertNil(WorkOrderNames.sanitize("."))
    }

    func testSanitizeTruncatesVeryLongNames() {
        let cleaned = WorkOrderNames.sanitize(String(repeating: "A", count: 80))
        XCTAssertEqual(cleaned?.count, 64)
    }

    func testUniqueFileDoesNotOverwrite() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = JobStore(root: dir.deletingLastPathComponent())
        try Data("x".utf8).write(to: dir.appendingPathComponent("a.jpg"))
        XCTAssertEqual(store.uniqueFile(in: dir, fileName: "a.jpg").lastPathComponent, "a (2).jpg")
        FileManager.default.createFile(atPath: dir.appendingPathComponent("a (2).jpg").path, contents: Data())
        XCTAssertEqual(store.uniqueFile(in: dir, fileName: "a.jpg").lastPathComponent, "a (3).jpg")
    }

    func testWrapBreaksOnWordBoundariesAndLongTokens() {
        let measure: (String) -> CGFloat = { CGFloat($0.count * 10) }
        XCTAssertEqual(TextLayout.wrap("aa bb cc", maxWidth: 50, measure: measure), ["aa bb", "cc"])
        XCTAssertEqual(TextLayout.wrap("ABCDEFGHIJ", maxWidth: 25, measure: measure), ["AB", "CD", "EF", "GH", "IJ"])
        XCTAssertEqual(TextLayout.wrap("hello\n\nthere", maxWidth: 200, measure: measure), ["hello", "", "there"])
    }

    func testBlankFieldsKeepTwoWritingLines() {
        let measure: (String) -> CGFloat = { CGFloat($0.count * 10) }
        XCTAssertEqual(TextLayout.fieldLineCount("   ", maxWidth: 100, minLines: 2, measure: measure), 2)
        XCTAssertEqual(TextLayout.fieldLineCount("ok", maxWidth: 100, minLines: 2, measure: measure), 2)
        XCTAssertEqual(TextLayout.fieldLineCount("aa bb cc dd", maxWidth: 20, minLines: 2, measure: measure), 4)
    }

    func testEllipsizeAddsAMarkWhenTheLineDoesNotFit() {
        let measure: (String) -> CGFloat = { CGFloat($0.count * 10) }
        XCTAssertEqual(TextLayout.ellipsize("WO-1", maxWidth: 100, measure: measure), "WO-1")
        XCTAssertEqual(TextLayout.ellipsize("ABCDEF", maxWidth: 40, measure: measure), "ABC…")
    }

    func testCopySummary() {
        XCTAssertEqual(copySummary(saved: 1, failed: 0, singular: "photo"), "Saved 1 photo into this job folder.")
        XCTAssertEqual(copySummary(saved: 2, failed: 1, singular: "video"), "Saved 2 videos. 1 could not be saved.")
    }

    func testRenameKeepsTheOriginalExtension() {
        XCTAssertEqual(renamedFileName(originalName: "IMG_1.jpg", requested: "front door"), "front door.jpg")
        XCTAssertEqual(renamedFileName(originalName: "IMG_1.jpg", requested: "front door.jpg"), "front door.jpg")
        XCTAssertEqual(renamedFileName(originalName: "IMG_1.JPG", requested: "front door.jpg"), "front door.JPG")
        XCTAssertEqual(renamedFileName(originalName: "VID_1.mp4", requested: "clip.mov"), "clip.mp4")
        XCTAssertEqual(renamedFileName(originalName: "a.jpg", requested: "north.side"), "north.side.jpg")
        XCTAssertEqual(renamedFileName(originalName: "a.jpg", requested: "a/b"), "b.jpg")
        XCTAssertEqual(renamedFileName(originalName: "a.jpg", requested: "a:b"), "a_b.jpg")
        XCTAssertNil(renamedFileName(originalName: "a.jpg", requested: "   "))
        XCTAssertNil(renamedFileName(originalName: "a.jpg", requested: ".."))
    }

    func testSearchMatchesPartOfAWorkOrder() {
        XCTAssertTrue(matchesWorkOrderQuery(workOrder: "WO-12345", folderName: "WO-12345", query: ""))
        XCTAssertTrue(matchesWorkOrderQuery(workOrder: "WO-12345", folderName: "WO-12345", query: "  234 "))
        XCTAssertTrue(matchesWorkOrderQuery(workOrder: "WO-12345", folderName: "WO-12345", query: "wo-12"))
        XCTAssertFalse(matchesWorkOrderQuery(workOrder: "WO-12345", folderName: "WO-12345", query: "999"))
        XCTAssertTrue(matchesWorkOrderQuery(workOrder: "Front door", folderName: "WO-88", query: "wo-88"))
    }

    func testSpokenWordsAppend() {
        XCTAssertEqual(appendSpoken(current: "", spoken: "  Latch is loose  "), "Latch is loose")
        XCTAssertEqual(appendSpoken(current: "Checked the strike", spoken: "Latch is loose"), "Checked the strike Latch is loose")
        XCTAssertEqual(appendSpoken(current: "Already typed", spoken: "   "), "Already typed")
    }

    func testSharedMime() {
        XCTAssertEqual(sharedMime(["image/jpeg", "image/jpeg"]), "image/jpeg")
        XCTAssertEqual(sharedMime(["image/jpeg", "image/png"]), "image/*")
        XCTAssertEqual(sharedMime(["image/jpeg", "application/pdf"]), "*/*")
        XCTAssertEqual(sharedMime([]), "*/*")
    }

    func testJobFileRoundTripAndDeleteGuard() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let store = JobStore(root: root)
        let folder = try store.createJob(folderName: "WO-1")
        defer { try? FileManager.default.removeItem(at: root) }
        var draft = try store.read(folder: folder)
        draft.customerName = "Ada"
        draft.problems[0].complaint = "Door sticks"
        try store.write(draft, to: folder)
        let loaded = try store.read(folder: folder)
        XCTAssertEqual(loaded.customerName, "Ada")
        XCTAssertEqual(loaded.problems[0].complaint, "Door sticks")
        XCTAssertFalse(loaded.problems[0].id.isEmpty)
        XCTAssertTrue(store.isManagedJobFolder(folder))
        XCTAssertFalse(store.isManagedJobFolder(root))
        XCTAssertFalse(store.isManagedJobFolder(folder.appendingPathComponent("Photos")))
        try Data([1, 2, 3, 4]).write(to: folder.appendingPathComponent("Photos/a.jpg"))
        FileManager.default.createFile(atPath: folder.appendingPathComponent("Photos/skip.tmp").path, contents: Data([9]))
        let zip = root.appendingPathComponent("out.zip")
        try ZipArchive.zip(folder: folder, to: zip)
        let bytes = try Data(contentsOf: zip)
        XCTAssertTrue(bytes.count > 22)
        let text = String(decoding: bytes, as: UTF8.self)
        XCTAssertTrue(text.contains("WO-1/job.json"))
        XCTAssertTrue(text.contains("WO-1/Photos/"))
        XCTAssertFalse(text.contains(".tmp"))
        try store.deleteJob(folder)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
    }

    func testMediaScale() {
        XCTAssertEqual(MediaScale.fitLongEdge(width: 4000, height: 2000, maxLongEdge: 1920).0, 1920)
        XCTAssertEqual(MediaScale.fitLongEdge(width: 100, height: 50, maxLongEdge: 1920).0, 100)
        let landscape = MediaScale.fitLongEdge(width: 1920, height: 1080, maxLongEdge: MediaScale.videoLongEdge, evenDimensions: true)
        XCTAssertEqual(landscape.0, 640)
        XCTAssertEqual(landscape.1, 360)
        let portrait = MediaScale.fitLongEdge(width: 1080, height: 1920, maxLongEdge: MediaScale.videoLongEdge, evenDimensions: true)
        XCTAssertEqual(portrait.0, 360)
        XCTAssertEqual(portrait.1, 640)
        let narrow = MediaScale.fitLongEdge(width: 640, height: 1280, maxLongEdge: MediaScale.videoLongEdge, evenDimensions: true)
        XCTAssertEqual(narrow.0, 320)
        XCTAssertEqual(narrow.1, 640)
        XCTAssertEqual(MediaScale.videoBitrate, 975_000)
        XCTAssertEqual(MediaScale.videoFrameRate, 15)
        XCTAssertEqual(MediaScale.audioBitrate, 64_000)
        XCTAssertEqual(compressedVideoStem("VID_1"), "VID_1_compressed")
        XCTAssertEqual(compressedVideoStem("clip_compressed"), "clip_compressed")
        XCTAssertEqual(pageNumberLabel(page: 1, total: 3), "Page 1 of 3")
    }

    func testChecklistAndMaterialsRoundTrip() throws {
        let items = [
            ChecklistItem(id: "a", text: "Replace latch", done: true),
            ChecklistItem(id: "b", text: "Photo the strike", done: false),
        ]
        let decoded = try JobCodec.decodeChecklist(JobCodec.encodeChecklist(items))
        XCTAssertEqual(decoded, items)
        XCTAssertEqual(checklistProgress(items), "1 of 2 completed")
        XCTAssertEqual(checklistProgress([]), "No items yet.")
        let materials = MaterialsFile(
            items: [MaterialItem(id: "m", text: "Latch", picked: true)],
            notes: "Bring the old one."
        )
        XCTAssertEqual(try JobCodec.decodeMaterials(JobCodec.encodeMaterials(materials)), materials)
        XCTAssertEqual(materialsProgress(materials), "1 of 1 picked up. Notes saved.")
        XCTAssertEqual(materialsProgress(MaterialsFile()), "No materials yet.")
    }

    func testProtectedJobFilesCannotBeDeletedOrRenamed() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = JobStore(root: root)
        let folder = try store.createJob(folderName: "WO-9")
        try store.writeChecklist([ChecklistItem(id: "1", text: "Latch", done: true)], to: folder)
        try store.writeMaterials(MaterialsFile(notes: "Bring the old strike."), to: folder)
        try store.saveSignatures(client: Data([1, 2, 3]), technician: Data([4, 5, 6]), in: folder)
        XCTAssertTrue(store.hasSignatures(in: folder))
        XCTAssertEqual(store.readChecklist(folder: folder).first?.text, "Latch")
        XCTAssertEqual(store.readMaterials(folder: folder).notes, "Bring the old strike.")
        let protected = [
            "job.json", "checklist.json", "materials.json",
            "client_signature.png", "technician_signature.png", ".nomedia",
        ]
        for name in protected {
            XCTAssertThrowsError(try store.deleteFile(folder.appendingPathComponent(name), in: folder))
            XCTAssertThrowsError(try store.rename(folder.appendingPathComponent(name), in: folder, to: "renamed.txt"))
        }
        let photo = folder.appendingPathComponent("Photos/a.jpg")
        try Data([1]).write(to: photo)
        let renamed = try store.rename(photo, in: folder, to: "front")
        XCTAssertEqual(renamed.lastPathComponent, "front.jpg")
        try store.deleteFile(renamed, in: folder)
        XCTAssertFalse(FileManager.default.fileExists(atPath: renamed.path))
    }

    func testNavigationAddsCityAndState() {
        XCTAssertEqual(navigationTarget(address: "123 Main St", cityState: "Baxley, GA"), .ready("123 Main St, Baxley, GA"))
    }

    func testNavigationWithoutCityAsksForIt() {
        XCTAssertEqual(navigationTarget(address: "123 Main St", cityState: ""), .missingCity)
        XCTAssertEqual(navigationTarget(address: "", cityState: "Baxley, GA"), .missingAddress)
    }

    func testNavigationKeepsAnAddressThatAlreadyHasItsTown() {
        XCTAssertEqual(navigationTarget(address: "123 Main St, Baxley, GA", cityState: ""), .ready("123 Main St, Baxley, GA"))
        XCTAssertEqual(navigationTarget(address: "123 Main St Baxley GA 31513", cityState: ""), .ready("123 Main St Baxley GA 31513"))
        XCTAssertEqual(navigationTarget(address: "123 Main St, Baxley, GA", cityState: "Baxley, GA"), .ready("123 Main St, Baxley, GA"))
        XCTAssertEqual(navigationTarget(address: "9 Oak Rd, Jesup, Georgia", cityState: ""), .ready("9 Oak Rd, Jesup, Georgia"))
    }
}
