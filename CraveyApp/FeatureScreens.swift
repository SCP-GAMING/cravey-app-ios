import CraveyCore
import MapKit
import SwiftUI
import UIKit

/// Web addresses shown in Settings. The privacy policy page is the same one given to Apple in App Store Connect.
enum AppLinks {
    static let privacyPolicy = URL(string: "https://scp-gaming.github.io/cravey-app-privacy/")!
    static let contactEmail = URL(string: "mailto:craveycontractor@gmail.com")!

    static var versionText: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        return build.isEmpty ? version : version + " (" + build + ")"
    }

    /// The day this build was made. The app's own files are stamped when it is built, so nobody
    /// has to edit a date for a release. Falls back to today only if that stamp can't be read.
    static let revisedText: String = {
        let stamped = [Bundle.main.executableURL, Bundle.main.url(forResource: "Info", withExtension: "plist")]
            .compactMap { $0 }
            .compactMap { try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }
            .max()
        return revisedDateText(stamped ?? Date())
    }()
}

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var tech1 = ""
    @State private var tech2 = ""
    @State private var home = ""
    @State private var clearNames = false

    var body: some View {
        Form {
            Section("Appearance") {
                Text("Light is easiest to read outdoors in sunlight.")
                Picker("Appearance", selection: $model.themeMode) {
                    Text("Light").tag("light")
                    Text("Dark").tag("dark")
                    Text("Match system").tag("system")
                }
                .pickerStyle(.segmented)
                .onChange(of: model.themeMode) { mode in
                    UserDefaults.standard.set(mode, forKey: "theme_mode")
                }
            }
            Section("Technicians") {
                Text("Saved names fill in Technician 1 and Technician 2 whenever you start a new job.")
                TextField("My name (Technician 1)", text: $tech1)
                TextField("Partner name (Technician 2, optional)", text: $tech2)
            }
            Section("Home address") {
                Text("Saved on this phone. The address is looked up online to place the star on the planner map.")
                TextField("Home address", text: $home)
                Text(homeStatusLine).foregroundStyle(model.homeGeocodeStatus == "ok" ? Color(red: 47 / 255, green: 107 / 255, blue: 74 / 255) : FieldColor.rust)
                if model.homeGeocodeStatus == "failed" {
                    Button("Try again") { Task { await geocodeHome(home) } }
                }
                Button("Clear home address") {
                    home = ""
                    UserDefaults.standard.removeObject(forKey: "home_address")
                    UserDefaults.standard.removeObject(forKey: "home_lat")
                    UserDefaults.standard.removeObject(forKey: "home_lng")
                    UserDefaults.standard.set("", forKey: "home_geocoded_for")
                    UserDefaults.standard.set("none", forKey: "home_geocode_status")
                    model.homeGeocodeStatus = "none"
                }
                Button("Clear saved names") { model.alertMessage = nil; clearNames = true }
            }
            ServerSettingsSection()
            Section("About") {
                Text("Job files, photos, and signatures stay on this phone. Only the planner and mileage log use the internet, for maps and driving miles. If the office has given you a server address and you signed in, a job is sent to the office only when you tap Send to the office.")
                Link(destination: AppLinks.privacyPolicy) {
                    Label("Privacy policy", systemImage: "hand.raised")
                }
                Link(destination: AppLinks.contactEmail) {
                    Label("Contact Cravey Contractors", systemImage: "envelope")
                }
                HStack {
                    Text("First built")
                    Spacer()
                    Text(appFirstBuilt).foregroundStyle(.secondary)
                }
                HStack {
                    Text("Version")
                    Spacer()
                    Text(AppLinks.versionText).foregroundStyle(.secondary)
                }
                HStack {
                    Text("Revised")
                    Spacer()
                    Text(AppLinks.revisedText).foregroundStyle(.secondary)
                }
            }
        }
        .alert("Clear saved names", isPresented: $clearNames) {
            Button("Clear", role: .destructive) {
                tech1 = ""
                tech2 = ""
                UserDefaults.standard.set("", forKey: "tech_name_1")
                UserDefaults.standard.set("", forKey: "tech_name_2")
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("New jobs will leave Technician 1 and Technician 2 blank. Jobs already on this phone stay as they are.")
        }
        .navigationTitle("Settings")
        .onAppear {
            tech1 = UserDefaults.standard.string(forKey: "tech_name_1") ?? ""
            tech2 = UserDefaults.standard.string(forKey: "tech_name_2") ?? ""
            home = UserDefaults.standard.string(forKey: "home_address") ?? ""
            // A lookup cut short by closing the app would otherwise say "Checking..." forever,
            // with no way to try again.
            if model.homeGeocodeStatus == "checking" {
                model.homeGeocodeStatus = "failed"
                UserDefaults.standard.set("failed", forKey: "home_geocode_status")
            }
        }
        .onDisappear {
            let t1 = String(singleLine(tech1).prefix(240))
            let t2 = String(singleLine(tech2).prefix(240))
            let homeText = String(singleLine(home).prefix(240))
            UserDefaults.standard.set(t1, forKey: "tech_name_1")
            UserDefaults.standard.set(t2, forKey: "tech_name_2")
            UserDefaults.standard.set(homeText, forKey: "home_address")
            // An address that is already on the map is not looked up again every time Settings closes.
            let located = UserDefaults.standard.string(forKey: "home_geocoded_for") ?? ""
            let unchanged = homeText.trimmingCharacters(in: .whitespacesAndNewlines) == located && model.homeGeocodeStatus == "ok"
            if !unchanged { Task { await geocodeHome(homeText) } }
        }
    }

    private var homeStatusLine: String {
        switch model.homeGeocodeStatus {
        case "checking": return "Checking..."
        case "ok": return "Located on the map"
        case "failed": return "Couldn't locate this address. Check the street, city, and state."
        default: return ""
        }
    }

    private func geocodeHome(_ text: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        model.homeGeocodeStatus = "checking"
        UserDefaults.standard.set("checking", forKey: "home_geocode_status")
        do {
            let hits = try await AddressLookup.lookup(trimmed)
            guard let hit = hits.first else {
                model.homeGeocodeStatus = "failed"
                UserDefaults.standard.set("failed", forKey: "home_geocode_status")
                return
            }
            UserDefaults.standard.set(hit.lat, forKey: "home_lat")
            UserDefaults.standard.set(hit.lng, forKey: "home_lng")
            UserDefaults.standard.set(trimmed, forKey: "home_geocoded_for")
            UserDefaults.standard.set("ok", forKey: "home_geocode_status")
            model.homeGeocodeStatus = "ok"
        } catch {
            model.homeGeocodeStatus = "failed"
            UserDefaults.standard.set("failed", forKey: "home_geocode_status")
        }
    }
}

