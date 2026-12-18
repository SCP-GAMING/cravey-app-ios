import CraveyCore
import UIKit

enum PdfDocuments {
    static let rewriteNote = "Please approve revised scope and update Work order"

    static func writeWorkOrder(draft: JobDraft, folder: URL, logo: UIImage?) throws -> URL {
        let dest = folder.appendingPathComponent("PDFs/\(draft.folderName)_WorkOrder.pdf")
        try PdfPainter(logo: logo).render(to: dest) { session in
            session.newPage()
            session.drawBanner(title: "Service report", shortTitle: "Service report", draft: draft, firstPage: true)
            session.drawInfoGrid(draft)
            session.drawKicker("WORK PERFORMED")
            session.drawWorkTable(draft)
            session.drawReportPhotos(draft.reportPhotos, folder: folder)
            session.drawCapturedSignatures(client: clientImage(folder), technician: technicianImage(folder))
            session.drawSignature(note: nil, signatureLabel: "Technician signature", date: draft.reportDate)
        }
        try refreshSignatures(draft: draft, folder: folder, logo: logo)
        return dest
    }

    static func writeEquipment(draft: JobDraft, folder: URL, logo: UIImage?, items: [EquipmentItem]) throws -> URL {
        let rows = printableEquipment(items)
        if rows.isEmpty { throw PdfError.emptyEquipment }
        let dest = folder.appendingPathComponent("PDFs/\(draft.folderName)_Equipment.pdf")
        try PdfPainter(logo: logo).render(to: dest) { session in
            session.newPage()
            session.drawBanner(title: "Equipment report", shortTitle: "Equipment report", draft: draft, firstPage: true)
            session.drawInfoGrid(draft)
            session.drawKicker("EQUIPMENT USED")
            session.drawEquipmentTable(rows)
            session.drawCapturedSignatures(client: clientImage(folder), technician: technicianImage(folder))
            session.drawSignature(note: nil, signatureLabel: "Technician signature", date: draft.reportDate)
        }
        return dest
    }

    /// The service summary: what was reported, what was done, the airflow measured in each room
    /// against its design numbers, materials, findings, and sign-off. The customer block comes
    /// from the job, with the phone number added. Matches the Android app's ServiceSummaryPdf.
    static func writeServiceSummary(draft: JobDraft, folder: URL, logo: UIImage?) throws -> URL {
        let summary = draft.summary
        if !summary.hasText { throw PdfError.emptySummary }
        let rooms = summary.rooms.filter { $0.hasText }
        let dest = folder.appendingPathComponent("PDFs/\(draft.folderName)_HVACSummary.pdf")
        try PdfPainter(logo: logo).render(to: dest) { session in
            session.newPage()
            session.drawBanner(title: "HVAC Summary", shortTitle: "HVAC Summary", draft: draft, firstPage: true)
            session.drawInfoPairs([
                ("City & state", draft.cityState),
                ("Customer", draft.customerName),
                ("Address", draft.customerAddress),
                ("Phone", draft.customerPhone),
                ("Technician 1", draft.technician1),
                ("Technician 2", draft.technician2),
            ])
            session.drawKicker("JOB DETAILS")
            let dateTime = summary.dateTime.trimmingCharacters(in: .whitespacesAndNewlines)
            session.drawInfoPairs([
                ("Property / model", summary.propertyModel),
                ("Date / time", dateTime.isEmpty ? draft.reportDate : dateTime),
                ("Status", draft.status.map(JobStatuses.label) ?? ""),
            ])
            session.drawKicker("ISSUE REPORTED")
            session.drawParagraph(summary.issue, blankLines: 2)
            session.drawKicker("WORK PERFORMED")
            session.drawParagraph(summary.workPerformed, blankLines: 2)
            var targets: [String] = []
            if !summary.designTotal.trimmingCharacters(in: .whitespaces).isEmpty {
                targets.append("Design total: \(SummaryTotals.measuredCell(summary.designTotal)).")
            }
            if !summary.coolingTarget.trimmingCharacters(in: .whitespaces).isEmpty {
                targets.append("Cooling target: \(SummaryTotals.measuredCell(summary.coolingTarget)).")
            }
            session.drawParagraph(targets.joined(separator: " "))
            if !rooms.isEmpty {
                session.drawKicker("AIRFLOW BY ROOM")
                session.drawRoomTable(rooms)
                session.y += 10
                let total = SummaryTotals.measuredTotal(rooms)
                if !total.isEmpty {
                    session.drawParagraph("Total measured supply airflow across the rooms listed: \(total).")
                }
            }
            let note = summary.totalNote.trimmingCharacters(in: .whitespacesAndNewlines)
            if !note.isEmpty { session.drawParagraph("Note: \(note)") }
            session.drawKicker("MATERIALS & EQUIPMENT USED")
            session.drawParagraph(summary.materials, blankLines: 2)
            session.drawKicker("FINDINGS & RECOMMENDATIONS")
            session.drawSubLabel("CONDITION FOUND")
            session.drawParagraph(summary.conditionFound, blankLines: 2)
            session.drawSubLabel("NEXT STEPS / FOLLOW-UP")
            session.drawParagraph(summary.nextSteps, blankLines: 2)
            session.drawCapturedSignatures(client: clientImage(folder), technician: technicianImage(folder))
            session.drawSignature(note: nil, signatureLabel: "Technician signature", date: draft.reportDate)
            session.drawSignature(note: nil, signatureLabel: "Client signature", date: "")
        }
        return dest
    }

    static func writeRewrite(draft: JobDraft, folder: URL, logo: UIImage?) throws -> URL {
        let dest = folder.appendingPathComponent("PDFs/\(draft.folderName)_Rewrite.pdf")
        try PdfPainter(logo: logo).render(to: dest) { session in
            session.newPage()
            session.drawBanner(title: "Re-write Sheet", shortTitle: "Re-write Sheet", draft: draft, firstPage: true)
            session.drawInfoGrid(draft)
            session.drawKicker("ITEMS TO REWRITE")
            for (index, item) in draft.rewrites.enumerated() {
                session.drawRewriteItem(
                    number: index + 1,
                    part: item.part,
                    reason: item.reason,
                    details: item.details,
                    showDivider: index != draft.rewrites.count - 1
                )
            }
            session.drawReportPhotos(rewritePrintPhotos(draft.rewrites), folder: folder, heading: "REWRITE PHOTOS", cleaned: false)
            session.drawCapturedSignatures(client: clientImage(folder), technician: technicianImage(folder))
            session.drawSignature(note: rewriteNote, signatureLabel: "Approved by", date: draft.reportDate)
        }
        try refreshSignatures(draft: draft, folder: folder, logo: logo)
        return dest
    }

    static func writeMaterials(draft: JobDraft, folder: URL, logo: UIImage?, materials: MaterialsFile) throws -> URL {
        let dest = folder.appendingPathComponent("PDFs/\(draft.folderName)_Materials.pdf")
        try PdfPainter(logo: logo).render(to: dest) { session in
            session.newPage()
            session.drawBanner(title: "Materials", shortTitle: "Materials", draft: draft, firstPage: true)
            session.drawInfoGrid(draft)
            session.drawMaterials(materials)
        }
        return dest
    }

