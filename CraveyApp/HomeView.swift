import CraveyCore
import SwiftUI
import UIKit

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            NavigationStack(path: $model.path) {
                HomeView()
                    .navigationDestination(for: Route.self) { route in
                        VStack(spacing: 0) {
                            if route != .signatures {
                                CraveyBar(
                                    eyebrow: route.eyebrow(model),
                                    title: route.title(model),
                                    showsBack: model.busy == nil,
                                    onBack: { if model.busy == nil { model.path.removeLast() } }
                                )
                            }
                            destination(route)
                        }
                        .toolbar(.hidden, for: .navigationBar)
                        .background(SwipeBack(enabled: model.busy == nil))
                    }
            }
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
            watermark
            FeaturePresenter()
            if model.busy != nil {
                Color.black.opacity(0.4).ignoresSafeArea()
                VStack(spacing: 16) {
                    ProgressView().tint(FieldColor.navy)
                    Text(model.busy ?? "")
                        .font(InterFont.body(17))
                        .multilineTextAlignment(.center)
                }
                .padding(24)
                .background(Palette.card(scheme), in: RoundedRectangle(cornerRadius: 16))
                .padding(32)
            }
            if let menu = model.jobMenu {
                AppMenu(
                    title: menu.workOrder,
                    rows: [("Rename", false), ("Delete job", true)],
                    choose: { index in
                        model.jobMenu = nil
                        if index == 0 {
                            model.renameJobTarget = menu
                            model.renameJobText = menu.workOrder
                        } else {
                            model.jobPendingDelete = menu
                        }
                    },
                    dismiss: { model.jobMenu = nil }
                )
            }
        }
        .background(Palette.page(scheme).ignoresSafeArea())
        .safeAreaInset(edge: .bottom) {
            if !model.hidesCompanyLine { CompanyFooter() }
        }
        .preferredColorScheme(model.preferredScheme)
        .onAppear { model.resumeLastJobIfNeeded() }
        .onChange(of: scenePhase) { phase in
            if phase != .active { model.flushSave() }
            if phase == .active { model.onForeground() }
        }
        .alert("Couldn't finish that", isPresented: errorShown) {
            Button("OK", role: .cancel) { model.alertMessage = nil }
        } message: {
            Text(model.alertMessage ?? "")
        }
        .alert(model.jobPendingDelete?.workOrder ?? "Delete job", isPresented: deleteJobShown) {
            Button("Delete", role: .destructive) { model.confirmDeleteJob() }
            Button("Cancel", role: .cancel) { model.jobPendingDelete = nil }
        } message: {
            Text(deleteJobBody)
        }
        .alert("Rename work order", isPresented: renameJobShown) {
            TextField("Work order number", text: $model.renameJobText)
            Button("Rename") { model.confirmRenameJob() }
            Button("Cancel", role: .cancel) { model.renameJobTarget = nil }
        } message: {
            Text("The folder is renamed to this number. PDFs already saved keep the old number until you save them again.")
        }
        .sheet(item: $model.pdfReady) { ready in
            PdfSavedSheet(ready: ready)
        }
        .modifier(TruckSheets(truck: model.truck, model: model))
        .confirmationDialog("Open the address in", isPresented: directionsShown, titleVisibility: .visible) {
            ForEach(model.pendingDirections.indices, id: \.self) { index in
                Button(model.pendingDirections[index].0) {
                    UIApplication.shared.open(model.pendingDirections[index].1)
                    model.pendingDirections = []
                }
            }
            Button("Cancel", role: .cancel) { model.pendingDirections = [] }
        }
        .fileImporter(isPresented: $model.showImporter, allowedContentTypes: [.zip]) { result in
            if case .success(let url) = result { model.importZip(url) }
        }
        .onOpenURL { model.importZip($0, inbox: true) }
        .sheet(item: $model.sharePayload) { payload in
            ShareSheet(urls: payload.urls)
        }
        .sheet(item: previewItem) { item in
            QuickLookPreview(url: item.url)
        }
        .sheet(isPresented: $model.showMovePicker) { MovePickerView() }
        .sheet(isPresented: $model.showSaveSheet) { SavePhoneSheet() }
        .sheet(isPresented: $model.showGalleryNotice) { GalleryNoticeSheet() }
        .sheet(isPresented: exportShown) {
            ExportPicker(urls: model.exportURLs ?? []) { saved in
                let count = model.exportURLs?.count ?? 0
                model.exportURLs = nil
                if saved { model.notice = "Saved \(count) files to the folder you chose." }
            }
        }
        .alert("Delete this file?", isPresented: fileDeleteShown) {
            Button("Delete", role: .destructive) { model.confirmDeleteFile() }
            Button("Cancel", role: .cancel) { model.filePendingDelete = nil }
        } message: {
            Text("\(model.filePendingDelete?.name ?? "This file") will be deleted from this job folder. The original on the phone is left alone.")
        }
        .alert(model.selected.count > 1 ? "Delete these files?" : "Delete this file?", isPresented: $model.confirmSelectedDelete) {
            Button("Delete", role: .destructive) { model.confirmDeleteSelected() }
            Button("Cancel", role: .cancel) { model.confirmSelectedDelete = false }
        } message: {
            Text("Copies in the job are removed. The originals on the phone stay.")
        }
        .alert("Rename file", isPresented: renameFileShown) {
            TextField("File name", text: $model.renameText)
            Button("Rename") { model.confirmRename() }
            Button("Cancel", role: .cancel) { model.filePendingRename = nil }
        } message: {
            Text("Keeps the .jpg, .mp4, or .pdf ending.")
        }
        .confirmationDialog("Choose an address", isPresented: addressShown, titleVisibility: .visible) {
            ForEach(model.addressChoices) { hit in
                Button(hit.label) {
                    model.addressPick?(hit)
                    model.addressChoices = []
                    model.addressPick = nil
                }
            }
            Button("Cancel", role: .cancel) {
                model.addressChoices = []
                model.addressPick = nil
            }
        }
        .confirmationDialog(model.pendingImport == nil ? "" : "Import \(model.pendingImport?.folderName ?? "")", isPresented: importShown, titleVisibility: .visible) {
            Button("Import to archive") {
                if let pending = model.pendingImport {
                    model.finishImport(copy: pending.url, folderName: pending.folderName, separate: false, fields: pending.fields, sourceName: pending.sourceName)
                }
            }
            Button("Import as a separate job") {
                if let pending = model.pendingImport {
                    model.finishImport(copy: pending.url, folderName: pending.folderName, separate: true, fields: pending.fields, sourceName: pending.sourceName)
                }
            }
            Button("Cancel", role: .cancel) {
                if let pending = model.pendingImport { try? FileManager.default.removeItem(at: pending.url) }
                model.pendingImport = nil
            }
        }
        .alert("Job imported", isPresented: $model.importedDone) {
            Button("Review imported items") {
                if model.folderURL == nil, let job = model.jobs.first {
                    model.openExisting(job)
                }
                model.openImported()
            }
            Button("Open job") {
                if model.folderURL == nil, let job = model.jobs.first { model.openExisting(job) }
            }
            Button("Done", role: .cancel) {}
        }
        .overlay {
            if let file = model.fileMenu {
                AppMenu(
                    title: file.name,
                    rows: fileMenuRows,
                    choose: { index in model.chooseFileMenu(index) },
                    dismiss: { model.fileMenu = nil }
                )
            }
        }
        .overlay(alignment: .bottom) {
            if let notice = model.notice {
                Text(notice)
                    .font(InterFont.body(15, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(FieldColor.navy, in: Capsule())
                    .padding(.bottom, 28)
                    .onAppear {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                            if model.notice == notice { model.notice = nil }
                        }
                    }
            }
        }
    }

    private var deleteJobBody: String {
        var lines = ["Delete this job and all its files?"]
        if let job = model.jobPendingDelete, model.planner.file.entries.contains(where: { sameWorkOrder($0.workOrder, job.workOrder) }) {
            lines.append("Its pin on the planner will also be removed.")
        }
        return lines.joined(separator: "\n")
    }

    private var errorShown: Binding<Bool> {
        Binding(get: { model.alertMessage != nil }, set: { if !$0 { model.alertMessage = nil } })
    }
    private var deleteJobShown: Binding<Bool> {
        Binding(get: { model.jobPendingDelete != nil }, set: { if !$0 { model.jobPendingDelete = nil } })
    }
    private var renameJobShown: Binding<Bool> {
        Binding(get: { model.renameJobTarget != nil }, set: { if !$0 { model.renameJobTarget = nil } })
    }
    private var directionsShown: Binding<Bool> {
        Binding(get: { !model.pendingDirections.isEmpty }, set: { if !$0 { model.pendingDirections = [] } })
    }
    private var fileDeleteShown: Binding<Bool> {
        Binding(get: { model.filePendingDelete != nil }, set: { if !$0 { model.filePendingDelete = nil } })
    }
    private var renameFileShown: Binding<Bool> {
        Binding(get: { model.filePendingRename != nil }, set: { if !$0 { model.filePendingRename = nil } })
    }
    private var addressShown: Binding<Bool> {
        Binding(get: { !model.addressChoices.isEmpty }, set: { if !$0 { model.addressChoices = []; model.addressPick = nil } })
    }
    private var importShown: Binding<Bool> {
        Binding(get: { model.pendingImport != nil }, set: { if !$0 { model.pendingImport = nil } })
    }
    private var exportShown: Binding<Bool> {
        Binding(get: { model.exportURLs != nil }, set: { if !$0 { model.exportURLs = nil } })
    }
    private var previewItem: Binding<PreviewItem?> {
        Binding(get: { model.previewURL.map { PreviewItem(url: $0) } }, set: { model.previewURL = $0?.url })
    }
    private var fileMenuRows: [(String, Bool)] {
        model.fileMenuActions().map { ($0.title, $0 == .delete) }
    }

    @ViewBuilder private var watermark: some View {
        Image("Logo")
            .resizable()
            .scaledToFit()
            .frame(width: 220)
            .opacity(scheme == .dark ? 1 : 0.06)
            .padding(scheme == .dark ? 18 : 0)
            .background {
                if scheme == .dark {
                    RoundedRectangle(cornerRadius: 24).fill(Color.white.opacity(0.92))
                }
            }
            .allowsHitTesting(false)
    }

    @ViewBuilder private func destination(_ route: Route) -> some View {
        switch route {
        case .job: JobView()
        case .workOrder: WorkOrderView()
        case .rewrite: RewriteView()
        case .checklist: ChecklistView()
        case .materials: MaterialsView()
        case .signatures: SignatureView()
        case .legal: LegalView()
        case .settings: SettingsView()
        case .planner: PlannerView()
        case .mileage: MileageView()
        case .addTrip: AddTripView()
        case .receiptsOverview: ReceiptsOverviewView()
        case .receipts: ReceiptsView()
        case .gallery: GalleryView()
        case .equipment: EquipmentView()
        case .summary: ServiceSummaryView()
        case .imported: ImportedArchiveView()
        case .decor: DecorView()
        case .weeklyReport: WeeklyReportView(weekly: model.weekly)
        }
    }
}

