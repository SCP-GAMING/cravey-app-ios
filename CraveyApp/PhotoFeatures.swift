import CraveyCore
import SwiftUI
import UIKit

// MARK: - Photo labels

/// Before, After, Damage, Serial plate. Tapping the chosen one again clears it, so `pick`
/// gets nil for "no label".
struct PhotoLabelChips: View {
    let selected: String?
    let pick: (String?) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack {
                ForEach(PhotoLabels.choices, id: \.self) { code in
                    Button(PhotoLabels.display(code)) {
                        pick(selected == code ? nil : code)
                    }
                    .font(InterFont.body(14, weight: .semibold, relative: .footnote))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(selected == code ? FieldColor.navy : Color.clear, in: Capsule())
                    .foregroundStyle(selected == code ? Color.white : FieldColor.navy)
                    .overlay(Capsule().stroke(FieldColor.navy, lineWidth: 1))
                }
            }
        }
    }
}

/// The chips above the photo buttons. They set the label for photos taken or added next.
struct CaptureLabelPicker: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            MutedText(text: model.captureLabel == nil
                ? "Label for new photos (optional)"
                : "New photos are labeled \(PhotoLabels.display(model.captureLabel)). Tap it again to stop.")
            PhotoLabelChips(selected: model.captureLabel) { model.captureLabel = $0 }
        }
    }
}

private struct LabelSheet: View {
    @EnvironmentObject private var model: AppModel
    let file: SavedFile

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Label this photo").font(InterFont.body(20, weight: .bold, relative: .title3))
            MutedText(text: file.name)
            PhotoLabelChips(selected: model.draft.photoLabels[file.name]) { code in
                model.setPhotoLabel(file, code: code)
            }
            MutedText(text: "The label shows here in the gallery and is filled in when the photo is added to the work order.")
            FieldButton(title: "Done") { model.labelTarget = nil }
        }
        .padding(20)
        .presentationDetents([.medium])
    }
}

// MARK: - Camera run, labels, bubbles, and finishing a job

extension AppModel {
    func setPhotoLabel(_ file: SavedFile, code: String?) {
        guard file.kind == .photo else { return }
        updateDraft { $0.photoLabels = PhotoLabels.set($0.photoLabels, fileName: file.name, code: code) }
    }

    /// Saves one photo from the camera without putting up the busy screen, so the camera can
    /// come straight back for the next shot. Photos are written one at a time.
    func importCameraPhoto(_ image: UIImage, stamp: [String]) {
        guard let folder else { return }
        let directory = store.directory(for: .photo, in: folder)
        let label = captureLabel
        cameraRunEnded = false
        cameraRunPending += 1
        Task {
            // Shrinking the photo is the slow part, so it is done off the screen's thread.
            let data = await Task.detached(priority: .userInitiated) {
                MediaImport.jpegData(from: image, stamp: stamp, verySmall: true)
            }.value
            var savedName: String?
            if let data {
                let dest = store.uniqueFile(in: directory, fileName: "photo.jpg")
                if (try? data.write(to: dest, options: .atomic)) != nil { savedName = dest.lastPathComponent }
            }
            if let savedName {
                cameraRunSaved += 1
                if let label, self.folder?.standardizedFileURL == folder.standardizedFileURL {
                    updateDraft { $0.photoLabels = PhotoLabels.set($0.photoLabels, fileName: savedName, code: label) }
                }
            } else {
                cameraRunFailed += 1
            }
            reloadMedia()
            cameraRunPending -= 1
            announceCameraRunIfDone()
        }
    }

    /// The technician backed out of the camera. One message says how the run went.
    func endCameraRun() {
        cameraRunEnded = true
        announceCameraRunIfDone()
    }

    private func announceCameraRunIfDone() {
        guard cameraRunEnded, cameraRunPending == 0 else { return }
        let saved = cameraRunSaved
        let failed = cameraRunFailed
        cameraRunSaved = 0
        cameraRunFailed = 0
        cameraRunEnded = false
        if failed > 0 {
            alertMessage = failed == 1 ? "1 photo could not be saved." : "\(failed) photos could not be saved."
        } else if saved == 1 {
            notice = "Added 1 photo to this job."
        } else if saved > 1 {
            notice = "Added \(saved) photos to this job."
        }
    }