    static func writeChecklist(draft: JobDraft, folder: URL, logo: UIImage?, items: [ChecklistItem]) throws -> URL {
        let dest = folder.appendingPathComponent("PDFs/\(draft.folderName)_Checklist.pdf")
        try PdfPainter(logo: logo).render(to: dest) { session in
            session.newPage()
            session.drawBanner(title: "Checklist", shortTitle: "Checklist", draft: draft, firstPage: true)
            session.drawInfoGrid(draft)
            session.drawChecklist(items)
        }
        return dest
    }

    static func writeSignatures(draft: JobDraft, folder: URL, logo: UIImage?) throws -> URL? {
        let client = clientImage(folder)
        let technician = technicianImage(folder)
        guard client != nil || technician != nil else { return nil }
        let dest = folder.appendingPathComponent("PDFs/\(draft.folderName)_Signatures.pdf")
        try PdfPainter(logo: logo).render(to: dest) { session in
            session.newPage()
            session.drawBanner(title: "Signatures", shortTitle: "Signatures", draft: draft, firstPage: true)
            session.drawInfoGrid(draft)
            session.drawCapturedSignatures(client: client, technician: technician)
        }
        return dest
    }

    private static func refreshSignatures(draft: JobDraft, folder: URL, logo: UIImage?) throws {
        _ = try writeSignatures(draft: draft, folder: folder, logo: logo)
    }

    private static func clientImage(_ folder: URL) -> UIImage? {
        UIImage(contentsOfFile: folder.appendingPathComponent(JobStore.clientSignature).path)
    }

    private static func technicianImage(_ folder: URL) -> UIImage? {
        UIImage(contentsOfFile: folder.appendingPathComponent(JobStore.technicianSignature).path)
    }
}

private enum PdfError: LocalizedError {
    case tooLong
    case emptyEquipment
    case emptySummary
    var errorDescription: String? {
        switch self {
        case .tooLong: return "This PDF would be more than 40 pages. Shorten the notes and try again."
        case .emptyEquipment: return equipmentEmptyMessage
        case .emptySummary: return summaryEmptyMessage
        }
    }
}

private final class PdfPainter {
    let pageWidth: CGFloat = 612
    let pageHeight: CGFloat = 792
    let margin: CGFloat = 40
    let bodyLine: CGFloat = 15
    let valueLine: CGFloat = 17
    let minLines = 2
    let logo: UIImage?

    private var context: UIGraphicsPDFRendererContext?
    private var pageNumber = 0
    private var pageTotal = 0
    var y: CGFloat = 0
    private var overflow = false

    init(logo: UIImage?) { self.logo = logo }

    var bottom: CGFloat { pageHeight - margin - 8 }
    func contentWidth() -> CGFloat { pageWidth - margin * 2 }