struct PreviewItem: Identifiable {
    let url: URL
    var id: String { url.path }
}

struct HomeView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @State private var workOrder = ""
    @State private var query = ""
    @State private var filter: HomeStatusFilter = .all
    @State private var debounced = ""
    @State private var showOlder = false
    /// The job card being held right now, so it can dim while the hold counts.
    @State private var heldJob: String?
    /// How long a job must be held before the Rename and Delete menu opens. The same as Android.
    private let holdSeconds = 3.0

    private var counts: StatusCounts {
        statusCounts(statuses: model.jobs.map(\.status), importedFlags: model.jobs.map { model.importedFlags[$0.folder.path] == true })
    }

    private var shown: [JobSummary] {
        model.jobs.filter { job in
            let record = model.searchRecords[job.folder.path] ?? JobSearch.cardOnly(
                workOrder: job.workOrder,
                folderName: job.folder.lastPathComponent,
                customer: job.customerName,
                city: job.cityState
            )
            let match = JobSearch.match(record, query: debounced)
            return match.matched && passesStatus(job.status, filter: filter, imported: model.importedFlags[job.folder.path] == true)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            CraveyBar(eyebrow: "The Cravey App", title: "Jobs", showsGear: true, onGear: model.openSettings)
            ScrollView {
                let listed = JobListCache.split(shown, collapse: collapse)
                LazyVStack(alignment: .leading, spacing: 12) {
                    TruckCard(truck: model.truck, weekly: model.weekly)
                    startCard
                    tile("map", "Job planner", "Map and weekly plan", model.openPlanner)
                    tile("car", "Mileage log", "Trips and miles", model.openMileage)
                    tile("doc.text", "Receipts", "Totals and export", model.openReceiptsOverview)
                    tile("calendar", "Weekly report", "Jobs, days, map, and receipts for the week", model.openWeeklyReport)
                    tile("paintpalette", "D\u{00E9}cor Selections", "Cabinets, counters, panels, siding, floors", model.openDecor)
                    tile("square.and.arrow.down", "Import job", "Open a job zip someone sent you", model.askImport)
                    HStack(spacing: 8) {
                        Image(systemName: "folder")
                        Text(storageLine)
                    }
                    .font(InterFont.body(15, relative: .subheadline))
                    .foregroundStyle(Palette.muted(scheme))
                    search
                    Text("On this phone").font(InterFont.body(20, weight: .semibold, relative: .title3))
                    Text(hint(listed.recent.count, older: listed.older.count)).font(InterFont.body(15, relative: .subheadline)).foregroundStyle(Palette.muted(scheme))
                    if listed.recent.isEmpty {
                        Text(emptyLine).foregroundStyle(Palette.muted(scheme))
                    }
                    ForEach(listed.recent) { job in
                        jobCard(job)
                    }
                    if !listed.older.isEmpty {
                        olderJobsRow(listed.older.count)
                        if showOlder {
                            ForEach(listed.older) { job in
                                jobCard(job)
                            }
                        }
                    }
                    Text("The Cravey App \(appVersionLabel) · Job files stay on this phone. · legal")
                        .font(InterFont.body(13, relative: .footnote))
                        .foregroundStyle(Palette.muted(scheme))
                        .onTapGesture { model.openLegal() }
                }
                .padding(20)
            }
        }
        .background(Palette.page(scheme))
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { model.refreshJobs() }
        .onChange(of: query) { value in
            Task {
                try? await Task.sleep(nanoseconds: 150_000_000)
                if query == value { debounced = value }
            }
        }
    }

    /// With no search and no status picked, only the newest few jobs are listed. The rest wait
    /// behind "Older jobs". Search and the status chips cover every job.
    private var collapse: Bool {
        debounced.trimmingCharacters(in: .whitespaces).isEmpty && filter == .all
    }

    private func hint(_ recent: Int, older: Int) -> String {
        if model.jobs.isEmpty { return "Jobs you start show up here, newest first." }
        if !debounced.isEmpty && recent == 0 { return "No jobs match that search." }
        if older > 0 { return "The \(recent) newest jobs. Search finds any job. Hold a job for 3 seconds to rename or delete it." }
        return "Newest first. Hold a job for 3 seconds to rename or delete it."
    }

    private func olderJobsRow(_ count: Int) -> some View {
        Button { showOlder.toggle() } label: {
            FieldCard {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Older jobs (\(count))").font(InterFont.body(18, weight: .semibold, relative: .headline))
                        Text(showOlder ? "Tap to hide them." : "Tap to show them. Search finds them too.")
                            .font(InterFont.body(15, relative: .subheadline))
                            .foregroundStyle(Palette.muted(scheme))
                    }
                    Spacer()
                    Image(systemName: showOlder ? "chevron.up" : "chevron.down").foregroundStyle(Palette.muted(scheme))
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityValue(showOlder ? "Showing" : "Hidden")
    }

    private var emptyLine: String {
        if model.jobs.isEmpty { return "Jobs you start are listed here, including ones from earlier days." }
        if filter != .all && debounced.isEmpty { return "No jobs with that status." }
        return "Nothing in the list matches. Clear the search to see every job."
    }

    private var startCard: some View {
        FieldCard {
            Text("Start a job").font(InterFont.body(18, weight: .semibold, relative: .headline))
            MutedText(text: "Enter the work order number, or scan the printed work order. The app creates a folder for the photos, videos, and PDFs.")
            TextField("Work order number", text: $workOrder, prompt: Text("72123"))
                .textInputAutocapitalization(.characters)
                .submitLabel(.done)
                .onSubmit { model.startJob(workOrder); workOrder = "" }
                .onChange(of: workOrder) { value in workOrder = String(value.prefix(80)) }
            FieldButton(title: "Start job", enabled: !workOrder.trimmingCharacters(in: .whitespaces).isEmpty && model.busy == nil) {
                model.startJob(workOrder)
                workOrder = ""
            }
            ScanButton(forNewJob: true)
        }
    }

    private var search: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "magnifyingglass")
                TextField("Search work orders", text: $query, prompt: Text("Number, customer, city, address, or job details"))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if !query.isEmpty {
                    Button("Clear") { query = ""; debounced = "" }
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    chip("All (\(counts.all))", .all)
                    chip("In progress (\(counts.inProgress))", .inProgress)
                    chip("Completed (\(counts.completed))", .completed)
                    chip("Needs return (\(counts.needsReturn))", .needsReturn)
                    chip("Imported (\(counts.imported))", .imported)
                }
            }
        }
    }

    private func chip(_ title: String, _ value: HomeStatusFilter) -> some View {
        Button(title) { filter = value }
            .font(InterFont.body(15, weight: .semibold))
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(filter == value ? Palette.primary(scheme) : Palette.navyTint(scheme), in: Capsule())
            .foregroundStyle(filter == value ? Palette.onPrimary(scheme) : Palette.ink(scheme))
    }

    private func tile(_ icon: String, _ title: String, _ subtitle: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            FieldCard {
                HStack {
                    Image(systemName: icon).frame(width: 28)
                    VStack(alignment: .leading) {
                        Text(title).font(InterFont.body(18, weight: .semibold, relative: .headline))
                        Text(subtitle).font(InterFont.body(15, relative: .subheadline)).foregroundStyle(Palette.muted(scheme))
                    }
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(Palette.muted(scheme))
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func jobCard(_ job: JobSummary) -> some View {
        let record = model.searchRecords[job.folder.path] ?? JobSearch.cardOnly(workOrder: job.workOrder, folderName: job.folder.lastPathComponent, customer: job.customerName, city: job.cityState)
        let match = JobSearch.match(record, query: debounced)
        // Not a Button: a Button takes the whole touch for itself, so holding it never
        // reached the hold-for-the-menu below. A plain card with its own tap and hold does both.
        return VStack(spacing: 0) {
            FieldCard {
                Text(job.workOrder).font(InterFont.body(18, weight: .semibold, relative: .headline))
                let who = [job.customerName, job.cityState].filter { !$0.isEmpty }.joined(separator: " · ")
                if !who.isEmpty { Text(who) }
                if job.photoCount + job.videoCount + job.receiptCount + job.pdfCount == 0 {
                    Text("No files yet").font(InterFont.body(14, relative: .footnote)).foregroundStyle(Palette.muted(scheme))
                } else {
                    Text("\(job.photoCount) photos · \(job.videoCount) videos · \(job.receiptCount) receipts · \(job.pdfCount) PDFs")
                        .font(InterFont.body(14, relative: .footnote))
                        .foregroundStyle(Palette.muted(scheme))
                }
                Text(updatedLabel(job.updatedAt)).font(InterFont.body(14, relative: .footnote)).foregroundStyle(Palette.muted(scheme))
                pillRow(job)
                if let caption = match.caption {
                    Text(caption + snippet(match)).font(InterFont.body(13, relative: .caption)).foregroundStyle(Palette.muted(scheme))
                }
            }
        }
        .contentShape(Rectangle())
        .opacity(heldJob == job.folder.path ? 0.55 : 1)
        .onTapGesture { model.openExisting(job) }
        .onLongPressGesture(minimumDuration: holdSeconds, maximumDistance: 30) {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            heldJob = nil
            model.jobMenu = job
        } onPressingChanged: { pressing in
            // The card dims while it is being held, so it is clear the hold is counting.
            heldJob = pressing ? job.folder.path : nil
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: "Rename or delete job") { model.jobMenu = job }
    }

    private func snippet(_ match: SearchMatch) -> String {
        guard let snippet = match.snippet else { return "" }
        return " " + snippet.lead + snippet.bold + snippet.tail
    }

    @ViewBuilder private func pillRow(_ job: JobSummary) -> some View {
        HStack {
            if job.folder.lastPathComponent == model.folderURL?.lastPathComponent {
                pill("Current job", Palette.navyTint(scheme))
            }
            if let status = job.status {
                let color = status == JobStatuses.completed ? Palette.success(scheme).opacity(0.25) : (status == JobStatuses.needsReturn ? Palette.rustTint(scheme) : Palette.navyTint(scheme))
                pill(JobStatuses.label(status), color)
            }
            if model.importedFlags[job.folder.path] == true {
                pill("Imported", Color.clear)
            }
        }
    }

    private func pill(_ text: String, _ fill: Color) -> some View {
        Text(text)
            .font(InterFont.body(13, weight: .semibold, relative: .caption))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(fill, in: Capsule())
            .overlay(Capsule().stroke(FieldColor.navy, lineWidth: fill == .clear ? 1 : 0))
    }
}

private struct PdfSavedSheet: View {
    @EnvironmentObject private var model: AppModel
    let ready: PdfReady
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("PDF saved").font(InterFont.body(20, weight: .bold, relative: .title3))
            Text(ready.body)
            FieldButton(title: "Open PDF") { model.previewURL = ready.url }
            FieldButton(title: "Share PDF", prominent: false) {
                model.sharePayload = SharePayload(urls: [ready.url])
            }
            FieldButton(title: "Print PDF", prominent: false) { model.printFile(ready.url, jobName: ready.jobName) }
            FieldButton(title: "Save to phone", prominent: false) { model.askSave(urls: [ready.url]) }
            FieldButton(title: "Done", prominent: false) { model.pdfReady = nil }
        }
        .padding(20)
    }
}

extension Route {
    @MainActor
    func eyebrow(_ model: AppModel) -> String {
        switch self {
        case .job: return "Job"
        case .gallery, .equipment, .summary, .workOrder: return model.draft.workOrder
        default: return "The Cravey App"
        }
    }

    @MainActor
    func title(_ model: AppModel) -> String {
        switch self {
        case .job: return model.draft.workOrder
        case .workOrder: return "Work order PDF"
        case .rewrite: return "Rewrite PDF"
        case .checklist: return "Checklist"
        case .materials: return "Materials"
        case .signatures: return "Signatures"
        case .legal: return "Legal"
        case .settings: return "Settings"
        case .planner: return "Planner"
        case .mileage: return "Mileage log"
        case .addTrip: return "Add trip"
        case .receiptsOverview, .receipts: return "Receipts"
        case .gallery: return "Gallery"
        case .equipment: return "Equipment"
        case .summary: return "HVAC Summary"
        case .imported: return "Imported"
        case .decor: return "D\u{00E9}cor Selections"
        case .weeklyReport: return "Weekly report"
        }
    }
}
