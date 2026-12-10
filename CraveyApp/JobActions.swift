import CraveyCore
import Photos
import PhotosUI
import SwiftUI
import UIKit

struct SelectionBar: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        VStack(spacing: 8) {
            Text("\(model.selected.count) selected")
                .font(InterFont.body(15, weight: .semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack {
                Button(model.selected.count == 1 ? "Share file" : "Share \(model.selected.count) files") { model.shareSelected() }
                Spacer()
                Button(model.selected.count == 1 ? "Delete file" : "Delete \(model.selected.count) files") { model.askDeleteSelected() }
                    .foregroundStyle(FieldColor.rust)
                Spacer()
                Button("Clear") { model.selected = [] }
            }
            HStack {
                Button("Move") {
                    model.moveQueue = model.media.filter { model.selected.contains($0.url.path) }
                    model.showMovePicker = true
                }
                Spacer()
                Button("Save to phone") {
                    model.askSave(urls: model.media.filter { model.selected.contains($0.url.path) }.map(\.url))
                }
            }
        }
        .font(InterFont.body(16, weight: .semibold))
        .padding(16)
        .background(FieldColor.card)
    }
}

struct JobFileRow: View {
    @EnvironmentObject private var model: AppModel
    let file: SavedFile
    var includeSharePrint: Bool

    var body: some View {
        HStack(spacing: 10) {
            Button { model.toggleSelected(file) } label: {
                Image(systemName: model.selected.contains(file.url.path) ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .frame(width: 44, height: 44)
                    .foregroundStyle(FieldColor.navy)
            }
            .accessibilityLabel("Select \(file.name)")
            FileThumb(url: file.url, kind: file.kind)
                .frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 2) {
                Text(file.name)
                    .font(InterFont.body(16, weight: .semibold))
                    .lineLimit(2)
                    .onLongPressGesture(minimumDuration: 0.6) { model.toggleSelected(file) }
                HStack(spacing: 8) {
                    Text(byteLabel(file.url))
                        .font(InterFont.body(13, relative: .footnote))
                        .foregroundStyle(FieldColor.muted)
                    if file.kind == .photo, let label = model.draft.photoLabels[file.name] {
                        Text(PhotoLabels.display(label))
                            .font(InterFont.body(12, weight: .semibold, relative: .caption))
                            .foregroundStyle(FieldColor.navy)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .overlay(Capsule().stroke(FieldColor.navy, lineWidth: 1))
                    }
                }
            }
            Spacer(minLength: 0)
            Button {
                model.fileMenu = file
                model.fileMenuIncludesShare = includeSharePrint
            } label: {
                Image(systemName: "ellipsis")
                    .frame(width: 44, height: 44)
                    .foregroundStyle(FieldColor.navy)
            }
            .accessibilityLabel("More")
        }
        .padding(8)
        .background(model.selected.contains(file.url.path) ? Color(red: 230 / 255, green: 237 / 255, blue: 242 / 255) : FieldColor.card, in: RoundedRectangle(cornerRadius: 12))
    }
}

struct FileThumb: View {
    let url: URL
    let kind: MediaKind
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            FieldColor.line
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Text(fallback)
                    .font(.caption.weight(.semibold))
            }
            if kind == .video {
                Image(systemName: "play.fill").foregroundStyle(.white).shadow(radius: 2)
            }
        }
        .clipped()
        .task(id: url) { image = await ThumbnailLoader.image(for: url, kind: kind) }
    }

    private var fallback: String {
        switch kind {
        case .photo: return "Photo"
        case .video: return "Video"
        case .receipt: return "Receipt"
        case .pdf: return "PDF"
        }
    }
}

func byteLabel(_ url: URL) -> String {
    let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    if bytes < 1024 { return "\(bytes) B" }
    if bytes < 1024 * 1024 { return String(format: "%.0f KB", locale: Locale(identifier: "en_US_POSIX"), Double(bytes) / 1024) }
    return String(format: "%.1f MB", locale: Locale(identifier: "en_US_POSIX"), Double(bytes) / 1024 / 1024)
}