struct PlannerView: View {
    @EnvironmentObject private var model: AppModel
    @State private var workOrder = ""
    @State private var address = ""
    @State private var region = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 32.65, longitude: -83.25),
        span: MKCoordinateSpan(latitudeDelta: 4.7, longitudeDelta: 4.9)
    )

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if UserDefaults.standard.object(forKey: "home_lat") == nil {
                    FieldCard {
                        Text("Set your home address in Settings to see it here.")
                        Button("Open Settings", action: model.openSettings)
                    }
                }
                ZStack(alignment: .bottomTrailing) {
                    OSMMap(region: $region, entries: model.planner.file.entries, onPin: { entry in
                        chip = entry
                    })
                    Text("© OpenStreetMap")
                        .font(.caption2)
                        .padding(6)
                        .background(.white.opacity(0.85))
                }
                .frame(minHeight: 280, maxHeight: 420)
                .frame(height: 320)
                .clipShape(RoundedRectangle(cornerRadius: 18))
                Text("Add a work order").font(.title3.weight(.semibold))
                TextField("Work order number", text: $workOrder)
                    .textFieldStyle(.roundedBorder)
                    .textInputAutocapitalization(.characters)
                    .onChange(of: workOrder) { value in
                        workOrder = String(value.prefix(80))
                        if address.isEmpty, let job = model.jobs.first(where: { sameWorkOrder($0.workOrder, value) }), !job.customerAddress.isEmpty {
                            // Include the job's city and state so the pin lands in the right town.
                            if case .ready(let full) = navigationTarget(address: job.customerAddress, cityState: job.cityState) {
                                address = full
                            } else {
                                address = job.customerAddress
                            }
                        }
                    }
                TextField("Address", text: $address)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: address) { value in address = String(singleLine(value).prefix(240)) }
                FieldButton(title: "Find and add to map", enabled: !workOrder.isEmpty && !address.isEmpty && model.busy == nil) {
                    let order = workOrder
                    let typed = address
                    Task { await findPin(order: order, typed: typed) }
                }
                Text("Addresses and distances are looked up using online map services. Job files are never uploaded.")
                    .font(.footnote)
                    .foregroundStyle(FieldColor.muted)
                let waiting = model.planner.file.entries.filter { PlanDay.fromStored($0.day) == nil }
                Text("Not assigned yet (\(waiting.count))").font(.title3.weight(.semibold))
                if waiting.isEmpty {
                    Text("Nothing waiting").foregroundStyle(FieldColor.muted)
                }
                ForEach(waiting) { entry in
                    Button(entry.workOrder) { chip = entry }
                        .buttonStyle(.bordered)
                }
                Text("Job-to-job distance").font(.title3.weight(.semibold))
                Text("Press and hold a work order, then drag it into Job A and Job B.")
                    .font(.footnote)
                    .foregroundStyle(FieldColor.muted)
                HStack {
                    slotButton("Job A", model.planner.slotA) { model.planner.slotA = nil }
                    Button("Swap") {
                        let a = model.planner.slotA
                        model.planner.slotA = model.planner.slotB
                        model.planner.slotB = a
                    }
                    slotButton("Job B", model.planner.slotB) { model.planner.slotB = nil }
                }
                if let a = model.planner.slotA, let b = model.planner.slotB {
                    if sameWorkOrder(a.workOrder, b.workOrder) {
                        Text("Pick two different jobs.")
                    } else {
                        Text(pairLine(a, b)).font(.title.weight(.bold))
                    }
                }
                Text("This week").font(.title3.weight(.semibold))
                ForEach(PlanDay.allCases, id: \.self) { day in
                    let items = model.planner.file.entries.filter { PlanDay.fromStored($0.day) == day }
                    VStack(alignment: .leading) {
                        Text(day.label).font(.headline)
                        if items.isEmpty {
                            Text("Nothing planned").foregroundStyle(FieldColor.muted)
                        }
                        ForEach(items) { entry in
                            Button(entry.workOrder) { chip = entry }.buttonStyle(.bordered)
                        }
                    }
                }
                Text("Clears every Sunday at 12:00 AM. Your mileage log is kept.")
                    .font(.footnote)
                    .foregroundStyle(FieldColor.muted)
                HStack {
                    FieldButton(title: "Weekly materials PDF", prominent: false) { model.buildWeekly(schedule: false) }
                    FieldButton(title: "Weekly schedule PDF", prominent: false) { model.buildWeekly(schedule: true) }
                }
            }
            .padding(20)
        }
        .navigationTitle("Planner")
        .onAppear { model.planner.checkSunday() }
        .confirmationDialog(chip?.workOrder ?? "", isPresented: chipShown, titleVisibility: .visible) {
            if let entry = chip {
                Button(model.jobs.contains(where: { sameWorkOrder($0.workOrder, entry.workOrder) }) ? "Open job" : "Start job") {
                    openOrStart(entry)
                }
                Button("Navigate") { model.openDirections(lat: entry.lat, lng: entry.lng, address: entry.address) }
                ForEach(PlanDay.allCases, id: \.self) { day in
                    Button(day.label) { model.planner.setDay(entry.workOrder, day: day) }
                }
                if entry.day != nil {
                    Button("Remove from day") { model.planner.setDay(entry.workOrder, day: nil) }
                }
                Button("Use as Job A") { model.planner.slotA = entry }
                Button("Use as Job B") { model.planner.slotB = entry }
                Button("Remove pin", role: .destructive) { removing = entry }
            }
            Button("Cancel", role: .cancel) { chip = nil }
        }
        .alert("Remove this pin?", isPresented: removeShown) {
            Button("Remove", role: .destructive) {
                if let removing { model.planner.removePin(removing.workOrder) }
                removing = nil
            }
            Button("Cancel", role: .cancel) { removing = nil }
        } message: {
            Text("\(removing?.workOrder ?? "") will come off the map. The job folder stays on this phone.")
        }
        .alert("Replace the existing pin for \(model.pendingReplaceName ?? "")?", isPresented: replaceShown) {
            Button("Replace") {
                if let name = model.pendingReplaceName, let hit = model.pendingReplaceHit {
                    model.acceptFoundPin(name: name, hit: hit, replacing: true)
                }
            }
            Button("Cancel", role: .cancel) {
                model.pendingReplaceName = nil
                model.pendingReplaceHit = nil
            }
        } message: {
            Text("The address and the location will be updated. Its day on the planner stays the same.")
        }
        .onChange(of: model.clearPlannerFields) { clear in
            if clear {
                workOrder = ""
                address = ""
                model.clearPlannerFields = false
            }
        }
    }

    @State private var chip: PlannerEntry?
    @State private var removing: PlannerEntry?

    private var chipShown: Binding<Bool> {
        Binding(get: { chip != nil }, set: { if !$0 { chip = nil } })
    }
    private var removeShown: Binding<Bool> {
        Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })
    }
    private var replaceShown: Binding<Bool> {
        Binding(
            get: { model.pendingReplaceName != nil },
            set: { if !$0 { model.pendingReplaceName = nil; model.pendingReplaceHit = nil } }
        )
    }

    private func slotButton(_ title: String, _ entry: PlannerEntry?, clear: @escaping () -> Void) -> some View {
        VStack {
            Text(title).font(.caption)
            Text(entry?.workOrder ?? "Empty").font(.headline)
            if entry != nil { Button("Clear", action: clear).font(.caption) }
        }
        .frame(maxWidth: .infinity)
        .padding(8)
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(FieldColor.line, style: StrokeStyle(dash: entry == nil ? [4] : [])))
    }

    private func pairLine(_ a: PlannerEntry, _ b: PlannerEntry) -> String {
        let miles = greatCircleMiles(fromLat: a.lat, fromLng: a.lng, toLat: b.lat, toLng: b.lng)
        return "\(formatMiles(miles)) (straight-line)"
    }

    private func openOrStart(_ entry: PlannerEntry) {
        if let job = model.jobs.first(where: { sameWorkOrder($0.workOrder, entry.workOrder) }) {
            model.openExisting(job)
        } else {
            model.startJob(entry.workOrder)
            if model.draft.customerAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                model.updateDraft { $0.customerAddress = entry.address }
            }
        }
    }
}