    func render(to dest: URL, draw: (PdfPainter) -> Void) throws {
        pageTotal = 0
        _ = try pass(draw: draw)
        if overflow { throw PdfError.tooLong }
        pageTotal = max(pageNumber, 1)
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: pageWidth, height: pageHeight))
        let tmp = dest.deletingLastPathComponent().appendingPathComponent(dest.lastPathComponent + ".tmp")
        try FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
        resetPage()
        try renderer.writePDF(to: tmp) { ctx in
            context = ctx
            draw(self)
            if pageNumber > 0 { drawFooter() }
        }
        if overflow {
            try? FileManager.default.removeItem(at: tmp)
            throw PdfError.tooLong
        }
        if FileManager.default.fileExists(atPath: dest.path) {
            let newData = try Data(contentsOf: tmp)
            do {
                _ = try FileManager.default.replaceItemAt(dest, withItemAt: tmp)
            } catch {
                if FileManager.default.fileExists(atPath: dest.path) {
                    throw error
                }
                try newData.write(to: dest)
                if FileManager.default.fileExists(atPath: tmp.path) {
                    try? FileManager.default.removeItem(at: tmp)
                }
            }
        } else {
            try FileManager.default.moveItem(at: tmp, to: dest)
        }
    }

    private func pass(draw: (PdfPainter) -> Void) throws -> Int {
        resetPage()
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: pageWidth, height: pageHeight))
        let sink = FileManager.default.temporaryDirectory.appendingPathComponent("cravey-pages-\(UUID().uuidString).pdf")
        try renderer.writePDF(to: sink) { ctx in
            context = ctx
            draw(self)
            if pageNumber > 0 { drawFooter() }
        }
        try? FileManager.default.removeItem(at: sink)
        return pageNumber
    }

    private func resetPage() {
        pageNumber = 0
        y = 0
        overflow = false
        bannerHook = nil
        context = nil
    }

    func newPage() {
        if pageNumber > 0 { drawFooter() }
        if pageNumber >= 40 {
            overflow = true
            return
        }
        context?.beginPage()
        pageNumber += 1
        drawWatermark()
        let first = pageNumber == 1
        y = drawBannerStored(first: first)
    }

    func ensure(_ height: CGFloat) {
        if context == nil || y + height > bottom { newPage() }
    }

    private func drawBannerStored(first: Bool) -> CGFloat {
        // The banner is drawn by the caller on the first line of each page via the closure set below.
        bannerHook?(first) ?? margin
    }

    var bannerHook: ((Bool) -> CGFloat)?

    func drawBanner(title: String, shortTitle: String, draft: JobDraft, firstPage: Bool) {
        bannerHook = { [weak self] first in
            guard let self else { return 40 }
            return self.paintBanner(title: title, shortTitle: shortTitle, draft: draft, firstPage: first)
        }
        if firstPage, pageNumber == 1 {
            y = paintBanner(title: title, shortTitle: shortTitle, draft: draft, firstPage: true)
        }
    }

    private func paintBanner(title: String, shortTitle: String, draft: JobDraft, firstPage: Bool) -> CGFloat {
        let workOrder = draft.workOrder.isEmpty ? draft.folderName : draft.workOrder
        if !firstPage {
            fill(CGRect(x: 0, y: 0, width: pageWidth, height: 44), color: navy)
            fill(CGRect(x: 0, y: 44, width: pageWidth, height: 4), color: rust)
            let textLeft = drawHeaderMark(bannerBottom: 48, logoHeight: 32)
            let who = [draft.customerName, draft.cityState].filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.joined(separator: " · ")
            let line = [workOrder, shortTitle, who].filter { !$0.isEmpty }.joined(separator: "  ·  ")
            let fitted = TextLayout.ellipsize(line, maxWidth: pageWidth - margin - textLeft) { measure($0, font: continuedFont) }
            draw(fitted, x: textLeft, baseline: 28, font: continuedFont, color: .white)
            return 64
        }
        fill(CGRect(x: 0, y: 0, width: pageWidth, height: 78), color: navy)
        fill(CGRect(x: 0, y: 78, width: pageWidth, height: 4), color: rust)
        let textLeft = drawHeaderMark(bannerBottom: 82, logoHeight: 58)
        let right = pageWidth - margin
        let orderLabel = "WORK ORDER"
        let labelWidth = measure(orderLabel, font: continuedFont)
        let wo = TextLayout.ellipsize(workOrder, maxWidth: 200) { measure($0, font: workOrderFont) }
        let woWidth = measure(wo, font: workOrderFont)
        let clusterLeft = right - (labelWidth + 8 + woWidth)
        let titleMax = max(48, clusterLeft - textLeft - 12)
        let fittedTitle = TextLayout.ellipsize(title, maxWidth: titleMax) { measure($0, font: titleFont) }
        draw(fittedTitle, x: textLeft, baseline: 36, font: titleFont, color: .white)
        draw(orderLabel, x: clusterLeft, baseline: 38, font: continuedFont, color: .white)
        draw(wo, x: clusterLeft + labelWidth + 8, baseline: 38, font: workOrderFont, color: .white)
        if !draft.reportDate.isEmpty {
            let date = TextLayout.ellipsize(draft.reportDate, maxWidth: 200) { measure($0, font: dateFont) }
            let dateWidth = measure(date, font: dateFont)
            draw(date, x: right - dateWidth, baseline: 60, font: dateFont, color: dateColor)
        }
        return 98
    }

    private func drawHeaderMark(bannerBottom: CGFloat, logoHeight: CGFloat) -> CGFloat {
        guard let logo, logo.size.height > 0 else { return margin }
        let logoWidth = logoHeight * logo.size.width / logo.size.height
        let plateRight = 10 + logoWidth + 12
        fill(CGRect(x: 0, y: 0, width: plateRight, height: bannerBottom), color: .white)
        logo.draw(in: CGRect(x: 10, y: (bannerBottom - logoHeight) / 2, width: logoWidth, height: logoHeight))
        return plateRight + 14
    }

    func drawInfoGrid(_ draft: JobDraft) {
        drawInfoPairs([
            ("City & state", draft.cityState),
            ("Customer", draft.customerName),
            ("Address", draft.customerAddress),
            ("Technician 1", draft.technician1),
            ("Technician 2", draft.technician2),
        ])
    }

    /// A boxed list of "label, value" rows. A blank value prints as a line to write on.
    func drawInfoPairs(_ rows: [(String, String)]) {
        let labelWidth: CGFloat = 118
        let valueWidth = contentWidth() - labelWidth - 16
        let heights: [CGFloat] = rows.map { _, value in
            let lines = value.trimmingCharacters(in: .whitespaces).isEmpty
                ? 1
                : TextLayout.fieldLineCount(value, maxWidth: valueWidth, minLines: 1) { measure($0, font: valueFont) }
            return max(26, CGFloat(lines) * valueLine + 8)
        }
        let height = heights.reduce(0, +) + 8
        ensure(height)
        let top = y
        let left = margin
        let right = pageWidth - margin
        fill(CGRect(x: left, y: top, width: right - left, height: height), color: card)
        stroke(CGRect(x: left, y: top, width: right - left, height: height), color: line)
        var rowY = top + 4
        for (index, row) in rows.enumerated() {
            let rowHeight = heights[index]
            let baseline = rowY + 16
            draw(row.0, x: left + 10, baseline: baseline, font: labelFont, color: muted)
            let valueX = left + labelWidth
            if row.1.trimmingCharacters(in: .whitespaces).isEmpty {
                rule(from: CGPoint(x: valueX, y: baseline + 3), to: CGPoint(x: valueX + 180, y: baseline + 3))
            } else {
                let lines = TextLayout.wrap(row.1, maxWidth: valueWidth) { measure($0, font: valueFont) }
                var lineY = baseline
                for line in lines {
                    draw(line, x: valueX, baseline: lineY, font: valueFont, color: ink)
                    lineY += valueLine
                }
            }
            rowY += rowHeight
            if index < rows.count - 1 {
                rule(from: CGPoint(x: left, y: rowY), to: CGPoint(x: right, y: rowY), color: line)
            }
        }
        y = top + height + 16
    }

    func drawKicker(_ text: String) {
        ensure(22)
        draw(text, x: margin, baseline: y + 11, font: kickerFont, color: rust, kern: 0.8)
        y += 18
    }

    /// Plain wrapped text under a heading. It carries on to the next page when it runs out of
    /// room. With nothing typed, `blankLines` lines are left to write on, like a paper form.
    func drawParagraph(_ text: String, blankLines: Int = 0) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var lines: [String] = []
        for block in trimmed.components(separatedBy: "\n") where !block.trimmingCharacters(in: .whitespaces).isEmpty {
            lines += TextLayout.wrap(block, maxWidth: contentWidth()) { measure($0, font: valueFont) }
        }
        let total = trimmed.isEmpty ? blankLines : lines.count
        if total == 0 { return }
        for index in 0..<total {
            if y + valueLine > bottom { newPage() }
            let baseline = y + valueFont.pointSize
            if index < lines.count {
                draw(lines[index], x: margin, baseline: baseline, font: valueFont, color: ink)
            } else {
                rule(from: CGPoint(x: margin, y: baseline + 2), to: CGPoint(x: pageWidth - margin, y: baseline + 2))
            }
            y += valueLine
        }
        y += 8
    }

    func drawSubLabel(_ text: String) {
        ensure(16 + valueLine)
        draw(text, x: margin, baseline: y + 10, font: labelFont, color: muted)
        y += 16
    }

    func drawRoomTable(_ rooms: [SummaryRoom]) {
        let left = margin
        let width = contentWidth()
        let columns = [width * 0.46, width * 0.22, width * 0.16, width * 0.16]
        let labels = ["ROOM", "MEASURED", "DESIGN", "COOLING"]
        drawTableHeader(left: left, columns: columns, labels: labels)
        for (index, room) in rooms.enumerated() {
            let texts = [
                room.room,
                SummaryTotals.measuredCell(room.measured),
                room.design.trimmingCharacters(in: .whitespaces),
                room.cooling.trimmingCharacters(in: .whitespaces),
            ]
            let wrapped = zip(texts, columns).map { text, column in
                text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? []
                    : TextLayout.wrap(text, maxWidth: column - 12) { measure($0, font: bodyFont) }
            }
            let total = max(1, wrapped.map(\.count).max() ?? 1)
            drawRow(left: left, columns: columns, wrapped: wrapped, totalLines: total, shaded: index % 2 == 1, labels: labels, ruleBlanks: false)
        }
    }

    func drawEquipmentTable(_ rows: [EquipmentItem]) {
        let left = margin
        let width = contentWidth()
        let columns = [width * 0.40, width * 0.22, width * 0.38]
        drawTableHeader(left: left, columns: columns, labels: ["EQUIPMENT USED", "DURATION", "NOTES"])
        for (index, item) in rows.enumerated() {
            let texts = [item.equipment, item.duration, item.notes]
            let wrapped = zip(texts, columns).map { text, column in
                text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? []
                    : TextLayout.wrap(text, maxWidth: column - 12) { measure($0, font: bodyFont) }
            }
            let total = texts.indices.map { column in
                TextLayout.fieldLineCount(texts[column], maxWidth: columns[column] - 12, minLines: minLines) {
                    measure($0, font: bodyFont)
                }
            }.max() ?? minLines
            drawRow(left: left, columns: columns, wrapped: wrapped, totalLines: total, shaded: index % 2 == 1)
        }
    }

    func drawReportPhotos(_ photos: [ReportPhoto], folder: URL, heading: String = "PHOTOS", cleaned: Bool = true) {
        let ready = (cleaned ? cleanedReportPhotos(photos) : photos).filter {
            FileManager.default.fileExists(atPath: folder.appendingPathComponent("Photos/\($0.fileName)").path)
        }
        if ready.isEmpty { return }
        drawKicker(heading)
        let cell = (contentWidth() - 12) / 2
        let frameH = cell * 0.75
        var index = 0
        while index < ready.count {
            let row = Array(ready[index..<min(index + 2, ready.count)])
            ensure(frameH + 48)
            let top = y
            for (offset, photo) in row.enumerated() {
                let left = margin + CGFloat(offset) * (cell + 12)
                if let image = UIImage(contentsOfFile: folder.appendingPathComponent("Photos/\(photo.fileName)").path) {
                    let fitted = image.fitted(longEdge: 1200)
                    fitted.draw(in: CGRect(x: left, y: top, width: cell, height: frameH))
                }
                var textY = top + frameH + 14
                if let tag = photo.tag {
                    draw(tag, x: left, baseline: textY, font: labelFont, color: ink)
                    textY += 12
                }
                let caption = sanitizeReportCaption(photo.caption)
                if !caption.isEmpty {
                    draw(caption, x: left, baseline: textY, font: labelFont, color: ink)
                }
            }
            y = top + frameH + 48
            index += 2
        }
    }

    func drawWorkTable(_ draft: JobDraft) {
        let left = margin
        let width = contentWidth()
        let columns = [width * 0.40, width * 0.30, width * 0.30]
        drawTableHeader(left: left, columns: columns)
        for (index, problem) in draft.problems.enumerated() {
            let texts = [problem.complaint, problem.notes, problem.solution]
            let wrapped = zip(texts, columns).map { text, column in
                text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? []
                    : TextLayout.wrap(text, maxWidth: column - 12) { measure($0, font: bodyFont) }
            }
            let total = texts.indices.map { column in
                TextLayout.fieldLineCount(texts[column], maxWidth: columns[column] - 12, minLines: minLines) {
                    measure($0, font: bodyFont)
                }
            }.max() ?? minLines
            drawRow(left: left, columns: columns, wrapped: wrapped, totalLines: total, shaded: index % 2 == 1)
        }
    }

    func drawRewriteItem(number: Int, part: String, reason: String, details: String, showDivider: Bool) {
        ensure(48)
        fill(CGRect(x: margin, y: y + 2, width: 4, height: 14), color: rust)
        draw("Item \(number)", x: margin + 12, baseline: y + 14, font: valueFont, color: ink)
        y += 24
        drawField("PART/MATERIAL", part)
        drawField("ISSUE/PROBLEM", reason)
        drawField("DETAILS/MEASUREMENTS/NOTES", details)
        y += 8
        if showDivider, y + 8 < bottom {
            rule(from: CGPoint(x: margin, y: y), to: CGPoint(x: pageWidth - margin, y: y), color: line)
            y += 14
        }
    }

    func drawSignature(note: String?, signatureLabel: String, date: String) {
        let noteLines = note.map { TextLayout.wrap($0, maxWidth: contentWidth()) { measure($0, font: bodyFont) } } ?? []
        let block = 36 + CGFloat(noteLines.count) * bodyLine + 56
        if y + block + 12 > bottom {
            newPage()
            if pageNumber > 1 { y = max(y, pageHeight * 0.46) }
        } else {
            y += 12
        }
        let left = margin
        rule(from: CGPoint(x: left, y: y), to: CGPoint(x: pageWidth - margin, y: y), color: line)
        y += 22
        for line in noteLines {
            draw(line, x: left, baseline: y, font: bodyFont, color: ink)
            y += bodyLine
        }
        if !noteLines.isEmpty { y += 16 }
        draw(signatureLabel, x: left, baseline: y, font: labelFont, color: muted)
        y += 28
        let lineY = y
        inkLine(from: CGPoint(x: left, y: lineY), to: CGPoint(x: left + 230, y: lineY))
        let dateLabel = date.isEmpty ? "Date" : "Date  \(date)"
        let dateText = TextLayout.ellipsize(dateLabel, maxWidth: max(80, pageWidth - margin - (left + 260))) {
            measure($0, font: bodyFont)
        }
        draw(dateText, x: left + 260, baseline: lineY - 3, font: bodyFont, color: ink)
        if date.isEmpty {
            inkLine(from: CGPoint(x: left + 292, y: lineY), to: CGPoint(x: left + 430, y: lineY))
        }
        y = lineY + 18
    }

    private func drawField(_ label: String, _ text: String) {
        let width = contentWidth()
        let lines = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? []
            : TextLayout.wrap(text, maxWidth: width) { measure($0, font: valueFont) }
        let total = TextLayout.fieldLineCount(text, maxWidth: width, minLines: minLines) { measure($0, font: valueFont) }
        ensure(16 + valueLine)
        draw(label, x: margin, baseline: y + 11, font: labelFont, color: muted)
        y += 16
        var drawn = 0
        while drawn < total {
            if y + valueLine > bottom { newPage() }
            let room = max(1, Int((bottom - y) / valueLine))
            let take = min(room, total - drawn)
            var baseline = y + valueFont.pointSize
            for index in drawn..<(drawn + take) {
                let line = index < lines.count ? lines[index] : ""
                if line.trimmingCharacters(in: .whitespaces).isEmpty {
                    rule(from: CGPoint(x: margin, y: baseline + 2), to: CGPoint(x: pageWidth - margin, y: baseline + 2))
                } else {
                    draw(line, x: margin, baseline: baseline, font: valueFont, color: ink)
                }
                baseline += valueLine
            }
            y += CGFloat(take) * valueLine
            drawn += take
        }
        y += 8
    }

    private func drawTableHeader(left: CGFloat, columns: [CGFloat], labels: [String] = ["COMPLAINT / PROBLEM", "NOTES", "SOLUTION"]) {
        let height: CGFloat = 22
        ensure(height + bodyLine)
        let top = y
        let right = left + columns.reduce(0, +)
        fill(CGRect(x: left, y: top, width: right - left, height: height), color: navy)
        var x = left
        for (index, label) in labels.enumerated() {
            let fitted = TextLayout.ellipsize(label, maxWidth: columns[index] - 10) { measure($0, font: tableHeaderFont) }
            draw(fitted, x: x + 6, baseline: top + 15, font: tableHeaderFont, color: .white, kern: 0.3)
            x += columns[index]
        }
        y = top + height
    }

    private func drawRow(
        left: CGFloat,
        columns: [CGFloat],
        wrapped: [[String]],
        totalLines: Int,
        shaded: Bool,
        labels: [String]? = nil,
        ruleBlanks: Bool = true
    ) {
        var drawn = 0
        while drawn < totalLines {
            if y + 8 + bodyLine > bottom {
                newPage()
                if let labels {
                    drawTableHeader(left: left, columns: columns, labels: labels)
                } else {
                    drawTableHeader(left: left, columns: columns)
                }
            }
            let room = max(1, Int((bottom - y - 8) / bodyLine))
            let take = min(room, totalLines - drawn)
            let rowHeight = CGFloat(take) * bodyLine + 8
            let top = y
            let right = left + columns.reduce(0, +)
            if shaded {
                fill(CGRect(x: left, y: top, width: right - left, height: rowHeight), color: band)
            }
            var x = left
            for (index, lines) in wrapped.enumerated() {
                var baseline = top + 4 + bodyFont.ascender
                for lineIndex in drawn..<(drawn + take) {
                    let line = lineIndex < lines.count ? lines[lineIndex] : ""
                    if line.trimmingCharacters(in: .whitespaces).isEmpty {
                        if ruleBlanks {
                            rule(from: CGPoint(x: x + 6, y: baseline + 2), to: CGPoint(x: x + columns[index] - 6, y: baseline + 2))
                        }
                    } else {
                        draw(line, x: x + 6, baseline: baseline, font: bodyFont, color: ink)
                    }
                    baseline += bodyLine
                }
                x += columns[index]
            }
            stroke(CGRect(x: left, y: top, width: right - left, height: rowHeight), color: line)
            var divider = left
            for index in 0..<(columns.count - 1) {
                divider += columns[index]
                rule(from: CGPoint(x: divider, y: top), to: CGPoint(x: divider, y: top + rowHeight), color: line)
            }
            y = top + rowHeight
            drawn += take
        }
    }

    private func drawWatermark() {
        guard let logo, logo.size.width > 0 else { return }
        let targetWidth = pageWidth * 0.62
        let targetHeight = targetWidth * logo.size.height / logo.size.width
        let rect = CGRect(
            x: (pageWidth - targetWidth) / 2,
            y: (pageHeight - targetHeight) / 2 + pageHeight * 0.04,
            width: targetWidth,
            height: targetHeight
        )
        logo.draw(in: rect, blendMode: .normal, alpha: 100.0 / 255.0)
    }

    func drawCapturedSignatures(client: UIImage?, technician: UIImage?) {
        guard client != nil || technician != nil else { return }
        drawKicker("SIGNATURES")
        drawSignatureImage("Client signature – Verify work was completed", image: client)
        drawSignatureImage("Technician signature", image: technician)
    }

    func drawChecklist(_ items: [ChecklistItem]) {
        let lines = items.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        drawKicker("CHECKLIST")
        ensure(22)
        draw(checklistProgress(lines), x: margin, baseline: y + 14, font: bodyFont, color: ink)
        y += 26
        for item in lines {
            drawCheckedRow(item.text, checked: item.done)
        }
    }

    func drawMaterials(_ file: MaterialsFile) {
        let items = file.items.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        drawKicker("MATERIALS")
        if items.isEmpty {
            ensure(20)
            draw("No materials listed.", x: margin, baseline: y + 14, font: bodyFont, color: ink)
            y += 24
        } else {
            for item in items {
                drawCheckedRow(item.text, checked: item.picked)
            }
            y += 6
        }
        drawKicker("SPECIAL NOTES")
        let notes = file.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let width = contentWidth()
        let wrapped = notes.isEmpty ? [] : TextLayout.wrap(notes, maxWidth: width) { measure($0, font: valueFont) }
        let total = TextLayout.fieldLineCount(notes, maxWidth: width, minLines: minLines) { measure($0, font: valueFont) }
        var drawn = 0
        while drawn < total {
            if y + valueLine > bottom { newPage() }
            let room = max(1, Int((bottom - y) / valueLine))
            let take = min(room, total - drawn)
            var baseline = y + valueFont.ascender
            for index in drawn..<(drawn + take) {
                let line = index < wrapped.count ? wrapped[index] : ""
                if line.trimmingCharacters(in: .whitespaces).isEmpty {
                    rule(from: CGPoint(x: margin, y: baseline + 2), to: CGPoint(x: pageWidth - margin, y: baseline + 2))
                } else {
                    draw(line, x: margin, baseline: baseline, font: valueFont, color: ink)
                }
                baseline += valueLine
            }
            y += CGFloat(take) * valueLine
            drawn += take
        }
        y += 8
    }

    private func drawSignatureImage(_ label: String, image: UIImage?) {
        let boxHeight: CGFloat = 108
        ensure(20 + boxHeight)
        draw(label, x: margin, baseline: y + 12, font: labelFont, color: muted)
        y += 18
        let left = margin
        let top = y
        let right = pageWidth - margin
        fill(CGRect(x: left, y: top, width: right - left, height: boxHeight), color: .white)
        stroke(CGRect(x: left, y: top, width: right - left, height: boxHeight), color: line)
        if let image, image.size.width > 0, image.size.height > 0 {
            let maxW = right - left - 16
            let maxH = boxHeight - 16
            let scale = min(maxW / image.size.width, maxH / image.size.height)
            let width = image.size.width * scale
            let height = image.size.height * scale
            let imageLeft = left + (right - left - width) / 2
            let imageTop = top + (boxHeight - height) / 2
            image.draw(in: CGRect(x: imageLeft, y: imageTop, width: width, height: height))
        }
        y = top + boxHeight + 14
    }

    private func drawCheckedRow(_ text: String, checked: Bool) {
        let box: CGFloat = 12
        let textLeft = margin + box + 8
        let textWidth = pageWidth - margin - textLeft
        let lines = TextLayout.wrap(text, maxWidth: textWidth) { measure($0, font: valueFont) }
        let shown = lines.isEmpty ? [text] : lines
        let height = max(box + 8, CGFloat(shown.count) * valueLine + 6)
        ensure(height)
        let top = y + 2
        stroke(CGRect(x: margin, y: top, width: box, height: box), color: line)
        if checked {
            inkLine(from: CGPoint(x: margin + 2, y: top + 6), to: CGPoint(x: margin + 5, y: top + 10))
            inkLine(from: CGPoint(x: margin + 5, y: top + 10), to: CGPoint(x: margin + 10, y: top + 3))
        }
        var baseline = top + valueFont.ascender
        for line in shown {
            draw(line, x: textLeft, baseline: baseline, font: valueFont, color: ink)
            baseline += valueLine
        }
        y += height
    }

    private func drawFooter() {
        let label = pageNumberLabel(page: pageNumber, total: pageTotal)
        let width = measure(label, font: footerFont)
        draw(label, x: (pageWidth - width) / 2, baseline: pageHeight - 24, font: footerFont, color: muted)
        draw("The Cravey App", x: margin, baseline: pageHeight - 24, font: footerFont, color: muted)
    }

    private func draw(_ text: String, x: CGFloat, baseline: CGFloat, font: UIFont, color: UIColor, kern: CGFloat = 0) {
        let top = baseline - font.ascender
        var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        if kern != 0 { attributes[.kern] = kern }
        (text as NSString).draw(at: CGPoint(x: x, y: top), withAttributes: attributes)
    }

    private func measure(_ text: String, font: UIFont) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: font]).width
    }

    private func fill(_ rect: CGRect, color: UIColor) {
        color.setFill()
        UIRectFill(rect)
    }

    private func stroke(_ rect: CGRect, color: UIColor) {
        color.setStroke()
        let path = UIBezierPath(rect: rect)
        path.lineWidth = 0.9
        path.stroke()
    }

    private func rule(from start: CGPoint, to end: CGPoint, color: UIColor = UIColor(red: 176 / 255, green: 168 / 255, blue: 154 / 255, alpha: 1)) {
        color.setStroke()
        let path = UIBezierPath()
        path.move(to: start)
        path.addLine(to: end)
        path.lineWidth = 0.7
        path.stroke()
    }

    private func inkLine(from start: CGPoint, to end: CGPoint) {
        ink.setStroke()
        let path = UIBezierPath()
        path.move(to: start)
        path.addLine(to: end)
        path.lineWidth = 1
        path.stroke()
    }

    private let navy = UIColor(red: 31 / 255, green: 58 / 255, blue: 77 / 255, alpha: 1)
    private let rust = UIColor(red: 110 / 255, green: 46 / 255, blue: 28 / 255, alpha: 1)
    private let ink = UIColor(red: 28 / 255, green: 25 / 255, blue: 21 / 255, alpha: 1)
    private let muted = UIColor(red: 90 / 255, green: 84 / 255, blue: 74 / 255, alpha: 1)
    private let line = UIColor(red: 196 / 255, green: 188 / 255, blue: 174 / 255, alpha: 1)
    private let band = UIColor(red: 244 / 255, green: 240 / 255, blue: 232 / 255, alpha: 1)
    private let card = UIColor(red: 255 / 255, green: 252 / 255, blue: 248 / 255, alpha: 1)
    private let dateColor = UIColor(red: 232 / 255, green: 224 / 255, blue: 214 / 255, alpha: 1)

    private var titleFont: UIFont { .boldSystemFont(ofSize: 18) }
    private var workOrderFont: UIFont { .boldSystemFont(ofSize: 16) }
    private var dateFont: UIFont { .systemFont(ofSize: 10) }
    private var continuedFont: UIFont { .boldSystemFont(ofSize: 12) }
    private var kickerFont: UIFont { .boldSystemFont(ofSize: 9) }
    private var labelFont: UIFont { .boldSystemFont(ofSize: 9) }
    private var bodyFont: UIFont { .systemFont(ofSize: 11) }
    private var valueFont: UIFont { .systemFont(ofSize: 12) }
    private var tableHeaderFont: UIFont { .boldSystemFont(ofSize: 8.5) }
    private var footerFont: UIFont { .systemFont(ofSize: 8) }
}