struct GalleryStrip: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        let files = model.media.filter { $0.kind == .photo || $0.kind == .video }
            .sorted { left, right in
                let a = (try? left.url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let b = (try? right.url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                if a != b { return a > b }
                return left.name > right.name
            }
        let photos = files.filter { $0.kind == .photo }.count
        let videos = files.filter { $0.kind == .video }.count
        FieldCard {
            HStack {
                Text("Gallery").font(InterFont.body(18, weight: .semibold, relative: .headline))
                Spacer()
                Text(galleryCount(photos: photos, videos: videos))
                    .font(InterFont.body(15, relative: .subheadline))
                    .foregroundStyle(FieldColor.muted)
            }
            if files.isEmpty {
                MutedText(text: "No photos or videos yet.")
            } else {
                let shown = Array(files.prefix(4))
                HStack(spacing: 8) {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { index, file in
                        Button { model.openGallery() } label: {
                            ZStack {
                                FileThumb(url: file.url, kind: file.kind)
                                if index == 3, files.count > 4 {
                                    Color.black.opacity(0.45)
                                    Text("+\(files.count - 4)").font(.title3.weight(.bold)).foregroundStyle(.white)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .aspectRatio(1, contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

private func galleryCount(photos: Int, videos: Int) -> String {
    func part(_ n: Int, _ one: String, _ many: String) -> String { n == 1 ? "1 \(one)" : "\(n) \(many)" }
    if photos == 0 && videos == 0 { return "" }
    if videos == 0 { return part(photos, "photo", "photos") }
    if photos == 0 { return part(videos, "video", "videos") }
    return "\(part(photos, "photo", "photos")), \(part(videos, "video", "videos"))"
}

struct CaptureButtons: View {
    @EnvironmentObject private var model: AppModel
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var videoItem: PhotosPickerItem?
    @State private var receiptItems: [PhotosPickerItem] = []
    @State private var camera: CameraPicker.Mode?
    /// True after a job photo is taken, so the camera opens again when it closes.
    @State private var cameraAgain = false
    var showReceipts = false
    var showGallery = true

    var body: some View {
        VStack(spacing: 8) {
            if showGallery {
                CaptureLabelPicker()
                HStack(spacing: 8) {
                    PhotosPicker(selection: $photoItems, maxSelectionCount: 20, matching: .images) { filled("Add photos") }
                        .disabled(model.busy != nil)
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button("Take photo") { camera = .photo }.buttonStyle(OutlineButtonStyle()).disabled(model.busy != nil)
                    }
                }
                HStack(spacing: 8) {
                    PhotosPicker(selection: $videoItem, matching: .videos) { filled("Add videos") }
                        .disabled(model.busy != nil)
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button("Record video") { camera = .video }.buttonStyle(OutlineButtonStyle()).disabled(model.busy != nil)
                    }
                }
            }
            if showReceipts {
                HStack(spacing: 8) {
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button("Take receipt photo") { camera = .photo }.buttonStyle(FilledButtonStyle()).disabled(model.busy != nil)
                    }
                    PhotosPicker(selection: $receiptItems, maxSelectionCount: 20, matching: .images) {
                        Text("Add receipt photos")
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .foregroundStyle(FieldColor.navy)
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(FieldColor.navy, lineWidth: 1.5))
                    }
                    .disabled(model.busy != nil)
                }
            }
        }
        .onChange(of: photoItems) { items in
            guard !items.isEmpty else { return }
            Task { await loadImages(items, stamp: false, receipt: false); photoItems = [] }
        }
        .onChange(of: receiptItems) { items in
            guard !items.isEmpty else { return }
            Task { await loadImages(items, stamp: true, receipt: true); receiptItems = [] }
        }
        .onChange(of: videoItem) { item in
            guard let item else { return }
            model.busy = "Downloading video…"
            Task {
                if let movie = try? await item.loadTransferable(type: VideoTransfer.self) {
                    model.importVideo(at: movie.url, stamped: true)
                } else {
                    model.busy = nil
                    model.alertMessage = "That photo or video could not be read."
                }
                videoItem = nil
            }
        }
        .fullScreenCover(item: $camera, onDismiss: cameraClosed) { mode in
            CameraPicker(mode: mode) { image in
                if showReceipts && !showGallery {
                    model.importImages([image], stamp: model.currentReceiptStamp(), kind: .receipt)
                } else {
                    // A job photo is saved in the background and the camera comes straight back.
                    let line = model.draft.workOrder.isEmpty ? "Work order" : model.draft.workOrder
                    model.importCameraPhoto(image, stamp: [line])
                    cameraAgain = true
                }
            } onVideo: { url in
                model.importVideo(at: url, stamped: true)
            }
            .ignoresSafeArea()
        }
    }

    /// After a job photo the camera opens again, so photos can be taken one after another.
    /// Closing the camera without taking one ends the run.
    private func cameraClosed() {
        if cameraAgain {
            cameraAgain = false
            DispatchQueue.main.async { camera = .photo }
        } else {
            model.endCameraRun()
        }
    }

    private func loadImages(_ items: [PhotosPickerItem], stamp: Bool, receipt: Bool) async {
        model.busy = "Compressing photos…"
        var images: [UIImage] = []
        for item in items {
            if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                images.append(image)
            }
        }
        model.busy = nil
        model.importImages(images, stamp: stamp || receipt ? model.currentReceiptStamp() : [], kind: receipt ? .receipt : .photo)
    }

    private func filled(_ title: String) -> some View {
        Text(title)
            .font(.body.weight(.semibold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .foregroundStyle(.white)
            .background(FieldColor.navy, in: RoundedRectangle(cornerRadius: 12))
    }
}

struct OutlineButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .foregroundStyle(FieldColor.navy)
            .background(RoundedRectangle(cornerRadius: 12).stroke(FieldColor.navy, lineWidth: 1.5))
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

struct FilledButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .foregroundStyle(.white)
            .background(FieldColor.navy, in: RoundedRectangle(cornerRadius: 12))
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

struct MovePickerView: View {
    @EnvironmentObject private var model: AppModel
    @State private var query = ""
    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text("Move to which job?").font(InterFont.body(28, weight: .bold, relative: .title))
                TextField("Search work orders", text: $query, prompt: Text("Number, customer, city, address, or job details"))
                    .textFieldStyle(.roundedBorder)
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(matches) { job in
                            Button {
                                model.moveTarget = job
                            } label: {
                                FieldCard {
                                    Text(job.workOrder).font(InterFont.body(18, weight: .semibold, relative: .headline))
                                    let who = [job.customerName, job.cityState].filter { !$0.isEmpty }.joined(separator: " · ")
                                    if !who.isEmpty { Text(who) }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(20)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { model.showMovePicker = false }
                }
            }
        }
        .alert(model.moveTarget.map { moveConfirmTitle(count: model.moveQueue.count, workOrder: $0.workOrder) } ?? "", isPresented: moveShown) {
            Button("Move") {
                if let target = model.moveTarget { model.moveSelected(to: target) }
                model.moveTarget = nil
            }
            Button("Cancel", role: .cancel) { model.moveTarget = nil }
        } message: {
            Text(moveNotes)
        }
    }

    private var moveShown: Binding<Bool> {
        Binding(get: { model.moveTarget != nil }, set: { if !$0 { model.moveTarget = nil } })
    }

    private var moveNotes: String {
        let kinds = Set(model.moveQueue.map(\.kind))
        let notes = moveConfirmNotes(
            hasStamp: kinds.contains(.photo) || kinds.contains(.video) || kinds.contains(.receipt),
            hasPDF: kinds.contains(.pdf)
        )
        return notes.joined(separator: "\n")
    }

    private var matches: [JobSummary] {
        model.jobs.filter { job in
            job.folder.path != model.folderURL?.path &&
            JobSearch.match(
                model.searchRecords[job.folder.path] ?? JobSearch.cardOnly(workOrder: job.workOrder, folderName: job.folder.lastPathComponent, customer: job.customerName, city: job.cityState),
                query: query
            ).matched
        }
    }
}

struct SavePhoneSheet: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Save to phone").font(InterFont.body(20, weight: .bold, relative: .title3))
            if model.saveQueue.contains(where: { ["jpg", "jpeg", "png", "mp4"].contains($0.pathExtension.lowercased()) }) {
                FieldButton(title: "Save to Photos") { model.saveToPhotos() }
            }
            FieldButton(title: "Save to Files...", prominent: false) {
                model.showSaveSheet = false
                model.exportURLs = model.saveQueue
            }
            FieldButton(title: "Cancel", prominent: false) { model.showSaveSheet = false }
        }
        .padding(20)
    }
}

struct GalleryNoticeSheet: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(gallerySaveNotice)
            Toggle("Don't show again", isOn: $model.dontShowGalleryNotice)
            FieldButton(title: "Continue") {
                if model.dontShowGalleryNotice {
                    model.defaults.set(true, forKey: "save_gallery_notice_hidden")
                }
                model.showGalleryNotice = false
                model.showSaveSheet = true
            }
            FieldButton(title: "Cancel", prominent: false) {
                model.showGalleryNotice = false
                model.saveQueue = []
            }
        }
        .padding(20)
    }
}