struct OSMMap: UIViewRepresentable {
    @Binding var region: MKCoordinateRegion
    var entries: [PlannerEntry]
    var onPin: (PlannerEntry) -> Void

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        map.pointOfInterestFilter = .excludingAll
        map.showsCompass = false
        map.showsUserLocation = false
        let overlay = CachedOSMOverlay()
        overlay.canReplaceMapContent = true
        map.addOverlay(overlay, level: .aboveLabels)
        let boundary = MKMapView.CameraBoundary(coordinateRegion: MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 36.95, longitude: -96.0),
            span: MKCoordinateSpan(latitudeDelta: 25.3, longitudeDelta: 59.0)
        ))
        map.setCameraBoundary(boundary, animated: false)
        map.setCameraZoomRange(MKMapView.CameraZoomRange(minCenterCoordinateDistance: 120, maxCenterCoordinateDistance: 4_000_000), animated: false)
        map.setRegion(region, animated: false)
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        context.coordinator.onPin = onPin
        context.coordinator.entries = entries
        map.removeAnnotations(map.annotations)
        if let lat = UserDefaults.standard.object(forKey: "home_lat") as? Double,
           let lng = UserDefaults.standard.object(forKey: "home_lng") as? Double {
            map.addAnnotation(MapPin(workOrder: "Home", lat: lat, lng: lng, home: true))
        }
        for entry in entries {
            map.addAnnotation(MapPin(workOrder: entry.workOrder, lat: entry.lat, lng: entry.lng, home: false))
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(onPin: onPin) }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var onPin: (PlannerEntry) -> Void
        var entries: [PlannerEntry] = []
        init(onPin: @escaping (PlannerEntry) -> Void) { self.onPin = onPin }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let tiles = overlay as? MKTileOverlay {
                return MKTileOverlayRenderer(tileOverlay: tiles)
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard let pin = annotation as? MapPin else { return nil }
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: "pin") ?? MKAnnotationView(annotation: pin, reuseIdentifier: "pin")
            view.annotation = pin
            view.canShowCallout = false
            view.frame = CGRect(x: 0, y: 0, width: 48, height: 48)
            let dot = UIView(frame: CGRect(x: 16, y: 8, width: pin.home ? 18 : 14, height: pin.home ? 18 : 14))
            dot.backgroundColor = pin.home ? UIColor(red: 0.95, green: 0.72, blue: 0.02, alpha: 1) : UIColor(red: 0.83, green: 0.18, blue: 0.18, alpha: 1)
            dot.layer.cornerRadius = pin.home ? 2 : 7
            dot.layer.borderWidth = 1.5
            dot.layer.borderColor = UIColor.white.cgColor
            let label = UILabel(frame: CGRect(x: 0, y: 28, width: 48, height: 16))
            label.text = pin.workOrder
            label.font = .boldSystemFont(ofSize: 9)
            label.textAlignment = .center
            label.textColor = .white
            label.backgroundColor = UIColor(white: 0.1, alpha: 0.85)
            view.subviews.forEach { $0.removeFromSuperview() }
            view.addSubview(dot)
            view.addSubview(label)
            return view
        }

        func mapView(_ mapView: MKMapView, didSelect view: MKAnnotationView) {
            guard let pin = view.annotation as? MapPin, !pin.home,
                  let entry = entries.first(where: { sameWorkOrder($0.workOrder, pin.workOrder) }) else { return }
            onPin(entry)
            mapView.deselectAnnotation(pin, animated: false)
        }
    }
}

