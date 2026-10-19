import CraveyCore
import SwiftUI

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            NavigationStack(path: $model.path) {
                HomeView()
                    .navigationDestination(for: Route.self) { route in
                        switch route {
                        case .job: JobView()
                        case .workOrder: WorkOrderView()
                        case .rewrite: RewriteView()
                        case .checklist: ChecklistView()
                        case .materials: MaterialsView()
                        case .signatures: SignatureView()
                        case .legal: LegalView()
                        }
                    }
            }
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
            if let busy = model.busy {
                Color.black.opacity(0.45).ignoresSafeArea()
                ProgressView(busy)
                    .padding(24)
                    .background(.white, in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .background {
            ZStack {
                FieldColor.manila
                Image("Logo")
                    .resizable()
                    .scaledToFit()
                    .opacity(0.38)
                    .padding(.horizontal, 36)
                    .offset(y: 24)
            }
            .ignoresSafeArea()
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                if let notice = model.notice {
                    Text(notice)
                        .font(.subheadline)
                        .frame(maxWidth: .infinity)
                        .padding(10)
                        .background(FieldColor.navy)
                        .foregroundStyle(.white)
                }
                Divider()
                if !model.hidesCompanyLine {
                    Text("Cravey Contractors LLC- Revised on 10/17/2026")
                        .font(.caption2)
                        .foregroundStyle(FieldColor.muted)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(FieldColor.manila)
                }
            }
        }
        .tint(FieldColor.navy)
        .task { model.resumeLastJobIfNeeded() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { model.flushSave() }
        }
        .onChange(of: model.notice) { _, notice in
            guard notice != nil else { return }
            Task {
                try? await Task.sleep(nanoseconds: 2_600_000_000)
                model.notice = nil
            }
        }
        .alert("Couldn't finish that", isPresented: alertShown) {
            Button("OK", role: .cancel) { model.alertMessage = nil }
        } message: {
            Text(model.alertMessage ?? "")
        }
        .alert("Delete this job and all its files?", isPresented: jobDeleteShown) {
            Button("Delete job", role: .destructive) { model.confirmDeleteJob() }
            Button("Cancel", role: .cancel) { model.jobPendingDelete = nil }
        }
        .alert("Delete this file?", isPresented: fileDeleteShown) {
            Button("Delete", role: .destructive) { model.confirmDeleteFile() }
            Button("Cancel", role: .cancel) { model.filePendingDelete = nil }
        } message: {
            Text("This removes the copy in this job. The original on this iPhone stays.")
        }
        .alert("Delete these files?", isPresented: selectedDeleteShown) {
            Button("Delete", role: .destructive) { model.confirmDeleteSelected() }
            Button("Cancel", role: .cancel) { model.confirmSelectedDelete = false }
        } message: {
            Text("This removes the copies in this job. The originals on this iPhone stay.")
        }
        .alert("Rename file", isPresented: renameShown) {
            TextField("Name", text: $model.renameText)
            Button("Rename") { model.confirmRename() }
            Button("Cancel", role: .cancel) { model.filePendingRename = nil }
        } message: {
            Text("The original extension stays on the file.")
        }
        .sheet(item: $model.sharePayload) { payload in
            ShareSheet(urls: payload.urls)
        }
        .sheet(item: previewBinding) { item in
            QuickLookPreview(url: item.url)
        }
    }

    private var alertShown: Binding<Bool> {
        Binding(get: { model.alertMessage != nil }, set: { if !$0 { model.alertMessage = nil } })
    }
    private var jobDeleteShown: Binding<Bool> {
        Binding(get: { model.jobPendingDelete != nil }, set: { if !$0 { model.jobPendingDelete = nil } })
    }
    private var fileDeleteShown: Binding<Bool> {
        Binding(get: { model.filePendingDelete != nil }, set: { if !$0 { model.filePendingDelete = nil } })
    }
    private var selectedDeleteShown: Binding<Bool> {
        Binding(get: { model.confirmSelectedDelete }, set: { if !$0 { model.confirmSelectedDelete = false } })
    }
    private var renameShown: Binding<Bool> {
        Binding(get: { model.filePendingRename != nil }, set: { if !$0 { model.filePendingRename = nil } })
    }
    private var previewBinding: Binding<PreviewItem?> {
        Binding(
            get: { model.previewURL.map(PreviewItem.init) },
            set: { model.previewURL = $0?.url }
        )
    }
}