enum WeeklyPdf {
    static func write(schedule: Bool, planner: PlannerFile, jobs: [JobSummary], store: JobStore, logo: UIImage?) throws -> URL {
        let dest = SupportFiles.caches().appendingPathComponent(schedule ? "WeeklySchedule.pdf" : "WeeklyMaterials.pdf")
        let page = CGRect(x: 0, y: 0, width: 612, height: 792)
        let renderer = UIGraphicsPDFRenderer(bounds: page)
        let body = UIFont.systemFont(ofSize: 11)
        let head = UIFont.boldSystemFont(ofSize: 16)
        try renderer.writePDF(to: dest) { ctx in
            ctx.beginPage()
            UIColor(red: 31 / 255, green: 58 / 255, blue: 77 / 255, alpha: 1).setFill()
            ctx.cgContext.fill(CGRect(x: 0, y: 0, width: 612, height: 78))
            UIColor(red: 110 / 255, green: 46 / 255, blue: 28 / 255, alpha: 1).setFill()
            ctx.cgContext.fill(CGRect(x: 0, y: 78, width: 612, height: 4))
            let title = schedule ? "Weekly schedule" : "Weekly materials"
            (title as NSString).draw(at: CGPoint(x: 40, y: 28), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 18), .foregroundColor: UIColor.white])
            var y: CGFloat = 110
            func line(_ text: String, bold: Bool = false) {
                if y > 740 {
                    ("Page" as NSString).draw(at: CGPoint(x: 500, y: 760), withAttributes: [.font: UIFont.systemFont(ofSize: 8)])
                    ctx.beginPage()
                    y = 48
                }
                (text as NSString).draw(at: CGPoint(x: 40, y: y), withAttributes: [.font: bold ? head : body, .foregroundColor: UIColor.black])
                y += bold ? 22 : 16
            }
            for day in PlanDay.allCases {
                line(day.label, bold: true)
                let items = planner.entries.filter { PlanDay.fromStored($0.day) == day }
                if items.isEmpty { line(schedule ? "Nothing planned" : "Nothing planned") }
                for entry in items {
                    let job = jobs.first { sameWorkOrder($0.workOrder, entry.workOrder) }
                    if schedule {
                        let who = [job?.customerName, job?.customerAddress].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
                        line("\(entry.workOrder)  \(who)")
                        if let phone = job.flatMap({ storeDraftPhone(store, $0.folder) }), !phone.isEmpty {
                            line(phone)
                        }
                    } else {
                        line(entry.workOrder)
                        if let folder = job?.folder {
                            let materials = store.readMaterials(folder: folder)
                            if materials.items.allSatisfy({ $0.text.trimmingCharacters(in: .whitespaces).isEmpty }) {
                                line("No materials listed")
                            }
                            for item in materials.items where !item.text.trimmingCharacters(in: .whitespaces).isEmpty {
                                line((item.picked ? "☑ " : "☐ ") + item.text)
                            }
                            if !materials.notes.isEmpty { line(materials.notes) }
                        } else {
                            line("No job started yet")
                        }
                    }
                }
            }
            if !schedule == false {
                let waiting = planner.entries.filter { PlanDay.fromStored($0.day) == nil }
                if !waiting.isEmpty {
                    line("Not scheduled yet", bold: true)
                    for entry in waiting { line(entry.workOrder) }
                }
            }
            _ = logo
        }
        return dest
    }

    private static func storeDraftPhone(_ store: JobStore, _ folder: URL) -> String? {
        (try? store.read(folder: folder))?.customerPhone
    }
}