struct ReceiptDetailsSheet: View {
    @EnvironmentObject private var model: AppModel
    @State private var vendor = ""
    @State private var amount = ""
    @State private var category = ""
    @State private var note = ""
    @State private var date = Date()
    let fileName: String

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    GrowingField(label: "Vendor", text: $vendor)
                    TextField("Amount", text: $amount, prompt: Text("0.00"))
                        .keyboardType(.decimalPad)
                        .textFieldStyle(.roundedBorder)
                        .onChange(of: amount) { value in
                            if let next = acceptAmountText(value) { amount = next } else { amount = String(value.dropLast()) }
                        }
                    Text("Category").font(.subheadline.weight(.semibold))
                    FlexibleChips(choices: ReceiptCategories.choices, selected: category) { category = $0 }
                    DatePicker("Date", selection: $date, displayedComponents: .date)
                    GrowingField(label: "Note", text: $note)
                    FieldButton(title: "Save") { save(next: false) }
                    if nextMissing != nil {
                        FieldButton(title: "Save and next", prominent: false) { save(next: true) }
                    }
                    FieldButton(title: "Cancel", prominent: false) { model.receiptEditing = nil }
                }
                .padding(20)
            }
            .navigationTitle("Receipt details")
            .navigationBarTitleDisplayMode(.inline)
        }
        .onAppear { load() }
    }

    private var nextMissing: String? {
        let names = model.media.filter { $0.kind == .receipt }.map(\.name)
        let byName = Dictionary(model.receipts.map { ($0.fileName, $0) }, uniquingKeysWith: { first, _ in first })
        return names.first { $0 != fileName && byName[$0]?.amountCents == nil }
    }

    private func load() {
        let entry = model.receipts.first { $0.fileName == fileName }
        vendor = entry?.vendor ?? ""
        category = entry?.category ?? ""
        note = entry?.note ?? ""
        if let cents = entry?.amountCents { amount = centsToPlain(cents) }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        if let text = entry?.date, let parsed = formatter.date(from: text) {
            date = parsed
        } else if let file = model.media.first(where: { $0.name == fileName }) {
            date = (try? file.url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
        }
    }

    private func save(next: Bool) {
        guard let folder = model.folderURL else { return }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        var entries = model.receipts.filter { $0.fileName != fileName }
        entries.append(ReceiptEntry(
            fileName: fileName,
            vendor: String(singleLine(vendor).prefix(80)),
            amountCents: centsFromAmountText(amount),
            category: category,
            date: formatter.string(from: date),
            note: String(note.prefix(240))
        ))
        try? model.store.writeReceipts(entries, to: folder)
        model.receipts = model.store.readReceipts(folder: folder)
        if next, let following = nextMissing {
            model.receiptEditing = following
        } else {
            model.receiptEditing = nil
        }
    }
}

