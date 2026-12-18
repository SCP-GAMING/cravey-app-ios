import CraveyCore
import PhotosUI
import SwiftUI

struct WorkOrderView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Work order").font(.title.weight(.semibold))
                MutedText(text: "Each problem starts with two lines. If the text is longer, the row grows. Tap Speak to dictate a field.")
                HeaderSummary(draft: model.draft)
                ForEach(Array(model.draft.problems.enumerated()), id: \.element.id) { index, problem in
                    FieldCard {
                        rowTitle("Problem \(index + 1)", showRemove: model.draft.problems.count > 1 || problem.hasText) {
                            model.updateDraft { draft in
                                draft.problems.removeAll { $0.id == problem.id }
                                if draft.problems.isEmpty { draft.problems = [ProblemEntry(id: UUID().uuidString)] }
                            }
                        }
                        Button {
                            model.setProblemDone(problem.id, !problem.done)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: problem.done ? "checkmark.square.fill" : "square").font(.title2)
                                Text(problem.done ? "Done \u{2014} this work is finished" : "Done")
                                    .font(.body.weight(.semibold))
                                Spacer(minLength: 0)
                            }
                            .foregroundStyle(problem.done ? FieldColor.navy : FieldColor.muted)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!problem.hasText)
                        .accessibilityValue(problem.done ? "Done" : "Not done")
                        GrowingField(label: "Complaint / problem", text: problemText(problem.id, \.complaint))
                        GrowingField(label: "Notes", text: problemText(problem.id, \.notes))
                        GrowingField(label: "Solution", text: problemText(problem.id, \.solution))
                    }
                }
                FieldButton(title: "Add another problem", prominent: false, enabled: model.busy == nil) {
                    model.updateDraft { $0.problems.append(ProblemEntry(id: UUID().uuidString)) }
                }
                FieldCard {
                    Text("Photos on the report").font(.title3.weight(.semibold))
                    MutedText(text: "Pick photos from this job to print on the service report. Up to 16.")
                    FieldButton(title: "Add photos from this job", prominent: false, enabled: model.busy == nil) {
                        model.reportPicker = true
                    }
                    ForEach(Array(model.draft.reportPhotos.enumerated()), id: \.element.fileName) { index, photo in
                        HStack {
                            Text(photo.fileName).lineLimit(1)
                            Spacer()
                            Button("Remove") { model.updateDraft { $0.reportPhotos.removeAll { $0.fileName == photo.fileName } } }
                        }
                        PhotoLabelChips(selected: photo.tag) { code in
                            model.updateDraft { draft in
                                guard draft.reportPhotos.indices.contains(index), draft.reportPhotos[index].fileName == photo.fileName else { return }
                                draft.reportPhotos[index].tag = code
                            }
                        }
                        TextField("Caption", text: caption(photo.fileName))
                            .textFieldStyle(.roundedBorder)
                    }
                }
                .sheet(isPresented: $model.reportPicker) { ReportPhotoPicker() }
                FieldButton(title: "Save work order PDF", enabled: model.busy == nil, action: model.generateWorkOrder)
            }
            .padding(20)
        }
        .scrollContentBackground(.hidden)
        .navigationTitle("Work order PDF")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(FieldColor.navy, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
    }

    private func problemText(_ id: String, _ keyPath: WritableKeyPath<ProblemEntry, String>) -> Binding<String> {
        Binding(
            get: { model.draft.problems.first { $0.id == id }?[keyPath: keyPath] ?? "" },
            set: { newValue in
                model.updateDraft { draft in
                    guard let index = draft.problems.firstIndex(where: { $0.id == id }) else { return }
                    draft.problems[index][keyPath: keyPath] = newValue
                }
            }
        )
    }

    private func caption(_ name: String) -> Binding<String> {
        Binding(
            get: { model.draft.reportPhotos.first { $0.fileName == name }?.caption ?? "" },
            set: { newValue in
                model.updateDraft { draft in
                    guard let index = draft.reportPhotos.firstIndex(where: { $0.fileName == name }) else { return }
                    draft.reportPhotos[index].caption = sanitizeReportCaption(newValue)
                }
            }
        )
    }
}