// MARK: - Weekly report PDF

struct ReportJobLine {
    var number: Int
    var workOrder: String
    var customer: String
    var place: String
    var days: String
    var dates: String
    var work: [String]
    var onMap: Bool
}

struct ReportReceiptLine {
    var date: String
    var vendor: String
    var category: String
    var amountCents: Int?
}

struct ReportReceiptGroup {
    var workOrder: String
    var customer: String
    var receipts: [ReportReceiptLine]
}

struct WeeklyReportModel {
    var range: String
    var generated: String
    var technicians: String?
    var jobs: [ReportJobLine]
    var notes: String
    var receipts: [ReportReceiptGroup]
}

/// Weekly report: work orders and days with the work under each, a map with numbered pins,
/// notes only when written, then that week's receipts. Same layout as the Android PDF.
enum WeeklyReportPdf {
    static func write(_ model: WeeklyReportModel, map: UIImage?, fileName: String, logo: UIImage?) throws -> URL {
        let dest = SupportFiles.caches().appendingPathComponent(fileName)
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 612, height: 792))
        try renderer.writePDF(to: dest) { ctx in
            Drawing(ctx: ctx, model: model, map: map, logo: logo).all()
        }
        return dest
    }

    private final class Drawing {
        let ctx: UIGraphicsPDFRendererContext
        let model: WeeklyReportModel
        let map: UIImage?
        let logo: UIImage?
        var y: CGFloat = 0
        var page = 0
        let left: CGFloat = 40
        let right: CGFloat = 572
        let bottom: CGFloat = 744
        let line: CGFloat = 15

        let navy = UIColor(red: 31 / 255, green: 58 / 255, blue: 77 / 255, alpha: 1)
        let rust = UIColor(red: 110 / 255, green: 46 / 255, blue: 28 / 255, alpha: 1)
        let ink = UIColor(red: 28 / 255, green: 25 / 255, blue: 21 / 255, alpha: 1)
        let muted = UIColor(red: 90 / 255, green: 84 / 255, blue: 74 / 255, alpha: 1)
        let rule = UIColor(red: 176 / 255, green: 168 / 255, blue: 154 / 255, alpha: 1)
        let band = UIColor(red: 244 / 255, green: 240 / 255, blue: 232 / 255, alpha: 1)

        var body: [NSAttributedString.Key: Any] { [.font: UIFont.systemFont(ofSize: 11), .foregroundColor: ink] }
        var bold: [NSAttributedString.Key: Any] { [.font: UIFont.boldSystemFont(ofSize: 11), .foregroundColor: ink] }
        var big: [NSAttributedString.Key: Any] { [.font: UIFont.boldSystemFont(ofSize: 12), .foregroundColor: ink] }
        var kicker: [NSAttributedString.Key: Any] { [.font: UIFont.boldSystemFont(ofSize: 9), .foregroundColor: rust, .kern: 0.7] }
        var header: [NSAttributedString.Key: Any] { [.font: UIFont.boldSystemFont(ofSize: 8.5), .foregroundColor: UIColor.white] }
        var italic: [NSAttributedString.Key: Any] { [.font: UIFont.italicSystemFont(ofSize: 9), .foregroundColor: muted] }

        let colNumber: CGFloat = 46
        let colOrder: CGFloat = 68
        let colCustomer: CGFloat = 158
        let colDays: CGFloat = 400

        init(ctx: UIGraphicsPDFRendererContext, model: WeeklyReportModel, map: UIImage?, logo: UIImage?) {
            self.ctx = ctx
            self.model = model
            self.map = map
            self.logo = logo
        }

        func all() {
            newPage()
            if let techs = model.technicians {
                draw(techs, at: left, big)
                y += 24
            }
            jobs()
            mapBlock()
            if !model.notes.isEmpty {
                y += 10
                kickerLine("NOTES")
                for paragraph in model.notes.components(separatedBy: "\n") where !paragraph.trimmingCharacters(in: .whitespaces).isEmpty {
                    for text in wrap(paragraph, width: right - left, body) {
                        room(line)
                        draw(text, at: left, body)
                        y += line
                    }
                    y += 4
                }
            }
            receipts()
            footer()
        }

        // MARK: pages

        func newPage() {
            if page > 0 { footer() }
            ctx.beginPage()
            page += 1
            let first = page == 1
            let height: CGFloat = first ? 78 : 44
            navy.setFill()
            ctx.cgContext.fill(CGRect(x: 0, y: 0, width: 612, height: height))
            rust.setFill()
            ctx.cgContext.fill(CGRect(x: 0, y: height, width: 612, height: 4))
            var textLeft: CGFloat = left
            if let logo, logo.size.height > 0 {
                let logoHeight: CGFloat = first ? 58 : 32
                let logoWidth = logoHeight * logo.size.width / logo.size.height
                UIColor.white.setFill()
                ctx.cgContext.fill(CGRect(x: 0, y: 0, width: 10 + logoWidth + 12, height: height + 4))
                logo.draw(in: CGRect(x: 10, y: (height + 4 - logoHeight) / 2, width: logoWidth, height: logoHeight))
                textLeft = 10 + logoWidth + 12 + 14
            }
            let white: [NSAttributedString.Key: Any] = [.font: UIFont.boldSystemFont(ofSize: first ? 18 : 12), .foregroundColor: UIColor.white]
            if first {
                ("Weekly report" as NSString).draw(at: CGPoint(x: textLeft, y: 14), withAttributes: white)
                (model.range as NSString).draw(at: CGPoint(x: textLeft, y: 38), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 12), .foregroundColor: UIColor.white])
                (model.generated as NSString).draw(at: CGPoint(x: textLeft, y: 57), withAttributes: [.font: UIFont.systemFont(ofSize: 10), .foregroundColor: UIColor(white: 0.9, alpha: 1)])
                y = 98
            } else {
                ("Weekly report  \u{00B7}  \(model.range)" as NSString).draw(at: CGPoint(x: textLeft, y: 15), withAttributes: white)
                y = 64
            }
        }

        func footer() {
            let text = "Page \(page)" as NSString
            let attributes: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 8), .foregroundColor: muted]
            text.draw(at: CGPoint(x: right - text.size(withAttributes: attributes).width, y: 760), withAttributes: attributes)
        }

        func room(_ height: CGFloat) {
            if y + height > bottom { newPage() }
        }

        func draw(_ text: String, at x: CGFloat, _ attributes: [NSAttributedString.Key: Any]) {
            (text as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: attributes)
        }

        func kickerLine(_ text: String) {
            room(18 + line)
            draw(text, at: left, kicker)
            y += 18
        }

        func wrap(_ text: String, width: CGFloat, _ attributes: [NSAttributedString.Key: Any]) -> [String] {
            var lines: [String] = []
            var current = ""
            for word in text.split(separator: " ", omittingEmptySubsequences: true).map(String.init) {
                let candidate = current.isEmpty ? word : current + " " + word
                if (candidate as NSString).size(withAttributes: attributes).width <= width || current.isEmpty {
                    current = candidate
                } else {
                    lines.append(current)
                    current = word
                }
            }
            if !current.isEmpty { lines.append(current) }
            return lines.isEmpty ? [""] : lines
        }

        // MARK: sections

        func tableHeader() {
            navy.setFill()
            ctx.cgContext.fill(CGRect(x: left, y: y, width: right - left, height: 22))
            let base = y + 6
            ("#" as NSString).draw(at: CGPoint(x: colNumber, y: base), withAttributes: header)
            ("WORK ORDER" as NSString).draw(at: CGPoint(x: colOrder, y: base), withAttributes: header)
            ("CUSTOMER / LOCATION" as NSString).draw(at: CGPoint(x: colCustomer, y: base), withAttributes: header)
            ("DAYS WORKED" as NSString).draw(at: CGPoint(x: colDays, y: base), withAttributes: header)
            y += 22
        }

        func jobs() {
            kickerLine("WORK ORDERS THIS WEEK")
            if model.jobs.isEmpty {
                draw("No jobs were added to this week.", at: left, body)
                y += line
                return
            }
            room(22 + 60)
            tableHeader()
            for job in model.jobs {
                let orderLines = wrap(job.workOrder, width: colCustomer - colOrder - 8, bold)
                let nameLines = wrap(job.customer.isEmpty ? "No customer name" : job.customer, width: colDays - colCustomer - 8, bold)
                let placeLines = job.place.isEmpty ? [] : wrap(job.place, width: colDays - colCustomer - 8, body)
                let dayLines = wrap(job.days, width: right - colDays - 6, bold)
                let dateLines = job.dates.isEmpty ? [] : wrap(job.dates, width: right - colDays - 6, body)
                let rowLines = max(orderLines.count, nameLines.count + placeLines.count, dayLines.count + dateLines.count)
                let rowHeight = CGFloat(rowLines) * line + 10
                let work = (job.work.isEmpty ? ["No work items written on this work order."] : job.work)
                    .flatMap { wrap($0, width: right - colOrder - 12, body) }
                if y + rowHeight + line + 6 > bottom {
                    newPage()
                    tableHeader()
                }
                band.setFill()
                ctx.cgContext.fill(CGRect(x: left, y: y, width: right - left, height: rowHeight))
                let top = y + 5
                ("\(job.number)" as NSString).draw(at: CGPoint(x: colNumber, y: top), withAttributes: bold)
                for (i, text) in orderLines.enumerated() {
                    (text as NSString).draw(at: CGPoint(x: colOrder, y: top + CGFloat(i) * line), withAttributes: bold)
                }
                for (i, text) in (nameLines + placeLines).enumerated() {
                    (text as NSString).draw(at: CGPoint(x: colCustomer, y: top + CGFloat(i) * line), withAttributes: i < nameLines.count ? bold : body)
                }
                for (i, text) in (dayLines + dateLines).enumerated() {
                    (text as NSString).draw(at: CGPoint(x: colDays, y: top + CGFloat(i) * line), withAttributes: i < dayLines.count ? bold : body)
                }
                y += rowHeight + 4
                for (index, text) in work.enumerated() {
                    if y + line > bottom {
                        newPage()
                        tableHeader()
                        draw("#\(job.number) \(job.workOrder) (continued)", at: colOrder, italic)
                        y += line
                    }
                    draw(text, at: colOrder + (index == 0 || text.hasPrefix("\u{2022}") ? 0 : 10), body)
                    y += line
                }
                rule.setStroke()
                let path = UIBezierPath()
                path.move(to: CGPoint(x: left, y: y + 3))
                path.addLine(to: CGPoint(x: right, y: y + 3))
                path.lineWidth = 0.7
                path.stroke()
                y += 8
            }
        }

        func mapBlock() {
            guard !model.jobs.isEmpty else { return }
            y += 10
            guard let map, map.size.width > 0 else {
                kickerLine("JOB LOCATIONS")
                draw("No job locations could be found for the map.", at: left, body)
                y += line
                return
            }
            let height = (right - left) * map.size.height / map.size.width
            room(18 + height + 10)
            draw("JOB LOCATIONS", at: left, kicker)
            y += 18
            let box = CGRect(x: left, y: y, width: right - left, height: height)
            map.draw(in: box)
            rule.setStroke()
            UIBezierPath(rect: box).stroke()
            y += height + 6
            let missing = model.jobs.filter { !$0.onMap }
            if !missing.isEmpty {
                let text = "Not on the map (address not found): " + missing.map { "#\($0.number) \($0.workOrder)" }.joined(separator: ", ")
                for part in wrap(text, width: right - left, body) {
                    room(line)
                    draw(part, at: left, body)
                    y += line
                }
            }
        }

        func receipts() {
            y += 10
            kickerLine("RECEIPTS THIS WEEK")
            let groups = model.receipts.filter { !$0.receipts.isEmpty }
            if groups.isEmpty {
                draw("No receipts were added to these jobs this week.", at: left, body)
                y += line
                return
            }
            let colVendor = left + 70
            let colCategory = left + 300
            var weekTotal = 0
            var anyAmount = false
            for group in groups {
                room(line * 3 + 8)
                draw([group.workOrder, group.customer].filter { !$0.isEmpty }.joined(separator: "  \u{00B7}  "), at: left, bold)
                y += line + 4
                var total = 0
                for receipt in group.receipts {
                    room(line)
                    draw(receipt.date, at: left, body)
                    draw(fit(receipt.vendor.isEmpty ? "Receipt" : receipt.vendor, colCategory - colVendor - 8), at: colVendor, body)
                    draw(fit(receipt.category, right - 80 - colCategory), at: colCategory, body)
                    let amount = receipt.amountCents.map(dollars) ?? "No amount"
                    draw(amount, at: right - (amount as NSString).size(withAttributes: body).width, body)
                    if let cents = receipt.amountCents {
                        total += cents
                        anyAmount = true
                    }
                    y += line
                }
                room(line + 6)
                let text = "Total \(dollars(total))"
                draw(text, at: right - (text as NSString).size(withAttributes: bold).width, bold)
                y += line + 8
                weekTotal += total
            }
            if anyAmount && groups.count > 1 {
                room(line + 8)
                ink.setStroke()
                let path = UIBezierPath()
                path.move(to: CGPoint(x: left, y: y))
                path.addLine(to: CGPoint(x: right, y: y))
                path.stroke()
                y += 3
                let text = "Week total \(dollars(weekTotal))"
                draw(text, at: right - (text as NSString).size(withAttributes: big).width, big)
                y += line + 8
            }
        }

        func fit(_ text: String, _ width: CGFloat) -> String {
            if (text as NSString).size(withAttributes: body).width <= width { return text }
            var cut = text
            while !cut.isEmpty && ((cut + "\u{2026}") as NSString).size(withAttributes: body).width > width { cut.removeLast() }
            return cut + "\u{2026}"
        }

        func dollars(_ cents: Int) -> String {
            let formatter = NumberFormatter()
            formatter.numberStyle = .currency
            formatter.locale = Locale(identifier: "en_US")
            return formatter.string(from: NSNumber(value: Double(cents) / 100)) ?? "$\(cents / 100)"
        }
    }
}