    /// Saves the photo with its bubbles drawn on it as a new file next to the original.
    /// The original is not touched.
    func saveMarkedPhoto(original: SavedFile, bubbles: [Bubble]) {
        guard let folder, busy == nil else { return }
        busy = "Saving the marked-up photo…"
        let directory = store.directory(for: .photo, in: folder)
        let inherited = draft.photoLabels[original.name]
        Task {
            let data = await Task.detached(priority: .userInitiated) {
                BubbleRenderer.markedJPEG(photo: original.url, bubbles: bubbles)
            }.value
            busy = nil
            guard let data else {
                alertMessage = "Couldn't save the marked-up photo."
                return
            }
            let dest = store.uniqueFile(in: directory, fileName: PhotoBubbles.markedName(original.name))
            do {
                try data.write(to: dest, options: .atomic)
                if let inherited {
                    updateDraft { $0.photoLabels = PhotoLabels.set($0.photoLabels, fileName: dest.lastPathComponent, code: inherited) }
                }
                reloadMedia()
                markupTarget = nil
                notice = "Saved \(dest.lastPathComponent) next to the original."
            } catch {
                alertMessage = error.localizedDescription
            }
        }
    }

    /// Looks the open job over and puts up the Finish job sheet. Nothing found there blocks finishing.
    func askFinish() {
        guard folder != nil, busy == nil else { return }
        let facts = FinishFacts(
            customerName: draft.customerName,
            customerAddress: draft.customerAddress,
            cityState: draft.cityState,
            workOrderWritten: draft.problems.contains { $0.hasText },
            photoCount: media.filter { $0.kind == .photo }.count,
            signaturesSaved: signaturesSaved,
            checklistTotal: checklist.count,
            checklistDone: checklist.filter(\.done).count,
            status: draft.status
        )
        finishReview = FinishReview(facts: facts, issues: FinishCheck.issues(facts))
    }

    /// Closes the sheet and goes to where the issue is fixed. Customer info and status are on the job page itself.
    func fixFinishIssue(_ issue: FinishIssue) {
        finishReview = nil
        switch issue {
        case .customer: notice = "The customer boxes are at the top of this page."
        case .status: notice = "Status is at the top of this page."
        case .workOrder: openWorkOrder()
        case .photos: openGallery()
        case .signatures: openSignatures()
        case .checklist: openChecklist()
        }
    }

    /// Saves the job, makes a fresh work order PDF, zips the folder, and opens the share sheet.
    func finishJob() {
        guard let folder, busy == nil else { return }
        finishReview = nil
        flushSave()
        busy = "Finishing the job…"
        let snapshot = draft
        let logo = UIImage(named: "Logo")
        Task {
            // Give the Finish sheet time to close. The share sheet can't open while it is still closing.
            try? await Task.sleep(nanoseconds: 500_000_000)
            do {
                _ = try PdfDocuments.writeWorkOrder(draft: snapshot, folder: folder, logo: logo)
                let dest = FileManager.default.temporaryDirectory.appendingPathComponent("\(folder.lastPathComponent).zip")
                try JobZip.exportJob(folder: folder, to: dest)
                reloadMedia()
                busy = nil
                sharePayload = SharePayload(urls: [dest])
            } catch {
                busy = nil
                alertMessage = error.localizedDescription
            }
        }
    }
}

// MARK: - Finish job

struct FinishCard: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        FieldCard {
            Text("Finish").font(InterFont.body(18, weight: .semibold, relative: .headline))
            MutedText(text: "Checks this job for anything missing, makes a fresh work order PDF, and opens the share screen with the job zip.")
            FieldButton(title: "Finish job", enabled: model.busy == nil, action: model.askFinish)
        }
    }
}

private struct FinishSheet: View {
    @EnvironmentObject private var model: AppModel
    let review: FinishReview

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Finish job").font(InterFont.body(20, weight: .bold, relative: .title3))
                if review.issues.isEmpty {
                    Text("Nothing is missing.")
                } else {
                    Text("Before you send this job in:")
                    ForEach(review.issues) { issue in
                        Button {
                            model.fixFinishIssue(issue)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "exclamationmark.triangle").foregroundStyle(FieldColor.rust)
                                Text(FinishCheck.describe(issue, review.facts))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .multilineTextAlignment(.leading)
                                Image(systemName: "chevron.right").foregroundStyle(FieldColor.muted)
                            }
                            .frame(minHeight: 44)
                        }
                        .buttonStyle(.plain)
                    }
                    MutedText(text: "Tap a line to go fix it, or finish without it.")
                }
                MutedText(text: "Finishing makes a fresh work order PDF and opens the share screen with the job zip.")
                FieldButton(title: review.issues.isEmpty ? "Finish and share" : "Finish anyway", action: model.finishJob)
                FieldButton(title: "Not yet", prominent: false) { model.finishReview = nil }
            }
            .padding(20)
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Where the new sheets are shown from