final class MapPin: NSObject, MKAnnotation {
    let workOrder: String
    let coordinate: CLLocationCoordinate2D
    let home: Bool
    init(workOrder: String, lat: Double, lng: Double, home: Bool) {
        self.workOrder = workOrder
        self.coordinate = CLLocationCoordinate2D(latitude: lat, longitude: lng)
        self.home = home
    }
}

final class CachedOSMOverlay: MKTileOverlay {
    override func url(forTilePath path: MKTileOverlayPath) -> URL {
        URL(string: "https://tile.openstreetmap.org/\(path.z)/\(path.x)/\(path.y).png")!
    }

    override func loadTile(at path: MKTileOverlayPath, result: @escaping (Data?, Error?) -> Void) {
        let cache = SupportFiles.caches().appendingPathComponent("osm-tiles/\(path.z)/\(path.x)/\(path.y).png")
        if let data = try? Data(contentsOf: cache) {
            result(data, nil)
            return
        }
        var request = URLRequest(url: url(forTilePath: path))
        request.setValue("com.fieldjobkit.app/1.22.1", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: request) { data, _, error in
            if let data {
                try? FileManager.default.createDirectory(at: cache.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? data.write(to: cache)
            }
            result(data, error)
        }.resume()
    }
}

extension PlannerView {
    func findPin(order: String, typed: String) async {
        guard let name = WorkOrderNames.sanitize(order) else {
            model.alertMessage = "Enter a work order number using letters, numbers, spaces, or dashes."
            return
        }
        model.busy = "Finding address..."
        do {
            let hits = try await AddressLookup.lookup(typed)
            model.busy = nil
            guard !hits.isEmpty else {
                model.alertMessage = "We couldn't find that address. Check the street, city, and state."
                return
            }
            if hits.count > 1 {
                model.addressPick = { hit in self.model.acceptFoundPin(name: name, hit: hit, replacing: false) }
                model.addressChoices = hits
                return
            }
            model.acceptFoundPin(name: name, hit: hits[0], replacing: false)
        } catch let error as AddressLookup.LookupError {
            model.busy = nil
            model.alertMessage = error.localizedDescription
        } catch {
            model.busy = nil
            model.alertMessage = "No internet connection. Connect and try again."
        }
    }

}

enum MapTiles {
    static let host = "https://tile.openstreetmap.org/{z}/{x}/{y}.png"
}

struct MileageView: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                let miles = summedMiles(model.mileageLog.file.entries)
                Text(formatMiles(miles).replacingOccurrences(of: " mi", with: "")).font(.largeTitle.weight(.bold))
                Text("Road miles are calculated from map routes and can differ a little from your odometer.")
                    .font(.footnote)
                    .foregroundStyle(FieldColor.muted)
                if model.mileageLog.file.entries.isEmpty {
                    Text("No trips logged yet.").foregroundStyle(FieldColor.muted)
                }
                ForEach(model.mileageLog.file.entries) { entry in
                    FieldCard {
                        Text(mileageHeadline(entry))
                        Text(mileagePill(entry)).font(.caption)
                    }
                }
                FieldButton(title: "Add trip", action: model.openAddTrip)
                FieldButton(title: "Export CSV", prominent: false) {}
            }
            .padding(20)
        }
        .navigationTitle("Mileage log")
    }
}

