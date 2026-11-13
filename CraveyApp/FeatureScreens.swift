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
            Section("About") {
                Text("Job files, photos, and signatures stay on this phone. Only the planner and mileage log use the internet, for maps and driving miles.")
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
        request.setValue("com.fieldjobkit.app/1.20.0", forHTTPHeaderField: "User-Agent")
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