struct FlexibleChips: View {
    let choices: [String]
    let selected: String
    let choose: (String) -> Void
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack {
                ForEach(choices, id: \.self) { choice in
                    Button(choice) { choose(choice) }
                        .font(InterFont.body(14, weight: .semibold, relative: .footnote))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(selected == choice ? FieldColor.navy : Color.clear, in: Capsule())
                        .foregroundStyle(selected == choice ? Color.white : FieldColor.navy)
                        .overlay(Capsule().stroke(FieldColor.navy, lineWidth: 1))
                }
            }
        }
    }
}

struct GalleryView: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage("galleryShowsGrid") private var asGrid = true
    @State private var slides: GallerySlides?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                CaptureButtons()
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "info.circle")
                    Text(galleryNote).foregroundStyle(FieldColor.muted)
                }
                .font(InterFont.body(15, relative: .subheadline))
                Picker("Show as", selection: $asGrid) {
                    Text("Grid").tag(true)
                    Text("List").tag(false)
                }
                .pickerStyle(.segmented)
                MutedText(text: "Tap a picture to view it full screen, then swipe to go through them.")
                fileBlock("Photos", empty: "No photos saved into this job yet.", kind: .photo)
                fileBlock("Videos", empty: "No videos saved into this job yet.", kind: .video)
            }
            .padding(20)
            .padding(.bottom, model.selected.isEmpty ? 0 : 88)
        }
        .safeAreaInset(edge: .bottom) { if !model.selected.isEmpty { SelectionBar() } }
        .fullScreenCover(item: $slides) { slides in
            QuickLookGallery(urls: slides.urls, start: slides.start) { self.slides = nil }
                .ignoresSafeArea()
        }
    }

    /// Photos first, then videos, the same order the screen shows them.
    private var viewable: [SavedFile] {
        model.media.filter { $0.kind == .photo } + model.media.filter { $0.kind == .video }
    }

    private func open(_ file: SavedFile) {
        let all = viewable
        let start = all.firstIndex(where: { $0.url == file.url }) ?? 0
        slides = GallerySlides(urls: all.map(\.url), start: start)
    }

    private func fileBlock(_ title: String, empty: String, kind: MediaKind) -> some View {
        let files = model.media.filter { $0.kind == kind }
        return VStack(alignment: .leading, spacing: 8) {
            Text("\(title) (\(files.count))").font(.headline)
            if files.isEmpty { MutedText(text: empty) }
            if asGrid {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 4) {
                    ForEach(files) { file in gridCell(file) }
                }
            } else {
                ForEach(files) { file in
                    JobFileRow(file: file, includeSharePrint: false)
                        .contentShape(Rectangle())
                        .onTapGesture { open(file) }
                }
            }
        }
    }

    private func gridCell(_ file: SavedFile) -> some View {
        let isSelected = model.selected.contains(file.url.path)
        return Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay(FileThumb(url: file.url, kind: file.kind))
            .overlay {
                if isSelected {
                    ZStack {
                        FieldColor.navy.opacity(0.45)
                        Image(systemName: "checkmark.circle.fill").font(.title).foregroundStyle(.white)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
            .onTapGesture {
                if model.selected.isEmpty { open(file) } else { model.toggleSelected(file) }
            }
            .onLongPressGesture(minimumDuration: 0.5) {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                model.toggleSelected(file)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(file.name)
            .accessibilityValue(isSelected ? "Selected" : "Not selected")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(named: "Select") { model.toggleSelected(file) }
    }
}

struct ReceiptsView: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        let names = model.media.filter { $0.kind == .receipt }.map(\.name)
        let summary = jobReceiptSummary(photoNames: names, entries: model.receipts)
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                FieldCard {
                    Text("Job total").font(.title3.weight(.semibold))
                    Text(formatDollars(summary.totalCents)).font(.largeTitle.weight(.bold))
                    Text(summary.count == 1 ? "1 receipt" : "\(summary.count) receipts")
                    if summary.missing > 0 {
                        Text("\(summary.missing) receipts need an amount").foregroundStyle(FieldColor.rust)
                    }
                    ForEach(summary.categories, id: \.0) { pair in
                        Text("\(pair.0) \(formatDollars(pair.1))")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color(red: 230 / 255, green: 237 / 255, blue: 242 / 255), in: Capsule())
                    }
                }
                MutedText(text: "A receipt photo is compressed like other photos and stamped in the bottom right with the work order number, customer, city, date, and technicians.")
                CaptureButtons(showReceipts: true, showGallery: false)
                Text("Saved receipts").font(.headline)
                if model.media.filter({ $0.kind == .receipt }).isEmpty {
                    MutedText(text: "No receipts in this job yet.")
                }
                ForEach(model.media.filter { $0.kind == .receipt }) { file in
                    VStack(alignment: .leading, spacing: 4) {
                        JobFileRow(file: file, includeSharePrint: false)
                            .onTapGesture { model.receiptEditing = file.name }
                        receiptSubtitle(file.name)
                    }
                }
            }
            .padding(20)
            .padding(.bottom, model.selected.isEmpty ? 0 : 88)
        }
        .safeAreaInset(edge: .bottom) { if !model.selected.isEmpty { SelectionBar() } }
        .sheet(item: receiptBinding) { name in
            ReceiptDetailsSheet(fileName: name.value)
        }
    }

    private var receiptBinding: Binding<NameBox?> {
        Binding(
            get: { model.receiptEditing.map(NameBox.init) },
            set: { model.receiptEditing = $0?.value }
        )
    }

    @ViewBuilder private func receiptSubtitle(_ name: String) -> some View {
        if let entry = model.receipts.first(where: { $0.fileName == name }), let cents = entry.amountCents {
            let vendor = entry.vendor.isEmpty ? "Receipt" : entry.vendor
            let category = entry.category.isEmpty ? "" : " - \(entry.category)"
            Text("\(vendor) - \(formatDollars(cents))\(category)")
                .font(.subheadline)
                .foregroundStyle(FieldColor.muted)
        } else {
            Text("Add amount")
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .foregroundStyle(FieldColor.rust)
                .background(Color(red: 245 / 255, green: 231 / 255, blue: 226 / 255), in: Capsule())
        }
    }
}