/// Holds the sheets for labels, bubbles, Finish job, and the Navigate check. It takes no room
/// on screen. Keeping them here keeps the main screen's own list of sheets from growing.
struct FeaturePresenter: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
            .sheet(item: $model.labelTarget) { file in LabelSheet(file: file) }
            .background {
                Color.clear
                    .sheet(item: $model.finishReview) { review in FinishSheet(review: review) }
            }
            .background {
                Color.clear
                    .sheet(item: $model.addressDoubt) { doubt in AddressDoubtSheet(doubt: doubt) }
            }
            .background {
                Color.clear
                    .fullScreenCover(item: $model.markupTarget) { file in PhotoMarkupView(file: file) }
            }
    }
}

// MARK: - Text bubbles

/// Draws text bubbles: a white rounded label, a line, and a white dot on the thing it points
/// at. The same code draws the preview and the saved copy. Every size is a fraction of the
/// photo's shorter side, so a bubble looks the same small on screen and on the full photo.
enum BubbleRenderer {
    enum Part { case label, dot }

    struct Hit {
        let index: Int
        let part: Part
    }

    private struct Laid {
        let box: CGRect
        let textBox: CGRect
        let text: NSAttributedString
        let corner: CGFloat
        let dot: CGPoint
        let dotRadius: CGFloat
    }

    private static func lay(_ bubble: Bubble, in size: CGSize) -> Laid {
        let shortSide = min(size.width, size.height)
        let fontSize = max(shortSide * 0.04, 6)
        let font = UIFont.systemFont(ofSize: fontSize)
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byWordWrapping
        let text = NSAttributedString(
            string: bubble.text.isEmpty ? " " : bubble.text,
            attributes: [
                .font: font,
                .foregroundColor: UIColor(red: 27 / 255, green: 27 / 255, blue: 27 / 255, alpha: 1),
                .paragraphStyle: style,
            ]
        )
        let limit = CGSize(width: max(size.width * 0.62, 40), height: font.lineHeight * 4 + 1)
        let measured = text.boundingRect(
            with: limit,
            options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine],
            context: nil
        )
        let textSize = CGSize(width: ceil(measured.width) + 1, height: ceil(min(measured.height, limit.height)))
        let padX = fontSize * 0.75
        let padY = fontSize * 0.5
        let boxSize = CGSize(width: textSize.width + 2 * padX, height: textSize.height + 2 * padY)
        let left = min(max(CGFloat(bubble.labelX) * size.width - boxSize.width / 2, 0), max(0, size.width - boxSize.width))
        let top = min(max(CGFloat(bubble.labelY) * size.height - boxSize.height / 2, 0), max(0, size.height - boxSize.height))
        let box = CGRect(origin: CGPoint(x: left, y: top), size: boxSize)
        return Laid(
            box: box,
            textBox: CGRect(x: left + padX, y: top + padY, width: textSize.width, height: textSize.height),
            text: text,
            corner: min(boxSize.height / 2, fontSize * 0.95),
            dot: CGPoint(x: CGFloat(bubble.targetX) * size.width, y: CGFloat(bubble.targetY) * size.height),
            dotRadius: shortSide * 0.012
        )
    }

    /// Draws into the current UIKit drawing context. `selected` gets an outline in the editor.
    static func draw(_ bubbles: [Bubble], in size: CGSize, selected: Int?) {
        let shortSide = min(size.width, size.height)
        let lineWidth = max(shortSide * 0.0065, 2)
        let edge = max(shortSide * 0.0025, 1)
        let shade = UIColor(white: 0, alpha: 0.35)
        let ring = UIColor(red: 31 / 255, green: 58 / 255, blue: 82 / 255, alpha: 1)
        for bubble in bubbles {
            let laid = lay(bubble, in: size)
            let center = CGPoint(x: laid.box.midX, y: laid.box.midY)
            // The line runs from the label's center, so the label (drawn last) covers its start.
            let line = UIBezierPath()
            line.move(to: center)
            line.addLine(to: laid.dot)
            line.lineCapStyle = .round
            shade.setStroke()
            line.lineWidth = lineWidth + edge * 2
            line.stroke()
            UIColor.white.setStroke()
            line.lineWidth = lineWidth
            line.stroke()

            shade.setFill()
            UIBezierPath(arcCenter: laid.dot, radius: laid.dotRadius + edge, startAngle: 0, endAngle: .pi * 2, clockwise: true).fill()
            UIColor.white.setFill()
            UIBezierPath(arcCenter: laid.dot, radius: laid.dotRadius, startAngle: 0, endAngle: .pi * 2, clockwise: true).fill()

            shade.setFill()
            UIBezierPath(roundedRect: laid.box.insetBy(dx: -edge, dy: -edge), cornerRadius: laid.corner + edge).fill()
            UIColor.white.setFill()
            UIBezierPath(roundedRect: laid.box, cornerRadius: laid.corner).fill()
            laid.text.draw(
                with: laid.textBox,
                options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine],
                context: nil
            )

            if bubble.id == selected {
                ring.setStroke()
                let outline = UIBezierPath(roundedRect: laid.box.insetBy(dx: -edge * 3, dy: -edge * 3), cornerRadius: laid.corner + edge * 3)
                outline.lineWidth = max(shortSide * 0.005, 2)
                outline.stroke()
                let dotRing = UIBezierPath(arcCenter: laid.dot, radius: laid.dotRadius + edge * 3, startAngle: 0, endAngle: .pi * 2, clockwise: true)
                dotRing.lineWidth = max(shortSide * 0.005, 2)
                dotRing.stroke()
            }
        }
    }

    /// What a touch landed on, topmost bubble first. `slop` is a finger-sized margin.
    static func hit(_ bubbles: [Bubble], in size: CGSize, at point: CGPoint, slop: CGFloat) -> Hit? {
        for index in bubbles.indices.reversed() {
            let laid = lay(bubbles[index], in: size)
            if hypot(point.x - laid.dot.x, point.y - laid.dot.y) <= max(laid.dotRadius * 2.5, slop) {
                return Hit(index: index, part: .dot)
            }
            if laid.box.insetBy(dx: -slop * 0.3, dy: -slop * 0.3).contains(point) {
                return Hit(index: index, part: .label)
            }
        }
        return nil
    }

    /// The bubbles alone on a clear background, for laying over the photo in the editor.
    static func overlay(_ bubbles: [Bubble], size: CGSize, selected: Int?) -> UIImage {
        let format = UIGraphicsImageRendererFormat.preferred()
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            draw(bubbles, in: size, selected: selected)
        }
    }

    /// The photo with the bubbles drawn onto it, as JPEG data. Nil if the photo can't be opened.
    static func markedJPEG(photo: URL, bubbles: [Bubble]) -> Data? {
        guard let image = UIImage(contentsOfFile: photo.path) else { return nil }
        let size = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        guard size.width > 0, size.height > 0 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let marked = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
            draw(bubbles, in: size, selected: nil)
        }
        return marked.jpegData(compressionQuality: 0.88)
    }
}

