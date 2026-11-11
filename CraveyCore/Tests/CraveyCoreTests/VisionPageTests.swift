import XCTest
@testable import CraveyCore

#if os(macOS) && canImport(Vision) && canImport(CoreText)
import CoreGraphics
import CoreText
import Vision

/// Draws the top of a repair order the way it is printed, hands the picture to Apple's real
/// text reader, and checks the app's rules get the job number and the owner's column out of
/// what the reader gives back. The names, address, and phone numbers are made up.
final class VisionPageTests: XCTestCase {
    private let page: [(String, Double, Double)] = [
        ("Print Date 11/09/2026", 18, 26), ("RO-Repair Order", 337, 26), ("Page 1 of 2", 703, 26),
        ("Work Order Number:", 37, 60), ("2026-1234567-00", 145, 60), ("Entered By:", 445, 60), ("Dee Smith", 539, 60),
        ("Work Order Date:", 37, 81), ("11/09/2026", 145, 81), ("Cont/Tech:", 445, 81), ("Sam Arden", 539, 81),
        ("Serial #:", 445, 101), ("CAV260GA26-72123A", 539, 101),
        ("Make/Model:", 445, 122), ("260TS-The Summit-32764P", 539, 122),
        ("Mfg Date:", 445, 143), ("10/13/2026", 539, 143),
        ("Plant:", 28, 170), ("Dealer:", 250, 170), ("Ship To:", 428, 170), ("Owner Information:", 610, 170),
        ("Cavco Manufacturing, LLC", 28, 186), ("HILLTOP HOMES, INC.", 250, 186), ("Hilltop Homes, Inc.", 428, 186), ("Dana Holt", 610, 186),
        ("Cavco Douglas", 28, 203), ("1200 MILL POND RD.", 250, 203), ("1200 Mill Pond Road SW", 428, 203),
        ("1515 Kellogg Drive", 28, 219), ("DOUGLAS, GA 31533", 250, 219), ("Douglas, GA 31533", 428, 219), ("321 A Juniper Lane", 610, 217),
        ("Douglas,GA 31535", 28, 236), ("Lake Park. GA 31636", 610, 234),
        ("Phone: (800) 555-0100", 28, 253), ("Ph: 912-555-0110", 250, 253), ("Ph: 912-555-0110", 428, 253),
        ("Fax: (866) 555-0101", 28, 270), ("Fax: 912-555-0111", 250, 270), ("Fax: 912-555-0111", 428, 270),
        ("Phone(H):", 613, 267), ("229-555-0142", 660, 267),
        ("info@hilltophomes.example", 250, 287), ("office@hilltophomes.example", 428, 287),
        ("Phone(C):", 613, 284), ("Phone(W):", 613, 300), ("Email:", 613, 317),
        ("Responsibility Code", 645, 368), ("Production", 640, 386), ("Customer", 730, 386),
    ]

    /// The page as a picture, about as sharp as a phone photo of a letter-size sheet.
    private func drawPage(scale: Double) throws -> CGImage {
        let width = Int(792 * scale)
        let height = Int(612 * scale)
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { throw XCTSkip("Couldn't make a drawing surface on this machine.") }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let font = CTFontCreateWithName("Helvetica" as CFString, 9 * scale, nil)
        for (text, left, top) in page {
            let attributed = NSAttributedString(string: text, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(red: 0, green: 0, blue: 0, alpha: 1),
            ])
            // This surface counts up from the bottom, and text sits on its baseline.
            context.textPosition = CGPoint(x: left * scale, y: (612 - top - 9) * scale)
            CTLineDraw(CTLineCreateWithAttributedString(attributed), context)
        }
        guard let image = context.makeImage() else { throw XCTSkip("Couldn't make the picture on this machine.") }
        return image
    }

    private func read(_ image: CGImage) throws -> [OcrLine] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US"]
        do {
            try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        } catch {
            throw XCTSkip("The text reader isn't available on this machine: \(error.localizedDescription)")
        }
        return (request.results ?? []).compactMap { seen in
            guard let text = seen.topCandidates(1).first?.string else { return nil }
            let box = seen.boundingBox
            return OcrLine.fromBottomLeftFractions(
                text: text,
                minX: Double(box.minX), minY: Double(box.minY), maxX: Double(box.maxX), maxY: Double(box.maxY),
                imageWidth: Double(image.width), imageHeight: Double(image.height)
            )
        }
    }

    func testTheRealTextReaderGivesTheJobNumberAndTheOwnersColumn() throws {
        let lines = try read(try drawPage(scale: 3))
        if lines.isEmpty { throw XCTSkip("The text reader returned nothing on this machine.") }
        // Printed so a failure shows exactly what the reader saw.
        for line in lines.sorted(by: { $0.top != $1.top ? $0.top < $1.top : $0.left < $1.left }) {
            print("READ [\(line.left),\(line.top)] \(line.text)")
        }
        let scanned = CustomerScan.parse(lines)
        print("SCANNED \(scanned)")
        XCTAssertEqual(scanned.workOrder, "72123")
        XCTAssertEqual(scanned.name, "Dana Holt")
        XCTAssertEqual(scanned.address, "321 A Juniper Lane")
        XCTAssertEqual(scanned.cityState, "Lake Park, GA")
        XCTAssertEqual(scanned.phone.filter(\.isNumber), "2295550142")
    }

    func testTheRealTextReaderOnASmallerTiltedPhoto() throws {
        // A less sharp picture, turned a little, the way a hand-held photo comes out.
        let flat = try drawPage(scale: 2)
        guard let context = CGContext(
            data: nil, width: flat.width, height: flat.height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { throw XCTSkip("Couldn't make a drawing surface on this machine.") }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: flat.width, height: flat.height))
        context.translateBy(x: Double(flat.width) / 2, y: Double(flat.height) / 2)
        context.rotate(by: 2.0 * .pi / 180)
        context.scaleBy(x: 0.94, y: 0.94)
        context.translateBy(x: -Double(flat.width) / 2, y: -Double(flat.height) / 2)
        context.draw(flat, in: CGRect(x: 0, y: 0, width: flat.width, height: flat.height))
        guard let tilted = context.makeImage() else { throw XCTSkip("Couldn't make the picture on this machine.") }
        let lines = try read(tilted)
        if lines.isEmpty { throw XCTSkip("The text reader returned nothing on this machine.") }
        let scanned = CustomerScan.parse(lines)
        print("TILTED \(scanned)")
        XCTAssertEqual(scanned.workOrder, "72123")
        XCTAssertEqual(scanned.name, "Dana Holt")
        XCTAssertEqual(scanned.address, "321 A Juniper Lane")
        XCTAssertEqual(scanned.cityState, "Lake Park, GA")
        XCTAssertEqual(scanned.phone.filter(\.isNumber), "2295550142")
    }
}
#endif