struct PreviewItem: Identifiable {
    let url: URL
    var id: String { url.path }
}

struct HomeView: View {
    @EnvironmentObject private var model: AppModel
    @State private var workOrder = ""
    @State private var query = ""

    private var shown: [JobSummary] {
        model.jobs.filter { matchesWorkOrderQuery(workOrder: $0.workOrder, folderName: $0.folder.lastPathComponent, query: query) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Start a job")
                    .font(.title.weight(.semibold))
                MutedText(text: "Enter the work order number. The app creates a folder for the photos, videos, and PDFs.")
                MutedText(text: "Jobs are saved in On My iPhone → The Cravey App → FieldJobKit, where the Files app can open them.")
                TextField("Work order number", text: $workOrder, prompt: Text("WO-12345"))
                    .textFieldStyle(.roundedBorder)
                    .font(.title3)
                    .textInputAutocapitalization(.characters)
                    .submitLabel(.done)
                    .onSubmit { model.startJob(workOrder) }
                FieldButton(title: "Start job", enabled: !workOrder.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && model.busy == nil) {
                    model.startJob(workOrder)
                }
                TextField("Search work orders", text: $query, prompt: Text("Type a number or part of one"))
                    .textFieldStyle(.roundedBorder)
                    .font(.title3)
                    .textInputAutocapitalization(.characters)
                    .overlay(alignment: .trailing) {
                        if !query.isEmpty {
                            Button("Clear") { query = "" }
                                .padding(.trailing, 8)
                        }
                    }
                MutedText(text: hint)
                SectionTitle(text: "On this phone")
                if model.jobs.isEmpty {
                    MutedText(text: "Jobs you start are listed here, including ones from earlier days.")
                } else if shown.isEmpty {
                    MutedText(text: "Nothing in the list matches. Clear the search to see every job.")
                } else {
                    ForEach(shown) { job in
                        JobCard(job: job, current: job.folder.path == model.folderURL?.path)
                            .onTapGesture { model.openExisting(job) }
                            .onLongPressGesture(minimumDuration: 3) {
                                model.jobPendingDelete = job
                            }
                    }
                }
                legalLine
                    .padding(.top, 12)
            }
            .padding(20)
        }
        .scrollContentBackground(.hidden)
        .navigationTitle("Jobs")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(FieldColor.navy, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
    }

    private var hint: String {
        if model.jobs.isEmpty { return "Jobs you start show up here, newest first." }
        if shown.isEmpty { return "No jobs match that number." }
        return "Newest first. Hold a job for 3 seconds to delete it."
    }

    private var legalLine: some View {
        ViewThatFits(in: .horizontal) {
            legalRow
            VStack(alignment: .leading, spacing: 2) {
                Text("The Cravey App \(version) · Files stay on this phone. Nothing is uploaded.")
                legalButton
            }
        }
        .font(.subheadline)
        .foregroundStyle(FieldColor.muted)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var legalRow: some View {
        HStack(spacing: 0) {
            Text("The Cravey App \(version) · Files stay on this phone. Nothing is uploaded. · ")
            legalButton
        }
    }

    private var legalButton: some View {
        Button("legal") { model.openLegal() }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the legal notice")
    }

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.11"
    }
}

private struct JobCard: View {
    let job: JobSummary
    let current: Bool

    var body: some View {
        FieldCard {
            Text(job.workOrder).font(.title3.weight(.semibold))
            let who = [job.customerName, job.cityState].filter { !$0.isEmpty }.joined(separator: " · ")
            if !who.isEmpty { Text(who) }
            MutedText(text: [counts, whenText].filter { !$0.isEmpty }.joined(separator: " · "))
            if current { MutedText(text: "Current job") }
        }
    }

    private var counts: String {
        var parts: [String] = []
        if job.photoCount > 0 { parts.append("\(job.photoCount) photos") }
        if job.videoCount > 0 { parts.append("\(job.videoCount) videos") }
        if job.pdfCount > 0 { parts.append("\(job.pdfCount) PDFs") }
        return parts.isEmpty ? "No files yet" : parts.joined(separator: ", ")
    }

    private var whenText: String {
        let calendar = Calendar.current
        if calendar.isDateInToday(job.updatedAt) { return "Updated today" }
        if calendar.isDateInYesterday(job.updatedAt) { return "Updated yesterday" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.dateFormat = "MMM d, yyyy"
        return "Updated " + formatter.string(from: job.updatedAt)
    }
}
