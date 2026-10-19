import CraveyCore
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct JobView: View {
    @EnvironmentObject private var model: AppModel
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var videoItem: PhotosPickerItem?
    @State private var cameraMode: CameraPicker.Mode?
    @State private var showFilesPicker = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                details
                SectionTitle(text: "Checklist")
                MutedText(text: checklistProgress(model.checklist))
                FieldButton(title: "Checklist", enabled: model.busy == nil, action: model.openChecklist)
                FieldButton(title: "Materials", enabled: model.busy == nil, action: model.openMaterials)
                MutedText(text: materialsProgress(model.materials))
                SectionTitle(text: "Photos and videos")
                MutedText(text: "Photos and videos are compressed as they are saved. Videos in this job are named with _compressed. The originals in your library stay as they are.")
                MutedText(text: "Check files to share or delete them. Delete removes the copy in this job. The original on this iPhone stays.")
                PhotosPicker(selection: $photoItems, maxSelectionCount: 20, matching: .images) {
                    label("Add photos")
                }
                .disabled(model.busy != nil)
                Button("Take photo") { openCamera(.photo) }
                    .buttonStyle(OutlineButtonStyle())
                    .disabled(model.busy != nil)
                PhotosPicker(selection: $videoItem, matching: .videos) {
                    label("Add videos")
                }
                .disabled(model.busy != nil)
                Button("Record video") { openCamera(.video) }
                    .buttonStyle(OutlineButtonStyle())
                    .disabled(model.busy != nil)
                mediaList(title: "Photos", empty: "No photos saved into this job yet.", kind: .photo)
                mediaList(title: "Videos", empty: "No videos saved into this job yet.", kind: .video)
                SectionTitle(text: "Paperwork")
                MutedText(text: "City, customer, technicians, and the date above are printed on the PDFs.")
                FieldButton(title: "Signatures", enabled: model.busy == nil, action: model.openSignatures)
                if model.signaturesSaved {
                    MutedText(text: "Client and technician signatures are saved in this job, including a signatures PDF. Save the work order or rewrite again to print them there too.")
                }
                FieldButton(title: "Work order PDF", enabled: model.busy == nil, action: model.openWorkOrder)
                FieldButton(title: "Rewrite PDF", prominent: false, rust: true, enabled: model.busy == nil, action: model.openRewrite)
                mediaList(title: "PDFs", empty: "No PDFs yet. They show up here after you save one.", kind: .pdf)
                SectionTitle(text: "Folder")
                Text(model.shortPath()).font(.body.weight(.semibold))
                Text(model.absolutePath())
                    .font(.caption.monospaced())
                    .foregroundStyle(FieldColor.muted)
                FieldButton(title: "Open in Files", prominent: false, enabled: model.busy == nil) {
                    showFilesPicker = true
                }
                FieldButton(title: "Share folder", prominent: false, enabled: model.busy == nil, action: model.shareFolder)
                Button("Copy path") {
                    UIPasteboard.general.string = model.absolutePath()
                    model.notice = "Folder path copied."
                }
            }
            .padding(20)
            .padding(.bottom, model.selected.isEmpty ? 0 : 72)
        }
        .scrollContentBackground(.hidden)
        .navigationTitle(model.draft.workOrder.isEmpty ? "Work order" : model.draft.workOrder)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(FieldColor.navy, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .safeAreaInset(edge: .bottom) {
            if !model.selected.isEmpty {
                HStack {
                    Button("Share \(model.selected.count)") { model.shareSelected() }
                    Spacer()
                    Button("Delete") { model.askDeleteSelected() }
                        .foregroundStyle(FieldColor.rust)
                    Spacer()
                    Button("Clear") { model.selected = [] }
                }
                .padding()
                .background(.white)
            }
        }
        .onChange(of: photoItems) { _, items in
            guard !items.isEmpty else { return }
            Task {
                var images: [UIImage] = []
                for item in items {
                    if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                        images.append(image)
                    }
                }
                photoItems = []
                model.importImages(images)
            }
        }
        .onChange(of: videoItem) { _, item in
            guard let item else { return }
            Task {
                if let movie = try? await item.loadTransferable(type: VideoTransfer.self) {
                    model.importVideo(at: movie.url)
                }
                videoItem = nil
            }
        }
        .fullScreenCover(item: $cameraMode) { mode in
            CameraPicker(mode: mode) { image in
                model.importImages([image])
            } onVideo: { url in
                model.importVideo(at: url)
            }
        }
        .sheet(isPresented: $showFilesPicker) {
            if let folder = model.folderURL {
                FilesPicker(url: folder)
            }
        }
    }

    private func openCamera(_ mode: CameraPicker.Mode) {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            model.notice = "The camera isn't available here."
            return
        }
        cameraMode = mode
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Job details").font(.title3.weight(.semibold))
            labeled("City & state", text: city)
            labeled("Customer", text: customer)
            labeled("Technician 1", text: tech1)
            labeled("Technician 2", text: tech2)
            labeled("Date", text: date)
        }
    }

    private var city: Binding<String> { binding(\.cityState) }
    private var customer: Binding<String> { binding(\.customerName) }
    private var tech1: Binding<String> { binding(\.technician1) }
    private var tech2: Binding<String> { binding(\.technician2) }
    private var date: Binding<String> { binding(\.reportDate) }

    private func binding(_ keyPath: WritableKeyPath<JobDraft, String>) -> Binding<String> {
        Binding(
            get: { model.draft[keyPath: keyPath] },
            set: { newValue in model.updateDraft { $0[keyPath: keyPath] = newValue } }
        )
    }

    private func labeled(_ title: String, text: Binding<String>) -> some View {
        TextField(title, text: text, prompt: Text(title))
            .textFieldStyle(.roundedBorder)
            .font(.body)
    }

    private func label(_ title: String) -> some View {
        Text(title)
            .font(.body.weight(.semibold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .foregroundStyle(.white)
            .background(FieldColor.navy, in: RoundedRectangle(cornerRadius: 12))
    }

    private func mediaList(title: String, empty: String, kind: MediaKind) -> some View {
        let files = model.media.filter { $0.kind == kind }
        return VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            if files.isEmpty {
                MutedText(text: empty)
            } else {
                ForEach(files) { file in
                    MediaRow(file: file)
                }
            }
        }
    }
}