struct NameBox: Identifiable {
    let value: String
    var id: String { value }
}

struct ReceiptsOverviewView: View {
    @EnvironmentObject private var model: AppModel
    @State private var month = Date()
    @State private var rows: [OverviewReceipt] = []
    @State private var loading = true
    @State private var exportSpan: ExportSpan?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Button("Previous") { shift(-1) }
                    Spacer()
                    Text(monthTitle).font(.headline)
                    Spacer()
                    Button("Next") { shift(1) }.disabled(!canGoForward)
                }
                if loading { Text("Loading receipts...").foregroundStyle(FieldColor.muted) }
                Text(formatDollars(monthRows.reduce(0) { $0 + ($1.cents ?? 0) })).font(.largeTitle.weight(.bold))
                Text("Year to date \(formatDollars(yearRows.reduce(0) { $0 + ($1.cents ?? 0) }))")
                    .foregroundStyle(FieldColor.muted)
                let missing = rows.filter { $0.cents == nil }.count
                if missing > 0 {
                    Text("\(missing) receipts have no amount and are not counted.").foregroundStyle(FieldColor.rust)
                }
                FieldButton(title: "Export CSV", prominent: false) { exportSpan = .csv }
                FieldButton(title: "Export photos (zip)", prominent: false) { exportSpan = .zip }
                ForEach(monthRows) { row in
                    Button {
                        if let job = model.jobs.first(where: { $0.workOrder == row.workOrder }) {
                            model.receiptsFromOverview = true
                            model.openExisting(job)
                            model.openReceipts()
                        }
                    } label: {
                        FieldCard {
                            Text("\(row.vendor.isEmpty ? "Receipt" : row.vendor) · \(row.workOrder)")
                            Text("\(row.category) \(row.cents.map(formatDollars) ?? "")")
                                .foregroundStyle(FieldColor.muted)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(20)
        }
        .navigationTitle("Receipts")
        .onAppear { reload() }
        .confirmationDialog("Export", isPresented: exportShown, titleVisibility: .visible) {
            Button("This month") { export(.month) }
            Button("This year") { export(.year) }
            Button("All") { export(.all) }
            Button("Cancel", role: .cancel) { exportSpan = nil }
        }
    }

    private var exportShown: Binding<Bool> {
        Binding(get: { exportSpan != nil }, set: { if !$0 { exportSpan = nil } })
    }

    private var monthTitle: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "MMMM yyyy"
        return formatter.string(from: month)
    }

    private var monthRows: [OverviewReceipt] {
        rows.filter { sameMonth($0.date, month) && $0.cents != nil }
    }

    private var yearRows: [OverviewReceipt] {
        let year = Calendar.current.component(.year, from: month)
        return rows.filter { row in
            guard let date = row.date, Calendar.current.component(.year, from: date) == year, let _ = row.cents else { return false }
            return true
        }
    }

    private var canGoForward: Bool {
        let cal = Calendar.current
        let newest = rows.compactMap(\.date).max() ?? Date()
        let cap = max(newest, Date())
        return cal.component(.year, from: month) < cal.component(.year, from: cap)
            || (cal.component(.year, from: month) == cal.component(.year, from: cap) && cal.component(.month, from: month) < cal.component(.month, from: cap))
    }

    private func shift(_ delta: Int) {
        if let next = Calendar.current.date(byAdding: .month, value: delta, to: month) { month = next }
    }

    private func sameMonth(_ date: Date?, _ month: Date) -> Bool {
        guard let date else { return false }
        let cal = Calendar.current
        return cal.component(.year, from: date) == cal.component(.year, from: month)
            && cal.component(.month, from: date) == cal.component(.month, from: month)
    }

    private func reload() {
        loading = true
        var next: [OverviewReceipt] = []
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        for job in model.jobs {
            let entries = model.store.readReceipts(folder: job.folder)
            let photos = model.store.listMedia(folder: job.folder).filter { $0.kind == .receipt }
            let byName = Dictionary(entries.map { ($0.fileName, $0) }, uniquingKeysWith: { first, _ in first })
            for photo in photos {
                let entry = byName[photo.name]
                next.append(OverviewReceipt(
                    workOrder: job.workOrder,
                    customer: job.customerName,
                    vendor: entry?.vendor ?? "",
                    category: entry?.category ?? "",
                    cents: entry?.amountCents,
                    note: entry?.note ?? "",
                    fileName: photo.name,
                    url: photo.url,
                    date: formatter.date(from: entry?.date ?? "")
                ))
            }
        }
        rows = next
        loading = false
    }

    private func export(_ span: Span) {
        let chosen = rows.filter { row in
            switch span {
            case .all: return true
            case .year: return yearRows.contains(where: { $0.id == row.id }) || (row.date == nil && span == .year && false)
            case .month: return monthRows.contains(where: { $0.id == row.id })
            }
        }
        let picked = span == .all ? rows : (span == .year ? rows.filter { row in
            guard let date = row.date else { return false }
            return Calendar.current.component(.year, from: date) == Calendar.current.component(.year, from: month)
        } : rows.filter { sameMonth($0.date, month) })
        if exportSpan == .csv { model.shareReceiptCSV(picked) } else { model.shareReceiptZip(picked) }
        exportSpan = nil
        _ = chosen
    }
}