private struct BubbleEdit {
    var id: Int?
    var text: String
}

private struct Grab {
    var index: Int?
    var part: BubbleRenderer.Part = .label
    var origin: Bubble?
}

/// Adds text bubbles to a job photo. Each bubble is a label with a dot it points at: drag the
/// label to move it, drag the dot onto the problem, tap the label to change its words. Saving
/// makes a marked-up copy next to the original, which is left alone.
struct PhotoMarkupView: View {
    @EnvironmentObject private var model: AppModel
    let file: SavedFile
    @State private var image: UIImage?
    @State private var failed = false
    @State private var bubbles: [Bubble] = []
    @State private var nextID = 1
    @State private var selected: Int?
    @State private var grab: Grab?
    @State private var editing: BubbleEdit?
    @State private var editText = ""
    @State private var askDiscard = false

    var body: some View {
        VStack(spacing: 0) {
            CraveyBar(
                eyebrow: model.draft.workOrder,
                title: "Text bubbles",
                showsBack: model.busy == nil,
                compact: true,
                onBack: close
            )
            GeometryReader { area in
                ZStack {
                    if let image {
                        let fit = fitted(image.size, in: area.size)
                        Image(uiImage: image)
                            .resizable()
                            .frame(width: fit.width, height: fit.height)
                            .overlay {
                                Image(uiImage: BubbleRenderer.overlay(bubbles, size: fit, selected: selected))
                                    .resizable()
                                    .frame(width: fit.width, height: fit.height)
                            }
                            .contentShape(Rectangle())
                            .gesture(drag(in: fit))
                    } else {
                        Text(failed ? "Couldn't open that photo." : "Opening photo…")
                            .foregroundStyle(FieldColor.muted)
                    }
                }
                .frame(width: area.size.width, height: area.size.height)
            }
            VStack(alignment: .leading, spacing: 8) {
                MutedText(text: bubbles.isEmpty
                    ? "Add a bubble, then drag its dot onto the problem."
                    : "Drag a bubble to move it. Drag its dot onto the problem. Tap a bubble to change its words.")
                HStack(spacing: 8) {
                    FieldButton(title: "Add bubble", prominent: false, enabled: image != nil && model.busy == nil) {
                        editText = ""
                        editing = BubbleEdit(id: nil, text: "")
                    }
                    FieldButton(title: "Save copy", enabled: !bubbles.isEmpty && image != nil && model.busy == nil) {
                        model.saveMarkedPhoto(original: file, bubbles: bubbles)
                    }
                }
            }
            .padding(16)
        }
        .background(FieldColor.manila.ignoresSafeArea())
        .overlay {
            if let busy = model.busy {
                ZStack {
                    Color.black.opacity(0.4).ignoresSafeArea()
                    VStack(spacing: 16) {
                        ProgressView().tint(FieldColor.navy)
                        Text(busy)
                    }
                    .padding(24)
                    .background(FieldColor.card, in: RoundedRectangle(cornerRadius: 16))
                }
            }
        }
        .task {
            let url = file.url
            let loaded = await Task.detached(priority: .userInitiated) {
                UIImage(contentsOfFile: url.path)?.fitted(longEdge: 2048)
            }.value
            if let loaded { image = loaded } else { failed = true }
        }
        .alert(editing?.id == nil ? "New bubble" : "Edit bubble", isPresented: editShown) {
            TextField("What should it say?", text: $editText)
            Button("Done") { commitEdit() }
            if editing?.id != nil {
                Button("Delete bubble", role: .destructive) { deleteEdited() }
            }
            Button("Cancel", role: .cancel) { editing = nil }
        }
        .alert("Discard bubbles?", isPresented: $askDiscard) {
            Button("Discard", role: .destructive) { model.markupTarget = nil }
            Button("Keep editing", role: .cancel) {}
        } message: {
            Text("The bubbles you added haven't been saved.")
        }
    }