struct RewriteView: View {
    @EnvironmentObject private var model: AppModel
    @State private var photoItem: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Rewrite").font(.title.weight(.semibold))
                MutedText(text: "Use this when the job on paper is not the job in front of you. Tap Speak to dictate a field. Each item prints with room for the part or material, the issue, and measurements.")
                HeaderSummary(draft: model.draft)
                ForEach(Array(model.draft.rewrites.enumerated()), id: \.element.id) { index, item in
                    FieldCard {
                        rowTitle("Item \(index + 1)", showRemove: model.draft.rewrites.count > 1 || item.hasText) {
                            model.updateDraft { draft in
                                draft.rewrites.removeAll { $0.id == item.id }
                                if draft.rewrites.isEmpty { draft.rewrites = [RewriteItem(id: UUID().uuidString)] }
                            }
                        }
                        GrowingField(label: "Part/Material", text: rewriteText(item.id, \.part))
                        GrowingField(label: "Issue/Problem", text: rewriteText(item.id, \.reason))
                        GrowingField(label: "Details/Measurements/Notes", text: rewriteText(item.id, \.details))
                        RewritePhotoStrip(item: item) { photoItem = item.id }
                    }
                }
                FieldButton(title: "Add another item", prominent: false, enabled: model.busy == nil) {
                    model.updateDraft { $0.rewrites.append(RewriteItem(id: UUID().uuidString)) }
                }
                FieldButton(title: "Save rewrite PDF", prominent: false, rust: true, enabled: model.busy == nil, action: model.generateRewrite)
            }
            .padding(20)
        }
        .scrollContentBackground(.hidden)
        .sheet(item: Binding(get: { photoItem.map(RewritePhotoTarget.init) }, set: { photoItem = $0?.id })) { target in
            RewritePhotoPicker(itemID: target.id)
        }
        .navigationTitle("Rewrite PDF")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(FieldColor.navy, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
    }

    private func rewriteText(_ id: String, _ keyPath: WritableKeyPath<RewriteItem, String>) -> Binding<String> {
        Binding(
            get: { model.draft.rewrites.first { $0.id == id }?[keyPath: keyPath] ?? "" },
            set: { newValue in
                model.updateDraft { draft in
                    guard let index = draft.rewrites.firstIndex(where: { $0.id == id }) else { return }
                    draft.rewrites[index][keyPath: keyPath] = newValue
                }
            }
        )
    }
}

private struct ReportPhotoPicker: View {
    @EnvironmentObject private var model: AppModel
    @State private var chosen: Set<String> = []
    var body: some View {
        NavigationStack {
            ScrollView {
                let photos = model.media.filter { $0.kind == .photo }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100))]) {
                    ForEach(photos) { file in
                        Button {
                            if chosen.contains(file.name) { chosen.remove(file.name) } else if chosen.count < reportPhotoLimit { chosen.insert(file.name) }
                        } label: {
                            ZStack(alignment: .topTrailing) {
                                FileThumb(url: file.url, kind: .photo).frame(height: 100)
                                if chosen.contains(file.name) {
                                    Image(systemName: "checkmark.circle.fill").padding(4)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(16)
            }
            .navigationTitle("\(chosen.count) selected")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        // Photos already on the report keep their place, caption, and tag. New ones go
                        // on the end in gallery order, starting with their gallery label.
                        let available = model.media.filter { $0.kind == .photo }.map(\.name)
                        model.updateDraft { draft in
                            draft.reportPhotos = commitReportPhotoSelection(
                                existing: draft.reportPhotos,
                                chosen: chosen,
                                available: available,
                                labels: draft.photoLabels
                            )
                        }
                        model.reportPicker = false
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { model.reportPicker = false }
                }
            }
        }
        .onAppear { chosen = Set(model.draft.reportPhotos.map(\.fileName)) }
    }
}

private struct HeaderSummary: View {
    let draft: JobDraft
    var body: some View {
        let people = [draft.technician1, draft.technician2].filter { !$0.isEmpty }.joined(separator: " · ")
        let lines = [draft.cityState, draft.customerName, draft.customerAddress, people, draft.reportDate].filter { !$0.isEmpty }
        return FieldCard {
            Text(draft.workOrder.isEmpty ? "Work order" : draft.workOrder).fontWeight(.semibold)
            if lines.isEmpty {
                MutedText(text: "Add the city, customer, and technicians on the job screen if you want them on the PDF.")
            } else {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Text(line)
                }
            }
        }
    }
}

private func rowTitle(_ title: String, showRemove: Bool, remove: @escaping () -> Void) -> some View {
    HStack {
        Text(title).font(.title3.weight(.semibold))
        Spacer()
        if showRemove {
            Button("Remove", action: remove)
        }
    }
}

struct GrowingField: View {
    let label: String
    @Binding var text: String
    @ObservedObject private var dictation = Dictation.shared
    @State private var fieldID = UUID().uuidString
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let listening = dictation.isListening(fieldID)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label).font(.subheadline.weight(.semibold))
                Spacer()
                if listening {
                    Label("Listening…", systemImage: "mic.fill")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
                Button(listening ? "Stop" : "Speak") {
                    let binding = $text
                    dictation.toggle(field: fieldID, current: text) { newText in
                        binding.wrappedValue = newText
                    } fail: { message in
                        model.notice = message
                    }
                }
                .font(.subheadline.weight(.semibold))
            }
            TextField(label, text: $text, axis: .vertical)
                .lineLimit(2...8)
                .textFieldStyle(.roundedBorder)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.red, lineWidth: listening ? 2 : 0))
        }
        .onDisappear {
            if dictation.isListening(fieldID) { dictation.finish() }
        }
    }
}


struct RewritePhotoTarget: Identifiable {
    let id: String
}

/// The photos on one rewrite item and the button that opens its picker.
struct RewritePhotoStrip: View {
    @EnvironmentObject private var model: AppModel
    let item: RewriteItem
    let onOpen: () -> Void