enum ExportSpan { case csv, zip }
enum Span { case month, year, all }

struct OverviewReceipt: Identifiable {
    var workOrder: String
    var customer: String
    var vendor: String
    var category: String
    var cents: Int?
    var note: String
    var fileName: String
    var url: URL
    var date: Date?
    var id: String { workOrder + "/" + fileName }
}

struct ImportedArchiveView: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Imported items").font(.title3.weight(.semibold))
                Text("Nothing in this archive can be moved into the job until you choose it here.")
                    .foregroundStyle(FieldColor.muted)
                if bundles.isEmpty {
                    MutedText(text: "Nothing in this archive.")
                }
                ForEach(bundles, id: \.path) { folder in
                    FieldCard {
                        Text(folder.lastPathComponent).font(.headline)
                        ForEach(files(in: folder), id: \.path) { url in
                            HStack {
                                Text(url.lastPathComponent).lineLimit(1)
                                Spacer()
                                if !url.lastPathComponent.lowercased().contains("signature") {
                                    Button("Move to job") { model.moveArchiveFile(url) }
                                } else {
                                    Button("Open") { model.previewURL = url }
                                }
                            }
                            .font(.subheadline)
                        }
                    }
                }
                FieldButton(title: "Mark reviewed", prominent: false, action: model.markReviewed)
            }
            .padding(20)
        }
    }

    private var bundles: [URL] {
        guard let root = model.folderURL?.appendingPathComponent("Imported") else { return [] }
        let urls = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return urls.filter { url in
            var isDir: ObjCBool = false
            let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
            return exists && isDir.boolValue && !url.lastPathComponent.hasPrefix("_incoming_") && !url.lastPathComponent.hasPrefix(".")
        }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    private func files(in folder: URL) -> [URL] {
        guard let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isDirectoryKey]) else { return [] }
        var urls: [URL] = []
        for case let url as URL in enumerator {
            let name = url.lastPathComponent
            if name.hasPrefix(".") || name.hasSuffix(".json") { continue }
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue { continue }
            urls.append(url)
        }
        return urls
    }
}