    private var editShown: Binding<Bool> {
        Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })
    }

    private func close() {
        if bubbles.isEmpty { model.markupTarget = nil } else { askDiscard = true }
    }

    private func fitted(_ photo: CGSize, in area: CGSize) -> CGSize {
        guard photo.width > 0, photo.height > 0, area.width > 0, area.height > 0 else { return .zero }
        let scale = min(area.width / photo.width, area.height / photo.height)
        return CGSize(width: photo.width * scale, height: photo.height * scale)
    }

    private func commitEdit() {
        let cleaned = PhotoBubbles.cleanText(editText)
        defer { editing = nil }
        guard !cleaned.isEmpty, let edit = editing else { return }
        if let id = edit.id {
            if let index = bubbles.firstIndex(where: { $0.id == id }) { bubbles[index].text = cleaned }
        } else {
            let added = PhotoBubbles.newBubble(id: nextID, text: cleaned, alreadyThere: bubbles.count)
            nextID += 1
            bubbles.append(added)
            selected = added.id
        }
    }

    private func deleteEdited() {
        if let id = editing?.id { bubbles.removeAll { $0.id == id } }
        selected = nil
        editing = nil
    }

    private func drag(in fit: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard fit.width > 0, fit.height > 0 else { return }
                if grab == nil {
                    if let hit = BubbleRenderer.hit(bubbles, in: fit, at: value.startLocation, slop: 28) {
                        grab = Grab(index: hit.index, part: hit.part, origin: bubbles[hit.index])
                        selected = bubbles[hit.index].id
                    } else {
                        grab = Grab()
                    }
                }
                guard let held = grab, let index = held.index, let origin = held.origin, bubbles.indices.contains(index) else { return }
                let dx = Double(value.translation.width / fit.width)
                let dy = Double(value.translation.height / fit.height)
                bubbles[index] = held.part == .label
                    ? PhotoBubbles.moveLabel(origin, dx: dx, dy: dy)
                    : PhotoBubbles.moveTarget(origin, dx: dx, dy: dy)
            }
            .onEnded { value in
                let moved = hypot(value.translation.width, value.translation.height) > 8
                if let held = grab, !moved {
                    if let index = held.index, bubbles.indices.contains(index) {
                        // A tap, not a drag: put the bubble back where it was and edit its words.
                        if let origin = held.origin { bubbles[index] = origin }
                        if held.part == .label {
                            editText = bubbles[index].text
                            editing = BubbleEdit(id: bubbles[index].id, text: bubbles[index].text)
                        }
                    } else {
                        selected = nil
                    }
                }
                grab = nil
            }
    }
}