struct AddTripView: View {
    @EnvironmentObject private var model: AppModel
    @State private var purpose = ""
    @State private var miles = ""
    @State private var note = ""
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Add trip").font(.title3.weight(.semibold))
                Text("Use this when you know the miles, for example from your odometer.")
                    .foregroundStyle(FieldColor.muted)
                TextField("Purpose", text: $purpose)
                    .textFieldStyle(.roundedBorder)
                TextField("Miles", text: $miles)
                    .keyboardType(.decimalPad)
                    .textFieldStyle(.roundedBorder)
                TextField("Note", text: $note, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                FieldButton(title: "Save trip", enabled: parseHandMiles(miles) != nil) {
                    guard let value = parseHandMiles(miles) else { return }
                    model.mileageLog.add(handMileageEntry(id: UUID().uuidString, date: isoDay(Date()), purpose: purpose, note: note, miles: value))
                    model.notice = "Trip added."
                    model.path.removeLast()
                }
            }
            .padding(20)
        }
        .navigationTitle("Add trip")
    }
}

struct EquipmentView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Equipment").font(.title3.weight(.semibold))
                Text("List special equipment used on this job so it can be invoiced. Each item prints with at least two lines and the row grows. Speak dictates a field.")
                    .foregroundStyle(FieldColor.muted)
                ForEach(Array(model.equipment.enumerated()), id: \.element.id) { index, item in
                    Text("Item \(index + 1)").font(.headline)
                    GrowingField(label: "Equipment used", text: binding(index, \.equipment))
                    GrowingField(label: "Duration", text: binding(index, \.duration))
                    GrowingField(label: "Notes", text: binding(index, \.notes))
                }
                FieldButton(title: "Add another item", prominent: false) {
                    model.equipment.append(EquipmentItem(id: UUID().uuidString))
                }
                FieldButton(title: "Save equipment PDF", enabled: printableEquipment(model.equipment).isEmpty == false && model.busy == nil) {
                    if let folder = model.folderURL {
                        try? model.store.writeEquipment(model.equipment, to: folder)
                    }
                    model.generateEquipment()
                }
            }
            .padding(20)
        }
        .navigationTitle("Equipment")
        .onDisappear {
            if let folder = model.folderURL {
                try? model.store.writeEquipment(model.equipment, to: folder)
            }
        }
    }

    private func binding(_ index: Int, _ key: WritableKeyPath<EquipmentItem, String>) -> Binding<String> {
        Binding(
            get: { model.equipment.indices.contains(index) ? model.equipment[index][keyPath: key] : "" },
            set: { newValue in
                guard model.equipment.indices.contains(index) else { return }
                model.equipment[index][keyPath: key] = String(newValue.prefix(equipmentFieldLimit))
            }
        )
    }
}

/// The service summary form: what was reported, what was done, and the airflow measured in each
/// room. City, customer, address, phone, technicians, and status come from the job page. Rooms
/// start at none and are added one at a time, by typing or by speaking, because every home is
/// laid out differently. Matches the Android app's ServiceSummaryScreen.
struct ServiceSummaryView: View {
    @EnvironmentObject private var model: AppModel

