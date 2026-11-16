import XCTest
@testable import CraveyCore

final class AddedPdfTests: XCTestCase {
    func testKeepsTheNameThePdfHadOnThePhone() {
        XCTAssertEqual(AddedPdf.fileName("Cavco repair order 72123.pdf"), "Cavco repair order 72123.pdf")
        XCTAssertEqual(AddedPdf.fileName("Scan.PDF"), "Scan.pdf")
    }

    func testAlwaysEndsInPdf() {
        XCTAssertEqual(AddedPdf.fileName("work order"), "work order.pdf")
        XCTAssertEqual(AddedPdf.fileName("order.docx"), "order.docx.pdf")
        XCTAssertEqual(AddedPdf.fileName(nil), "Added.pdf")
        XCTAssertEqual(AddedPdf.fileName("   "), "Added.pdf")
        XCTAssertEqual(AddedPdf.fileName(".pdf"), "Added.pdf")
    }

    func testNeverTakesANameTheAppSavesOver() {
        XCTAssertEqual(AddedPdf.fileName("72123_WorkOrder.pdf"), "72123_WorkOrder_original.pdf")
        XCTAssertEqual(AddedPdf.fileName("72123_rewrite.pdf"), "72123_rewrite_original.pdf")
        XCTAssertEqual(AddedPdf.fileName("72123_Signatures.PDF"), "72123_Signatures_original.pdf")
        XCTAssertEqual(AddedPdf.fileName("WorkOrder 72123.pdf"), "WorkOrder 72123.pdf")
    }

    func testTellsAPdfFromItsFirstBytes() {
        XCTAssertTrue(AddedPdf.looksLikePdf(Data("%PDF-1.7\n".utf8)))
        XCTAssertTrue(AddedPdf.looksLikePdf(Data([0xEF, 0xBB, 0xBF]) + Data("%PDF-1.4".utf8)))
        XCTAssertFalse(AddedPdf.looksLikePdf(Data("PK zip".utf8)))
        XCTAssertFalse(AddedPdf.looksLikePdf(Data()))
        XCTAssertFalse(AddedPdf.looksLikePdf(Data("%PD".utf8)))
    }

    func testSaysWhatHappened() {
        XCTAssertEqual(AddedPdf.summary(saved: 1, notPdf: 0, failed: 0), "PDF added to this job.")
        XCTAssertEqual(AddedPdf.summary(saved: 3, notPdf: 0, failed: 0), "3 PDFs added to this job.")
        XCTAssertEqual(AddedPdf.summary(saved: 2, notPdf: 1, failed: 0), "2 PDFs added to this job. 1 file wasn't a PDF and was left out.")
        XCTAssertEqual(AddedPdf.summary(saved: 0, notPdf: 0, failed: 1), "1 PDF couldn't be copied.")
        XCTAssertEqual(AddedPdf.summary(saved: 0, notPdf: 0, failed: 0), "No PDF was added.")
    }

    func testCopiesPdfsIntoTheJobWithoutReplacingAnything() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("addpdf-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let job = root.appendingPathComponent("72123", isDirectory: true)
        let outside = root.appendingPathComponent("outside", isDirectory: true)
        try FileManager.default.createDirectory(at: job, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        let order = outside.appendingPathComponent("Repair order.pdf")
        let made = outside.appendingPathComponent("72123_WorkOrder.pdf")
        let notPdf = outside.appendingPathComponent("photo.pdf")
        try Data("%PDF-1.7 order".utf8).write(to: order)
        try Data("%PDF-1.7 made".utf8).write(to: made)
        try Data("JFIF not a pdf".utf8).write(to: notPdf)
        let store = JobStore(root: root)

        let first = store.addPdfs(folder: job, from: [order, made, notPdf, outside.appendingPathComponent("missing.pdf")])
        XCTAssertEqual(first.saved, 2)
        XCTAssertEqual(first.notPdf, 1)
        XCTAssertEqual(first.failed, 1)
        let second = store.addPdfs(folder: job, from: [order])
        XCTAssertEqual(second.saved, 1)

        let pdfs = job.appendingPathComponent("PDFs", isDirectory: true)
        let names = try FileManager.default.contentsOfDirectory(atPath: pdfs.path).sorted()
        XCTAssertEqual(names, ["72123_WorkOrder_original.pdf", "Repair order (2).pdf", "Repair order.pdf"])
        XCTAssertEqual(try Data(contentsOf: pdfs.appendingPathComponent("Repair order.pdf")), Data("%PDF-1.7 order".utf8))
        // The picked file is copied, never moved.
        XCTAssertTrue(FileManager.default.fileExists(atPath: order.path))
    }
}