    var body: some View {
        let files = item.photos.compactMap { name in model.media.first { $0.kind == .photo && $0.name == name } }
        if !files.isEmpty {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                ForEach(files) { file in
                    Color.clear
                        .aspectRatio(1, contentMode: .fit)
                        .overlay(FileThumb(url: file.url, kind: .photo))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
        }
        FieldButton(title: item.photos.isEmpty ? "Add photos" : "Photos (\(item.photos.count))", prominent: false, enabled: model.busy == nil, action: onOpen)
    }
}

/// Photos for one rewrite item. Tapping a photo adds or removes it right away. Photos taken
/// or added here go into the job and onto this item.
private struct RewritePhotoPicker: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let itemID: String
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var camera: CameraPicker.Mode?
    @State private var cameraAgain = false
    /// Photo names before an add started; anything new after it goes on this item.
    @State private var before: Set<String>?

    private var item: RewriteItem? { model.draft.rewrites.first { $0.id == itemID } }
    private var index: Int { (model.draft.rewrites.firstIndex { $0.id == itemID } ?? 0) + 1 }
    private var photoNames: Set<String> { Set(model.media.filter { $0.kind == .photo }.map(\.name)) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    MutedText(text: "Tap photos to put them on this item. New photos you take or add here go on this item and into the job.")
                    HStack(spacing: 8) {
                        if UIImagePickerController.isSourceTypeAvailable(.camera) {
                            Button("Take photo") {
                                before = photoNames
                                camera = .photo
                            }
                            .buttonStyle(OutlineButtonStyle())
                        }
                        PhotosPicker(selection: $pickerItems, maxSelectionCount: rewritePhotoLimit, matching: .images) {
                            Text("Add from phone")
                                .font(.body.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .foregroundStyle(FieldColor.navy)
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(FieldColor.navy, lineWidth: 1.5))
                        }
                    }
                    .disabled(model.busy != nil || (item?.photos.count ?? 0) >= rewritePhotoLimit)
                    let photos = model.media.filter { $0.kind == .photo }
                    if photos.isEmpty {
                        MutedText(text: "No photos in this job yet. Take one above.")
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 8)], spacing: 8) {
                        ForEach(photos) { file in
                            let on = item?.photos.contains(file.name) ?? false
                            Button { toggle(file.name, on: on) } label: {
                                Color.clear
                                    .aspectRatio(1, contentMode: .fit)
                                    .overlay(FileThumb(url: file.url, kind: .photo))
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                    .overlay(alignment: .topTrailing) {
                                        Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                            .font(.title2)
                                            .foregroundStyle(on ? FieldColor.navy : .white)
                                            .padding(4)
                                    }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(file.name)
                            .accessibilityValue(on ? "On this item" : "Not on this item")
                        }
                    }
                }
                .padding(16)
            }
            .navigationTitle("Item \(index) photos (\(item?.photos.count ?? 0) of \(rewritePhotoLimit))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .onChange(of: pickerItems) { items in
            guard !items.isEmpty else { return }
            before = photoNames
            Task {
                model.busy = "Compressing photos\u{2026}"
                var images: [UIImage] = []
                for picked in items {
                    if let data = try? await picked.loadTransferable(type: Data.self), let image = UIImage(data: data) { images.append(image) }
                }
                model.busy = nil
                model.importImages(images, stamp: [], kind: .photo)
                pickerItems = []
            }
        }
        .onChange(of: model.media.map(\.name)) { _ in attachNew() }
        .fullScreenCover(item: $camera, onDismiss: {
            if cameraAgain && (item?.photos.count ?? 0) < rewritePhotoLimit {
                cameraAgain = false
                DispatchQueue.main.async { camera = .photo }
            } else {
                cameraAgain = false
                model.endCameraRun()
            }
        }) { mode in
            CameraPicker(mode: mode) { image in
                let line = model.draft.workOrder.isEmpty ? "Work order" : model.draft.workOrder
                model.importCameraPhoto(image, stamp: [line])
                cameraAgain = true
            } onVideo: { _ in }
            .ignoresSafeArea()
        }
    }

    private func toggle(_ name: String, on: Bool) {
        if on {
            model.updateDraft { draft in
                guard let i = draft.rewrites.firstIndex(where: { $0.id == itemID }) else { return }
                draft.rewrites[i].photos.removeAll { $0 == name }
            }
        } else if (item?.photos.count ?? 0) >= rewritePhotoLimit {
            model.notice = "Up to \(rewritePhotoLimit) photos per item."
        } else {
            attach([name])
        }
    }

    private func attach(_ names: [String]) {
        guard !names.isEmpty else { return }
        var over = 0
        model.updateDraft { draft in
            let result = addRewritePhotos(draft.rewrites, id: itemID, names: names)
            draft.rewrites = result.0
            over = result.1
        }
        if over > 0 { model.notice = "Up to \(rewritePhotoLimit) photos per item. The new photos are still saved in the job." }
    }

    private func attachNew() {
        guard let start = before else { return }
        let now = photoNames
        let fresh = model.media.filter { $0.kind == .photo && !start.contains($0.name) }.map(\.name)
        before = now
        attach(fresh)
    }
}