    private var summary: ServiceSummary { model.draft.summary }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("HVAC Summary").font(.title3.weight(.semibold))
                Text("The airflow report for this job. Fill it in by typing or with Speak, or pull it in from a photo or PDF of a summary sheet. It saves as you go.")
                    .foregroundStyle(FieldColor.muted)
                SummaryScanButton()
                jobCard
                FieldCard {
                    Text("Job details").font(.headline)
                    GrowingField(label: "Property / model", text: text(\.propertyModel, limit: summaryShortLimit))
                    GrowingField(label: "Date / time", text: text(\.dateTime, limit: summaryShortLimit))
                    MutedText(text: "Leave Date / time blank to print the job's date. Status: \(statusText). Change it on the job page.")
                }
                FieldCard {
                    Text("Issue reported").font(.headline)
                    GrowingField(label: "Issue reported", text: text(\.issue, limit: summaryFieldLimit))
                }
                FieldCard {
                    Text("Work performed").font(.headline)
                    GrowingField(label: "Work performed", text: text(\.workPerformed, limit: summaryFieldLimit))
                    HStack(spacing: 12) {
                        numberField("Design total CFM", text(\.designTotal, limit: summaryShortLimit))
                        numberField("Cooling target CFM", text(\.coolingTarget, limit: summaryShortLimit))
                    }
                }
                Text("Rooms (\(summary.rooms.count))").font(.title3.weight(.semibold))
                MutedText(text: summary.rooms.isEmpty
                    ? "No rooms yet. Add each room in this home with its measured, design, and cooling numbers."
                    : "Measured can be one number or a range like 256 – 270.")
                ForEach(Array(summary.rooms.enumerated()), id: \.element.id) { index, room in
                    SummaryRoomCard(index: index, count: summary.rooms.count, roomID: room.id)
                }
                FieldButton(title: summary.rooms.isEmpty ? "Add room" : "Add another room", prominent: false, enabled: model.busy == nil) {
                    model.addSummaryRoom()
                }
                MutedText(text: "To speak a room, add it, tap Speak this room, and say the room, then \"measured\", \"design\", and \"cooling\" with each number.")
                FieldCard {
                    Text("Total measured").font(.headline)
                    let total = SummaryTotals.measuredTotal(summary.rooms)
                    if total.isEmpty {
                        MutedText(text: "Adds up by itself as rooms are measured.")
                    } else {
                        Text(total)
                    }
                    GrowingField(label: "Note under the total", text: text(\.totalNote, limit: summaryFieldLimit))
                }
                FieldCard {
                    Text("Materials and equipment used").font(.headline)
                    GrowingField(label: "Materials and equipment, one per line", text: text(\.materials, limit: summaryFieldLimit))
                }
                FieldCard {
                    Text("Findings and recommendations").font(.headline)
                    GrowingField(label: "Condition found", text: text(\.conditionFound, limit: summaryFieldLimit))
                    GrowingField(label: "Next steps / follow-up", text: text(\.nextSteps, limit: summaryFieldLimit))
                }
                MutedText(text: "Signatures saved on the Signatures page print on this PDF, with lines to sign by hand.")
                FieldButton(title: "Save HVAC Summary PDF", enabled: summary.hasText && model.busy == nil) {
                    model.generateSummary()
                }
            }
            .padding(20)
        }
        .navigationTitle("HVAC Summary")
    }

    private var statusText: String {
        let label = model.draft.status.map(JobStatuses.label) ?? ""
        return label.isEmpty ? "not set" : label
    }

    /// What the PDF's customer block will show, so a missing address or phone is noticed here.
    private var jobCard: some View {
        let draft = model.draft
        let rows = [
            ("City and state", draft.cityState),
            ("Customer name", draft.customerName),
            ("Customer address", draft.customerAddress),
            ("Customer phone", draft.customerPhone),
            ("Technician 1", draft.technician1),
            ("Technician 2", draft.technician2),
        ].filter { !$0.1.trimmingCharacters(in: .whitespaces).isEmpty }
        return FieldCard {
            Text(draft.workOrder.isEmpty ? "Work order" : draft.workOrder).font(.headline)
            if rows.isEmpty {
                MutedText(text: "Add the city, customer, address, phone, and technicians on the job screen if you want them on the PDF.")
            }
            ForEach(rows, id: \.0) { row in
                HStack(alignment: .top) {
                    Text(row.0).font(.caption).foregroundStyle(FieldColor.muted).frame(width: 120, alignment: .leading)
                    Text(row.1).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func text(_ key: WritableKeyPath<ServiceSummary, String>, limit: Int) -> Binding<String> {
        Binding(
            get: { model.draft.summary[keyPath: key] },
            set: { newValue in model.updateSummary { $0[keyPath: key] = String(newValue.prefix(limit)) } }
        )
    }

    private func numberField(_ label: String, _ binding: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.subheadline.weight(.semibold))
            TextField(label, text: binding)
                .keyboardType(.numbersAndPunctuation)
                .textFieldStyle(.roundedBorder)
        }
    }
}

/// One room: its name and the three numbers. Speak this room listens for all four at once.
private struct SummaryRoomCard: View {
    let index: Int
    let count: Int
    let roomID: String
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var dictation = Dictation.shared

    private var fieldID: String { "summary-room-" + roomID }

    private var room: SummaryRoom {
        model.draft.summary.rooms.first { $0.id == roomID } ?? SummaryRoom(id: roomID)
    }

    var body: some View {
        let listening = dictation.isListening(fieldID)
        FieldCard {
            HStack {
                Text(room.room.trimmingCharacters(in: .whitespaces).isEmpty ? "Room \(index + 1)" : room.room)
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                if index > 0 {
                    Button { move(-1) } label: { Image(systemName: "arrow.up").frame(width: 36, height: 36) }
                        .accessibilityLabel("Move room up")
                }
                if index < count - 1 {
                    Button { move(1) } label: { Image(systemName: "arrow.down").frame(width: 36, height: 36) }
                        .accessibilityLabel("Move room down")
                }
                Button(role: .destructive) {
                    if dictation.isListening(fieldID) { dictation.finish() }
                    model.updateSummary { $0.rooms.removeAll { $0.id == roomID } }
                } label: { Image(systemName: "trash").frame(width: 36, height: 36) }
                    .accessibilityLabel("Remove room")
            }
            TextField("Room", text: binding(\.room), prompt: Text("Bedroom #2"))
                .textInputAutocapitalization(.words)
                .textFieldStyle(.roundedBorder)
            HStack(spacing: 8) {
                box("Measured", \.measured)
                box("Design", \.design)
                box("Cooling", \.cooling)
            }
            HStack {
                Button(listening ? "Stop" : "Speak this room") {
                    dictation.toggle(field: fieldID, current: "") { said in
                        apply(SummarySpeech.parseRoom(said))
                    } fail: { message in
                        model.notice = message
                    }
                }
                .font(.subheadline.weight(.semibold))
                if listening {
                    Label("Listening…", systemImage: "mic.fill").font(.footnote).foregroundStyle(.red)
                }
            }
        }
        .onDisappear {
            if dictation.isListening(fieldID) { dictation.finish() }
        }
    }

    private func box(_ label: String, _ key: WritableKeyPath<SummaryRoom, String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption.weight(.semibold))
            TextField(label, text: binding(key))
                .keyboardType(.numbersAndPunctuation)
                .textFieldStyle(.roundedBorder)
        }
    }

    private func binding(_ key: WritableKeyPath<SummaryRoom, String>) -> Binding<String> {
        Binding(
            get: { room[keyPath: key] },
            set: { newValue in
                model.updateSummary { summary in
                    guard let at = summary.rooms.firstIndex(where: { $0.id == roomID }) else { return }
                    summary.rooms[at][keyPath: key] = String(newValue.prefix(summaryShortLimit))
                }
            }
        )
    }

    /// What was said fills the boxes it named. A box that wasn't mentioned keeps what it had.
    private func apply(_ said: SummaryRoom) {
        model.updateSummary { summary in
            guard let at = summary.rooms.firstIndex(where: { $0.id == roomID }) else { return }
            if !said.room.isEmpty { summary.rooms[at].room = said.room }
            if !said.measured.isEmpty { summary.rooms[at].measured = said.measured }
            if !said.design.isEmpty { summary.rooms[at].design = said.design }
            if !said.cooling.isEmpty { summary.rooms[at].cooling = said.cooling }
        }
    }

    private func move(_ step: Int) {
        model.updateSummary { summary in
            guard let from = summary.rooms.firstIndex(where: { $0.id == roomID }) else { return }
            let to = from + step
            guard summary.rooms.indices.contains(to) else { return }
            summary.rooms.swapAt(from, to)
        }
    }
}

