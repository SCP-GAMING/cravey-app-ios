import CraveyCore
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct JobView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showAddPdf = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                FieldCard {
                    Text("Job details").font(InterFont.body(18, weight: .semibold, relative: .headline))
                    statusRow
                    ScanButton()
                    field("City and state", text: city, limit: 240)
                    field("Customer name", text: customer, limit: 240)
                    HStack {
                        field("Customer address", text: address, limit: 240)
                        Button(action: model.directionsForAddress) { Image(systemName: "arrow.triangle.turn.up.right.diamond").frame(width: 44, height: 44) }
                            .accessibilityLabel("Directions")
                        Button(action: model.copyAddress) { Image(systemName: "doc.on.doc").frame(width: 44, height: 44) }
                            .accessibilityLabel("Copy address")
                    }
                    HStack {
                        field("Customer phone", text: phone, limit: 40, keyboard: .phonePad)
                        Button(action: model.callCustomer) { Image(systemName: "phone").frame(width: 44, height: 44) }
                            .accessibilityLabel("Call")
                        Button(action: model.textCustomer) { Image(systemName: "message").frame(width: 44, height: 44) }
                            .accessibilityLabel("Message")
                    }
                    field("Technician 1", text: tech1, limit: 240)
                    field("Technician 2", text: tech2, limit: 240)
                    field("Date", text: date, limit: 240)
                }
                FieldCard {
                    rowLink("Checklist", checklistProgress(model.checklist), model.openChecklist)
                    rowLink("Materials", materialsProgress(model.materials), model.openMaterials)
                    rowLink("Receipts", receiptTileSubtitle(
                        photoNames: model.media.filter { $0.kind == .receipt }.map(\.name),
                        entries: model.receipts
                    )) {
                        model.receiptsFromOverview = false
                        model.openReceipts()
                    }
                }
                GalleryStrip()
                CaptureButtons()
                FieldButton(title: "Open gallery", prominent: false, enabled: model.busy == nil, action: model.openGallery)
                FieldCard {
                    MutedText(text: "City, customer, address, technicians, and the date above are printed on the PDFs.")
                    FieldButton(title: "Signatures", enabled: model.busy == nil, action: model.openSignatures)
                    if model.signaturesSaved {
                        MutedText(text: "Client and technician signatures are saved in this job, including a signatures PDF. Save the work order or rewrite again to print them there too.")
                    }
                    FieldButton(title: "Work order PDF", enabled: model.busy == nil, action: model.openWorkOrder)
                    FieldButton(title: "Rewrite PDF", prominent: false, rust: true, enabled: model.busy == nil, action: model.openRewrite)
                    FieldButton(title: "Equipment", prominent: false, enabled: model.busy == nil, action: model.openEquipment)
                    MutedText(text: equipmentProgress(model.equipment))
                    FieldButton(title: "HVAC Summary", prominent: false, enabled: model.busy == nil, action: model.openSummary)
                    MutedText(text: "Airflow by room. " + summaryProgress(model.draft.summary))
                }
                Text("PDFs").font(InterFont.body(18, weight: .semibold, relative: .headline))
                FieldButton(title: "Add PDF from phone", prominent: false, enabled: model.busy == nil) { showAddPdf = true }
                    // On its own background view so it never clashes with another file picker on the page.
                    .background(
                        Color.clear.fileImporter(
                            isPresented: $showAddPdf,
                            allowedContentTypes: [.pdf],
                            allowsMultipleSelection: true
                        ) { picked in
                            if case .success(let urls) = picked { model.addPdfs(urls) }
                        }
                    )
                MutedText(text: "For a PDF you already have, like the original work order. It is copied into this job and goes in the job zip.")
                let pdfs = model.media.filter { $0.kind == .pdf }
                if pdfs.isEmpty {
                    MutedText(text: "No PDFs yet. They show up here after you save or add one.")
                }
                ForEach(pdfs) { file in
                    JobFileRow(file: file, includeSharePrint: true)
                }
                TripCard(weekly: model.weekly, truck: model.truck)
                FinishCard()
                Text("Folder").font(InterFont.body(18, weight: .semibold, relative: .headline))
                Text(model.shortPath()).font(.body.weight(.semibold))
                Text(model.absolutePath())
                    .font(.caption.monospaced())
                    .foregroundStyle(FieldColor.muted)
                    .textSelection(.enabled)
                FieldButton(title: "Open in Files", prominent: false, enabled: model.busy == nil, action: model.openInFiles)
                FieldButton(title: "Share folder", prominent: false, enabled: model.busy == nil, action: model.shareFolder)
                FieldButton(title: "Save job zip to phone", prominent: false, enabled: model.busy == nil, action: model.saveJobZip)
                Button("Copy path", action: model.copyPath)
                    .font(InterFont.body(16, weight: .semibold))
                if model.importedMovable > 0 {
                    FieldCard {
                        Text("Imported items").font(InterFont.body(18, weight: .semibold, relative: .headline))
                        MutedText(text: "Something in this archive can still be moved into the job.")
                        FieldButton(title: "Review imported items", prominent: false, action: model.openImported)
                    }
                }
                if model.showArchiveLink {
                    Button("View imported archive", action: model.openImported)
                        .font(InterFont.body(16, weight: .semibold))
                }
            }
            .padding(20)
            .padding(.bottom, model.selected.isEmpty ? 0 : 88)
        }
        .safeAreaInset(edge: .bottom) {
            if !model.selected.isEmpty { SelectionBar() }
        }
    }

    private var statusRow: some View {
        HStack {
            ForEach(JobStatuses.choices, id: \.self) { status in
                Button(JobStatuses.label(status)) {
                    if model.draft.status != status { model.setStatus(status) }
                }
                .font(InterFont.body(14, weight: .semibold, relative: .footnote))
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(model.draft.status == status ? FieldColor.navy : Color.clear, in: Capsule())
                .foregroundStyle(model.draft.status == status ? Color.white : FieldColor.navy)
                .overlay(Capsule().stroke(FieldColor.navy, lineWidth: 1))
            }
        }
    }

    private func rowLink(_ title: String, _ subtitle: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(InterFont.body(17, weight: .semibold))
                    Text(subtitle).font(InterFont.body(15, relative: .subheadline)).foregroundStyle(FieldColor.muted)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(FieldColor.muted)
            }
        }
        .buttonStyle(.plain)
        .disabled(model.busy != nil)
    }

    private func field(_ title: String, text: Binding<String>, limit: Int, keyboard: UIKeyboardType = .default) -> some View {
        TextField(title, text: text, prompt: Text(title))
            .textFieldStyle(.roundedBorder)
            .keyboardType(keyboard)
            .onChange(of: text.wrappedValue) { value in
                let single = String(singleLine(value).prefix(limit))
                if single != value { text.wrappedValue = single }
            }
    }

    private var city: Binding<String> { binding(\.cityState) }
    private var customer: Binding<String> { binding(\.customerName) }
    private var address: Binding<String> { binding(\.customerAddress) }
    private var phone: Binding<String> {
        Binding(
            get: { model.draft.customerPhone },
            set: { newValue in model.updateDraft { $0.customerPhone = PhoneNumbers.filterTyped(newValue) } }
        )
    }
    private var tech1: Binding<String> { binding(\.technician1) }
    private var tech2: Binding<String> { binding(\.technician2) }
    private var date: Binding<String> { binding(\.reportDate) }

    private func binding(_ keyPath: WritableKeyPath<JobDraft, String>) -> Binding<String> {
        Binding(
            get: { model.draft[keyPath: keyPath] },
            set: { newValue in model.updateDraft { $0[keyPath: keyPath] = newValue } }
        )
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