private struct OutlineButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .foregroundStyle(FieldColor.navy)
            .background(
                RoundedRectangle(cornerRadius: 12).stroke(FieldColor.navy, lineWidth: 1.5)
            )
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

private struct MediaRow: View {
    @EnvironmentObject private var model: AppModel
    let file: SavedFile

    var body: some View {
        HStack(spacing: 12) {
            Button {
                model.toggleSelected(file)
            } label: {
                Image(systemName: model.selected.contains(file.url.path) ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(FieldColor.navy)
            }
            FileThumb(url: file.url, kind: file.kind)
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 4) {
                Text(file.name).lineLimit(2)
                HStack {
                    Button("Open") { model.previewURL = file.url }
                    Button("Rename") {
                        model.renameText = file.name
                        model.filePendingRename = file
                    }
                    Button("Delete") { model.filePendingDelete = file }
                }
                .font(.subheadline)
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .background(FieldColor.card, in: RoundedRectangle(cornerRadius: 12))
    }
}

private struct FileThumb: View {
    let url: URL
    let kind: MediaKind
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            FieldColor.line
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Text(kind == .photo ? "Photo" : kind == .video ? "Video" : "PDF")
                    .font(.caption.weight(.semibold))
            }
            if kind == .video {
                Image(systemName: "play.fill").foregroundStyle(.white).shadow(radius: 2)
            }
        }
        .task(id: url) { image = await ThumbnailLoader.image(for: url, kind: kind) }
    }
}

struct VideoTransfer: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let copy = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mov")
            if FileManager.default.fileExists(atPath: copy.path) {
                try FileManager.default.removeItem(at: copy)
            }
            try FileManager.default.copyItem(at: received.file, to: copy)
            return VideoTransfer(url: copy)
        }
    }
}