// MARK: - Office server

// Signing in to the Cravey Server. None of this shows a sign-in or sends anything until a
// server address has been typed into Settings.

/// The boxes for signing in or creating an account, and the button that does it.
@MainActor
struct ServerSignInForm: View {
    @ObservedObject private var session = ServerSession.shared
    let creating: Bool
    let done: (String) -> Void

    init(creating: Bool, done: @escaping (String) -> Void) {
        self.creating = creating
        self.done = done
    }

    @State private var name = ""
    @State private var email = ""
    @State private var password = ""
    @State private var again = ""
    @State private var problem = ""
    @State private var busy = false

    var body: some View {
        Group {
            if creating {
                TextField("Your name", text: $name)
                    .textContentType(.name)
            }
            TextField("Email", text: $email)
                .textContentType(.username)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            SecureField("Password", text: $password)
                .textContentType(creating ? .newPassword : .password)
            if creating {
                SecureField("Password again", text: $again)
                    .textContentType(.newPassword)
                Text("At least 8 characters.").font(.footnote).foregroundStyle(.secondary)
            }
            if !problem.isEmpty {
                Text(problem).foregroundStyle(FieldColor.rust)
            }
            Button(busy ? "One moment..." : (creating ? "Create account" : "Sign in")) { go() }
                .disabled(busy)
        }
    }

    private func go() {
        let typedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let typedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        if creating && typedName.count < 2 {
            problem = "Type your name."
        } else if typedEmail.isEmpty || password.isEmpty {
            problem = "Type your email and password."
        } else if creating && password != again {
            problem = "The two passwords don't match."
        } else {
            problem = ""
        }
        if !problem.isEmpty { return }
        busy = true
        let client = ServerClient(baseURL: session.url)
        let secret = password
        Task {
            do {
                let answer: SignInAnswer
                if creating {
                    answer = try await client.signUp(name: typedName, email: typedEmail, password: secret)
                } else {
                    answer = try await client.signIn(email: typedEmail, password: secret)
                }
                if let account = answer.account, !answer.token.isEmpty {
                    session.signedInAs(token: answer.token, account: account)
                    password = ""
                    again = ""
                    await session.check()
                    done(creating ? "Your account is created. The office has to let you in before it can be used." : "Signed in.")
                } else {
                    problem = "The server didn't sign you in."
                }
            } catch {
                problem = error.localizedDescription
            }
            busy = false
        }
    }
}

/// The "Office server" part of the Settings screen.
@MainActor
struct ServerSettingsSection: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var session = ServerSession.shared
    @State private var address = ""
    @State private var note = ""
    @State private var busy = false
    @State private var showSignIn = false
    @State private var creating = false
    @State private var showPassword = false
    @State private var showInbox = false
    @State private var inbox: [ReceivedWorkOrder] = []

    var body: some View {
        Section("Office server") {
            Text("Leave this blank unless the office has given you a server address. With it blank, the app never asks you to sign in and nothing is sent anywhere.")
            TextField("Server address", text: $address)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button(address.trimmingCharacters(in: .whitespaces).isEmpty && session.hasServer ? "Remove the server" : "Check") { check() }
                .disabled(busy || (address.trimmingCharacters(in: .whitespaces).isEmpty && !session.hasServer))
            if !note.isEmpty {
                Text(note)
            }
            if session.hasServer {
                if let account = session.account, session.signedIn {
                    Text("Signed in as \(account.name) (\(account.standing)).")
                    if session.canSend {
                        Button("Received work orders") { loadInbox() }.disabled(busy)
                    }
                    Button("Change password") { showPassword = true }
                    Button("Sign out") { signOut() }
                } else {
                    Button("Sign in") {
                        creating = false
                        showSignIn = true
                    }
                    Button("Create an account") {
                        creating = true
                        showSignIn = true
                    }
                }
            }
        }
        .onAppear { address = session.url }
        .sheet(isPresented: $showSignIn) {
            NavigationStack {
                Form {
                    ServerSignInForm(creating: creating) { words in
                        note = words
                        showSignIn = false
                    }
                }
                .navigationTitle(creating ? "Create an account" : "Sign in")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Close") { showSignIn = false } }
                }
            }
        }
        .sheet(isPresented: $showPassword) {
            ServerPasswordSheet { words in
                if !words.isEmpty { note = words }
                showPassword = false
            }
        }
        .sheet(isPresented: $showInbox) {
            NavigationStack {
                List {
                    if inbox.isEmpty {
                        Text("Nothing has been sent to you yet.")
                    }
                    ForEach(inbox) { order in
                        VStack(alignment: .leading, spacing: 4) {
                            Text([order.received ? "" : "NEW", order.jobNumber.isEmpty ? "No job number" : order.jobNumber, order.title]
                                .filter { !$0.isEmpty }.joined(separator: "  "))
                                .font(.body.weight(.semibold))
                            Text("From \(order.fromName)  \(order.fileName)").font(.footnote).foregroundStyle(.secondary)
                            if !order.note.isEmpty {
                                Text(order.note).font(.footnote).foregroundStyle(.secondary)
                            }
                            Button(order.isJobZip ? "Bring this job onto the phone" : "Open or share") { open(order) }
                                .disabled(busy)
                        }
                    }
                }
                .navigationTitle("Received work orders")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Close") { showInbox = false } }
                }
            }
        }
    }

    private func check() {
        guard session.setURL(address) else {
            note = "That doesn't look like a server address. It looks like 192.168.1.50:5080 or name.example.com."
            return
        }
        address = session.url
        guard session.hasServer else {
            note = ""
            return
        }
        busy = true
        note = "Checking..."
        Task {
            await session.check()
            if !session.reached {
                note = session.message
            } else if session.live {
                note = "Connected. The server is live: everyone signs in."
            } else {
                note = "Connected. The server is in testing: signing in is optional."
            }
            busy = false
        }
    }

    private func signOut() {
        let client = ServerClient(baseURL: session.url, token: session.token)
        Task {
            // Signing out on this phone still happens when the server can't be told.
            try? await client.signOut()
            session.signOutHere()
            await session.check()
            note = "Signed out."
        }
    }

    private func loadInbox() {
        busy = true
        let client = ServerClient(baseURL: session.url, token: session.token)
        Task {
            do {
                inbox = try await client.inbox()
                note = ""
                showInbox = true
            } catch {
                note = error.localizedDescription
            }
            busy = false
        }
    }

    private func open(_ order: ReceivedWorkOrder) {
        busy = true
        let client = ServerClient(baseURL: session.url, token: session.token)
        Task {
            do {
                let file = try await client.download(order)
                // It stays marked as new if the server can't be told, which is harmless.
                try? await client.markReceived(order.id)
                showInbox = false
                if order.isJobZip {
                    model.importZip(file)
                } else {
                    model.sharePayload = SharePayload(urls: [file])
                }
            } catch {
                note = error.localizedDescription
                showInbox = false
            }
            busy = false
        }
    }
}

@MainActor
private struct ServerPasswordSheet: View {
    @ObservedObject private var session = ServerSession.shared
    let done: (String) -> Void

    init(done: @escaping (String) -> Void) {
        self.done = done
    }

    @State private var current = ""
    @State private var next = ""
    @State private var again = ""
    @State private var problem = ""
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                SecureField("Current password", text: $current).textContentType(.password)
                SecureField("New password (at least 8 characters)", text: $next).textContentType(.newPassword)
                SecureField("New password again", text: $again).textContentType(.newPassword)
                if !problem.isEmpty {
                    Text(problem).foregroundStyle(FieldColor.rust)
                }
                Button(busy ? "One moment..." : "Change password") { change() }.disabled(busy)
            }
            .navigationTitle("Change password")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { done("") } }
            }
        }
    }

    private func change() {
        if current.isEmpty || next.isEmpty {
            problem = "Fill in every box."
            return
        }
        if next != again {
            problem = "The two new passwords don't match."
            return
        }
        problem = ""
        busy = true
        let client = ServerClient(baseURL: session.url, token: session.token)
        let old = current
        let new = next
        Task {
            do {
                try await client.changePassword(current: old, new: new)
                done("Password changed. Other devices signed in to this account were signed out.")
            } catch {
                problem = error.localizedDescription
            }
            busy = false
        }
    }
}

/// The Job page's "Send to the office" button. Only there when the office has set up a server
/// and this phone is signed in with an account the office has let in.
@MainActor
struct SendToOfficeButton: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var session = ServerSession.shared

    var body: some View {
        if session.canSend {
            FieldButton(title: "Send to the office", prominent: false, enabled: model.busy == nil, action: model.sendJobToServer)
        }
    }
}

/// Wraps the whole app. It shows the app as usual unless a server is set up, that server is
/// live, and this phone has no good sign-in. Then it shows the sign-in page instead.
/// The server is asked again each time the app comes back to the front, at most once a minute.
@MainActor
struct ServerGate<Content: View>: View {
    @ObservedObject private var session = ServerSession.shared
    @Environment(\.scenePhase) private var scenePhase
    private let content: () -> Content

    init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    var body: some View {
        Group {
            if !session.hasServer || session.gate == .open {
                content()
            } else {
                ServerSignInWall()
            }
        }
        .task { await session.check(force: false) }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                Task { await session.check(force: false) }
            }
        }
    }
}

@MainActor
private struct ServerSignInWall: View {
    @ObservedObject private var session = ServerSession.shared
    @State private var creating = false
    @State private var note = ""
    @State private var busy = false

    private var words: String {
        switch session.gate {
        case .waiting:
            return "Your account is waiting for the office to let you in. Tap Check again after they have."
        case .serverDown:
            return (session.message.isEmpty ? "Can't reach the server." : session.message)
                + " A sign-in is needed, so the app can't open until the server is back."
        default:
            return "Sign in to use the app."
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(words)
                }
                if session.gate == .signInNeeded {
                    Section(creating ? "Create an account" : "Sign in") {
                        ServerSignInForm(creating: creating) { words in note = words }
                        Button(creating ? "I already have an account" : "Create an account") { creating.toggle() }
                    }
                } else {
                    Section {
                        Button(busy ? "Checking..." : "Check again") {
                            busy = true
                            Task {
                                await session.check()
                                busy = false
                            }
                        }
                        .disabled(busy)
                        if session.gate == .waiting {
                            Button("Sign out") {
                                session.signOutHere()
                                Task { await session.check() }
                            }
                        }
                    }
                }
                if !note.isEmpty {
                    Section { Text(note) }
                }
                Section {
                    Text("Server: \(session.url)").font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("The Cravey App")
        }
    }
}
