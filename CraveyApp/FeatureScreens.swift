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
    @State private var truckName = ""
    @State private var dispatchPhone = ""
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
            Section("Truck and dispatch") {
                Text("Used by the Truck card on Home. Check-in, 2-Stop Trigger, and Heavy stop texts open Messages with this number and start with \"Dispatch:\". Nothing is sent until you tap send.")
                TextField("Truck number or name (2, or Blue truck)", text: $truckName)
                TextField("Dispatch phone (optional)", text: $dispatchPhone)
                    .keyboardType(.phonePad)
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
            truckName = UserDefaults.standard.string(forKey: "truck_name") ?? ""
            dispatchPhone = UserDefaults.standard.string(forKey: "dispatch_phone") ?? ""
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
            UserDefaults.standard.set(String(singleLine(truckName).prefix(240)).trimmingCharacters(in: .whitespaces), forKey: "truck_name")
            UserDefaults.standard.set(String(singleLine(dispatchPhone).prefix(240)).trimmingCharacters(in: .whitespaces), forKey: "dispatch_phone")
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


// MARK: - Décor Selections

struct DecorSample: Hashable {
    let name: String
    let asset: String
}

struct DecorSection: Hashable {
    let title: String
    let samples: [DecorSample]
}

/// The décor chart cut into its samples, with the same names and groups as the printed chart.
let decorSections: [DecorSection] = [
    DecorSection(title: "Cabinets", samples: [
            DecorSample(name: "Eastern White Oak", asset: "decor_eastern_white_oak"),
            DecorSample(name: "Coal", asset: "decor_coal"),
            DecorSample(name: "Foxwood", asset: "decor_foxwood"),
            DecorSample(name: "Mossy Grove", asset: "decor_mossy_grove"),
    ]),
    DecorSection(title: "Countertops", samples: [
            DecorSample(name: "Silver Quartzite", asset: "decor_silver_quartzite"),
            DecorSample(name: "Basalt Slate", asset: "decor_basalt_slate"),
            DecorSample(name: "Luxe Mango", asset: "decor_luxe_mango"),
            DecorSample(name: "Calacatta Cava", asset: "decor_calacatta_cava"),
            DecorSample(name: "Argento Romano", asset: "decor_argento_romano"),
    ]),
    DecorSection(title: "Main Panels", samples: [
            DecorSample(name: "Corrado Ash", asset: "decor_corrado_ash"),
            DecorSample(name: "Juno Cream", asset: "decor_juno_cream"),
            DecorSample(name: "Bermuda Arctic", asset: "decor_bermuda_arctic"),
            DecorSample(name: "Verbena Dune", asset: "decor_verbena_dune"),
    ]),
    DecorSection(title: "Accent Panels", samples: [
            DecorSample(name: "Felicity Mushroom", asset: "decor_felicity_mushroom"),
            DecorSample(name: "Mae Black Onyx", asset: "decor_mae_black_onyx"),
    ]),
    DecorSection(title: "Exterior Choices", samples: [
            DecorSample(name: "Driftwood", asset: "decor_driftwood"),
            DecorSample(name: "Cypress", asset: "decor_cypress"),
            DecorSample(name: "Clay", asset: "decor_clay"),
            DecorSample(name: "Nantucket (Upgrade)", asset: "decor_nantucket_upgrade"),
            DecorSample(name: "Smoky Ash (Upgrade)", asset: "decor_smoky_ash_upgrade"),
            DecorSample(name: "White B&B (Upgrade)", asset: "decor_white_b_b_upgrade"),
            DecorSample(name: "Carbon B&B (Upgrade)", asset: "decor_carbon_b_b_upgrade"),
    ]),
    DecorSection(title: "Shutters", samples: [
            DecorSample(name: "Black", asset: "decor_black"),
            DecorSample(name: "White", asset: "decor_white"),
            DecorSample(name: "Blue", asset: "decor_blue"),
    ]),
    DecorSection(title: "Interior Paint", samples: [
            DecorSample(name: "Agreeable Gray", asset: "decor_agreeable_gray"),
    ]),
    DecorSection(title: "Tiles", samples: [
            DecorSample(name: "Obsidian", asset: "decor_obsidian"),
            DecorSample(name: "Fuoritono Bianco", asset: "decor_fuoritono_bianco"),
            DecorSample(name: "Storm Grey", asset: "decor_storm_grey"),
            DecorSample(name: "Santorini", asset: "decor_santorini"),
    ]),
    DecorSection(title: "Flooring", samples: [
            DecorSample(name: "Danbury", asset: "decor_danbury"),
            DecorSample(name: "Belleville", asset: "decor_belleville"),
    ]),
    DecorSection(title: "Carpet", samples: [
            DecorSample(name: "Shake It Up", asset: "decor_shake_it_up"),
    ])
]

private let decorChart = DecorSample(name: "Whole chart", asset: "decor_chart")

struct DecorView: View {
    @State private var slides: GallerySlides?
    private let all: [DecorSample] = [decorChart] + decorSections.flatMap(\.samples)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                MutedText(text: "Scroll down to see every sample. Tap one to see it full screen, pinch to zoom, and swipe to the next one. Colors on a screen can look different from the real material, so check the real sample before ordering.")
                FieldCard {
                    Text("Whole chart").font(.headline)
                    Image(decorChart.asset)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .contentShape(Rectangle())
                        .onTapGesture { open(decorChart) }
                        .accessibilityLabel("The whole d\u{00E9}cor chart")
                        .accessibilityAddTraits(.isButton)
                }
                ForEach(decorSections, id: \.title) { section in
                    Text(section.title).font(.headline).padding(.top, 12)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        ForEach(section.samples, id: \.asset) { sample in tile(sample) }
                    }
                }
            }
            .padding(20)
        }
        .fullScreenCover(item: $slides) { slides in
            QuickLookGallery(urls: slides.urls, start: slides.start) { self.slides = nil }
                .ignoresSafeArea()
        }
    }

    private func tile(_ sample: DecorSample) -> some View {
        let upgrade = sample.name.hasSuffix("(Upgrade)")
        let name = upgrade ? String(sample.name.dropLast("(Upgrade)".count)).trimmingCharacters(in: .whitespaces) : sample.name
        return VStack(spacing: 6) {
            Color.white
                .frame(height: 190)
                .overlay(Image(sample.asset).resizable().scaledToFit())
                .clipShape(RoundedRectangle(cornerRadius: 8))
            Text(name)
                .font(InterFont.body(15, weight: .semibold, relative: .subheadline))
                .multilineTextAlignment(.center)
            if upgrade {
                Text("Upgrade").font(.caption.weight(.semibold)).foregroundStyle(FieldColor.rust)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(8)
        .background(FieldColor.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(FieldColor.line, lineWidth: 1))
        .contentShape(Rectangle())
        .onTapGesture { open(sample) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Opens full screen")
    }

    private func open(_ sample: DecorSample) {
        let urls = DecorFiles.urls(for: all)
        guard urls.count == all.count else { return }
        slides = GallerySlides(urls: urls, start: all.firstIndex(of: sample) ?? 0)
    }
}

/// Apple's viewer needs files, so each sample is written once to the app's cache folder,
/// named after the sample so the viewer's title reads like the chart.
enum DecorFiles {
    static func urls(for samples: [DecorSample]) -> [URL] {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let folder = caches.appendingPathComponent("Decor", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var urls: [URL] = []
        for sample in samples {
            let safe = sample.name.replacingOccurrences(of: "/", with: "-")
            let url = folder.appendingPathComponent("\(safe).png")
            if !FileManager.default.fileExists(atPath: url.path) {
                guard let data = UIImage(named: sample.asset)?.pngData() else { continue }
                try? data.write(to: url, options: .atomic)
            }
            urls.append(url)
        }
        return urls
    }
}


// MARK: - Weekly report

struct ReportRow: Identifiable, Equatable {
    var number: Int
    var job: WeeklyReportJob
    var customer: String
    var place: String
    var items: [ReportWorkItem]
    var technicians: [String]
    var folder: URL?
    var id: String { job.workOrder }
    /// The lines printed: checked items, or every item when none are checked.
    var heavy: String
    var work: [String] { chosenWork(items).map { "\u{2022} " + $0.text } }
}

/// The weekly report pages, one small file per week in the app's private support folder
/// (weekly-reports/2026-12-13.json), never inside a job folder.
@MainActor
final class WeeklyReportStore: ObservableObject {
    @Published var week: Date = currentWeekStart()
    @Published var report = WeeklyReportFile(weekStart: weekStartISO())
    @Published var rows: [ReportRow] = []
    @Published var map: UIImage?
    @Published var loading = false
    @Published var thisWeek = WeeklyReportFile()
    private var refreshTask: Task<Void, Never>?

    private var directory: URL {
        let url = SupportFiles.directory().appendingPathComponent("weekly-reports", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func read(_ week: Date) -> WeeklyReportFile {
        let key = isoDay(week)
        let url = directory.appendingPathComponent("\(key).json")
        guard let data = try? Data(contentsOf: url),
              var file = try? JSONDecoder().decode(WeeklyReportFile.self, from: data) else {
            return WeeklyReportFile(weekStart: key)
        }
        file.weekStart = key
        return file
    }

    @discardableResult
    func update(_ week: Date, _ change: (WeeklyReportFile) -> WeeklyReportFile) -> WeeklyReportFile {
        let current = read(week)
        var next = change(current)
        next.weekStart = isoDay(week)
        if next != current {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let data = try? encoder.encode(next) {
                try? data.write(to: directory.appendingPathComponent("\(isoDay(week)).json"), options: .atomic)
            }
        }
        if isoDay(week) == weekStartISO() { thisWeek = next }
        if isoDay(week) == isoDay(self.week) { report = next }
        return next
    }

    var isThisWeek: Bool { isoDay(week) == weekStartISO() }

    func show(_ week: Date, model: AppModel) {
        self.week = week
        report = read(week)
        rows = []
        map = nil
        refresh(model)
    }

    func loadThisWeek() { thisWeek = read(currentWeekStart()) }

    func has(_ workOrder: String) -> Bool {
        !workOrder.isEmpty && thisWeek.weekStart == weekStartISO() && thisWeek.has(workOrder)
    }

    func add(_ model: AppModel) {
        let workOrder = model.draft.workOrder.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !workOrder.isEmpty else { return }
        let address = model.draft.customerAddress
        let city = model.draft.cityState
        Task {
            let place = await findPlace(model, workOrder: workOrder, address: address, city: city)
            let week = currentWeekStart()
            update(week) { $0.adding(workOrder, today: Date(), lat: place?.0, lng: place?.1) }
            if isoDay(week) == isoDay(self.week) { refresh(model) }
            model.notice = "Added to this week's report. Pick the days worked on the Weekly report page."
        }
    }

    func removeCurrent(_ model: AppModel) {
        let workOrder = model.draft.workOrder
        update(currentWeekStart()) { $0.removing(workOrder) }
        if isThisWeek { refresh(model) }
        model.notice = "Removed from this week's report."
    }

    func setJob(_ workOrder: String, days: [String], done: [String], model: AppModel) {
        update(week) { $0.withDays(workOrder, days).withDone(workOrder, done) }
        refresh(model)
    }

    func remove(_ workOrder: String, model: AppModel) {
        update(week) { $0.removing(workOrder) }
        refresh(model)
    }

    func setNotes(_ text: String) {
        let clean = String(text.prefix(weeklyNotesLimit))
        update(week) { var next = $0; next.notes = clean; return next }
    }

    private func findPlace(_ model: AppModel, workOrder: String, address: String, city: String) async -> (Double, Double)? {
        if let pin = model.planner.file.entries.first(where: { sameWorkOrder($0.workOrder, workOrder) }) {
            return (pin.lat, pin.lng)
        }
        let query = [address, city].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: ", ")
        if query.isEmpty { return nil }
        guard let hit = (try? await AddressLookup.lookup(query))?.first else { return nil }
        return (hit.lat, hit.lng)
    }

    /// Reads each job's details, finds missing places, and redraws the map.
    func refresh(_ model: AppModel) {
        refreshTask?.cancel()
        let week = self.week
        refreshTask = Task {
            loading = true
            defer { loading = false }
            var built: [ReportRow] = []
            for (index, job) in report.ordered().enumerated() {
                var job = job
                let folder = WorkOrderNames.key(job.workOrder).flatMap { model.store.findJob(folderName: $0) }
                let draft = folder.flatMap { try? model.store.read(folder: $0) }
                if (job.lat == nil || job.lng == nil), let draft,
                   let place = await findPlace(model, workOrder: job.workOrder, address: draft.customerAddress, city: draft.cityState) {
                    job.lat = place.0
                    job.lng = place.1
                    if isoDay(week) == isoDay(self.week) {
                        update(week) { $0.withPlace(job.workOrder, lat: place.0, lng: place.1) }
                    }
                }
                let items: [ReportWorkItem] = (draft?.problems ?? []).enumerated().compactMap { index, problem in
                    let asked = problem.complaint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? problem.notes.trimmingCharacters(in: .whitespacesAndNewlines)
                        : problem.complaint.trimmingCharacters(in: .whitespacesAndNewlines)
                    let fix = problem.solution.trimmingCharacters(in: .whitespacesAndNewlines)
                    if asked.isEmpty && fix.isEmpty { return nil }
                    return ReportWorkItem(
                        key: reportWorkKey(problem.id, index),
                        text: fix.isEmpty ? asked : asked.isEmpty ? fix : "\(asked) \u{2014} \(fix)",
                        done: problem.done
                    )
                }
                built.append(ReportRow(
                    number: index + 1,
                    job: job,
                    customer: draft?.customerName.trimmingCharacters(in: .whitespaces) ?? "",
                    place: [draft?.customerAddress ?? "", draft?.cityState ?? ""]
                        .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: ", "),
                    items: items,
                    technicians: [draft?.technician1 ?? "", draft?.technician2 ?? ""],
                    folder: folder,
                    heavy: draft?.heavyStop.trimmingCharacters(in: .whitespaces) ?? ""
                ))
            }
            if Task.isCancelled || isoDay(week) != isoDay(self.week) { return }
            rows = built
            map = await ReportMap.picture(rows: built, size: CGSize(width: 1000, height: 620))
        }
    }

    func buildPdf(_ model: AppModel) {
        guard !report.jobs.isEmpty else {
            model.alertMessage = "Add at least one job to this week first. Open a job and tap Add job to current week."
            return
        }
        model.busy = "Building the weekly report PDF\u{2026}"
        let week = self.week
        let rows = self.rows
        let notes = report.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let store = model.store
        Task {
            let defaults = UserDefaults.standard
            let settingsNames = [defaults.string(forKey: "tech_name_1") ?? "", defaults.string(forKey: "tech_name_2") ?? ""]
                .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            let techs = reportTechnicians(settingsNames.isEmpty ? rows.flatMap(\.technicians) : settingsNames)
            let groups: [ReportReceiptGroup] = rows.map { row in
                guard let folder = row.folder else {
                    return ReportReceiptGroup(workOrder: row.job.workOrder, customer: row.customer, receipts: [])
                }
                let entries = Dictionary(store.readReceipts(folder: folder).map { ($0.fileName, $0) }, uniquingKeysWith: { a, _ in a })
                let photos = store.listMedia(folder: folder).filter { $0.kind == .receipt }
                let lines: [(Date, ReportReceiptLine)] = photos.compactMap { photo in
                    let saved = (try? photo.url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
                    let entry = entries[photo.name]
                    guard receiptInWeek(date: entry?.date ?? "", saved: saved, weekStart: week) else { return nil }
                    let when = parseISODay(entry?.date ?? "") ?? saved
                    return (when, ReportReceiptLine(
                        date: formatPlannerDate(when),
                        vendor: entry?.vendor ?? "",
                        category: entry?.category ?? "",
                        amountCents: entry?.amountCents
                    ))
                }
                return ReportReceiptGroup(
                    workOrder: row.job.workOrder,
                    customer: row.customer,
                    receipts: lines.sorted { $0.0 < $1.0 }.map(\.1)
                )
            }
            let created = DateFormatter()
            created.locale = Locale(identifier: "en_US_POSIX")
            created.dateFormat = "MMMM d, yyyy"
            let reportModel = WeeklyReportModel(
                range: reportRangeLabel(week),
                generated: "Created " + created.string(from: Date()),
                technicians: techs,
                jobs: rows.map { row in
                    ReportJobLine(
                        number: row.number,
                        workOrder: row.job.workOrder,
                        customer: row.customer,
                        place: row.place,
                        days: reportDaysLabel(row.job.days, long: true),
                        dates: reportDayDates(week, row.job.days),
                        work: (row.heavy.isEmpty ? [] : ["HEAVY STOP: \(row.heavy)"]) + row.work,
                        onMap: row.job.lat != nil && row.job.lng != nil
                    )
                },
                notes: notes,
                receipts: groups
            )
            let picture = await ReportMap.picture(rows: rows, size: CGSize(width: 1600, height: 1000))
            do {
                let url = try WeeklyReportPdf.write(reportModel, map: picture, fileName: reportFileName(week), logo: UIImage(named: "Logo"))
                model.busy = nil
                model.pdfReady = PdfReady(url: url, body: "\(url.deletingPathExtension().lastPathComponent) is ready.", jobName: url.deletingPathExtension().lastPathComponent)
            } catch {
                model.busy = nil
                model.alertMessage = error.localizedDescription
            }
        }
    }
}

/// A still Apple Maps picture with numbered pins matching the report list.
enum ReportMap {
    @MainActor
    static func picture(rows: [ReportRow], size: CGSize) async -> UIImage? {
        let pins = rows.compactMap { row -> (Int, CLLocationCoordinate2D)? in
            guard let lat = row.job.lat, let lng = row.job.lng else { return nil }
            return (row.number, CLLocationCoordinate2D(latitude: lat, longitude: lng))
        }
        guard !pins.isEmpty else { return nil }
        var rect = MKMapRect.null
        for pin in pins {
            let point = MKMapPoint(pin.1)
            rect = rect.union(MKMapRect(x: point.x, y: point.y, width: 0, height: 0))
        }
        let minimum = 4_000.0
        if rect.size.width < minimum || rect.size.height < minimum {
            rect = rect.insetBy(dx: -max(0, minimum - rect.size.width) / 2, dy: -max(0, minimum - rect.size.height) / 2)
        }
        rect = rect.insetBy(dx: -rect.size.width * 0.18, dy: -rect.size.height * 0.18)
        let options = MKMapSnapshotter.Options()
        options.mapRect = rect
        options.size = size
        options.scale = 1
        options.pointOfInterestFilter = .excludingAll
        let snapshot: MKMapSnapshotter.Snapshot
        do {
            snapshot = try await MKMapSnapshotter(options: options).start()
        } catch {
            return nil
        }
        let scale = max(1, size.width / 700)
        return UIGraphicsImageRenderer(size: size).image { _ in
            snapshot.image.draw(at: .zero)
            let navy = UIColor(red: 31 / 255, green: 58 / 255, blue: 77 / 255, alpha: 1)
            let radius = 14 * scale
            for pin in pins.sorted(by: { $0.0 < $1.0 }) {
                let point = snapshot.point(for: pin.1)
                let circle = UIBezierPath(ovalIn: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2))
                navy.setFill()
                circle.fill()
                UIColor.white.setStroke()
                circle.lineWidth = 3 * scale
                circle.stroke()
                let text = "\(pin.0)" as NSString
                let attributes: [NSAttributedString.Key: Any] = [.font: UIFont.boldSystemFont(ofSize: 15 * scale), .foregroundColor: UIColor.white]
                let textSize = text.size(withAttributes: attributes)
                text.draw(at: CGPoint(x: point.x - textSize.width / 2, y: point.y - textSize.height / 2), withAttributes: attributes)
            }
        }
    }
}

struct WeeklyReportView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var weekly: WeeklyReportStore
    @State private var editing: WeeklyReportJob?
    @State private var notes = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Button("\u{2039} Previous") { move(-1) }
                    Spacer()
                    Text(reportRangeLabel(weekly.week)).font(.headline).multilineTextAlignment(.center)
                    Spacer()
                    Button("Next \u{203A}") { move(1) }.disabled(weekly.isThisWeek)
                }
                .frame(minHeight: 44)
                MutedText(text: "Open a job and tap Add job to current week. Then tap each job here to pick the days it was worked. The PDF lists the jobs, a map, your notes, and that week's receipts.")
                Text("Jobs (\(weekly.report.jobs.count))").font(.headline)
                if weekly.report.jobs.isEmpty {
                    MutedText(text: weekly.isThisWeek ? "No jobs added this week yet." : "No jobs were added that week.")
                }
                ForEach(Array(weekly.report.ordered().enumerated()), id: \.element.workOrder) { index, job in
                    jobCard(index + 1, job)
                }
                if !weekly.report.jobs.isEmpty {
                    Text("Map").font(.headline).padding(.top, 8)
                    ZStack {
                        Color(red: 230 / 255, green: 237 / 255, blue: 242 / 255)
                        if let map = weekly.map {
                            Image(uiImage: map).resizable().scaledToFit()
                        } else if weekly.loading {
                            ProgressView()
                        } else {
                            MutedText(text: "No job addresses could be found for the map.").padding()
                        }
                    }
                    .aspectRatio(1000 / 620, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .accessibilityLabel("Map of this week's jobs, numbered like the list")
                }
                Text("Notes (optional)").font(.headline).padding(.top, 8)
                TextField("Left off the PDF when empty", text: $notes, axis: .vertical)
                    .lineLimit(3...10)
                    .padding(10)
                    .background(FieldColor.card, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(FieldColor.line, lineWidth: 1))
                    .onChange(of: notes) { value in weekly.setNotes(value) }
                FieldButton(
                    title: "Create weekly report PDF",
                    enabled: model.busy == nil && !weekly.report.jobs.isEmpty && !weekly.loading
                ) { weekly.buildPdf(model) }
                    .padding(.top, 8)
            }
            .padding(20)
        }
        .onAppear {
            weekly.show(currentWeekStart(), model: model)
            notes = weekly.report.notes
        }
        .sheet(item: $editing) { job in
            ReportDaysSheet(
                workOrder: job.workOrder,
                customer: weekly.rows.first { $0.job.workOrder == job.workOrder }?.customer ?? "",
                picked: Set(job.days),
                items: weekly.rows.first { $0.job.workOrder == job.workOrder }?.items ?? [],
                done: Set(job.done)
            ) { days, done in
                weekly.setJob(job.workOrder, days: days, done: done, model: model)
            } onRemove: {
                weekly.remove(job.workOrder, model: model)
            }
        }
    }

    private func move(_ weeks: Int) {
        let next = Calendar.current.date(byAdding: .day, value: 7 * weeks, to: weekly.week) ?? weekly.week
        weekly.show(next, model: model)
        notes = weekly.report.notes
    }

    private func jobCard(_ number: Int, _ job: WeeklyReportJob) -> some View {
        let row = weekly.rows.first { $0.job.workOrder == job.workOrder }
        return Button { editing = job } label: {
            FieldCard {
                HStack(alignment: .top, spacing: 12) {
                    Text("\(number)")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(FieldColor.navy, in: Circle())
                    VStack(alignment: .leading, spacing: 3) {
                        Text(job.workOrder).font(.headline).foregroundStyle(FieldColor.ink)
                        let details = [row?.customer ?? "", row?.place ?? ""].filter { !$0.isEmpty }.joined(separator: " \u{00B7} ")
                        if !details.isEmpty { Text(details).foregroundStyle(FieldColor.muted) }
                        if row != nil && row?.folder == nil {
                            Text("This job's folder isn't on this phone.").foregroundStyle(FieldColor.rust)
                        }
                        Text(reportDaysLabel(job.days, long: true))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(job.days.isEmpty ? FieldColor.rust : FieldColor.navy)
                        if let row, !row.items.isEmpty {
                            let shown = chosenWork(row.items).count
                            Text(shown == row.items.count ? "All \(row.items.count) work items listed" : "\(shown) of \(row.items.count) work items listed")
                                .font(.caption).foregroundStyle(FieldColor.muted)
                        }
                        if row != nil && (job.lat == nil || job.lng == nil) {
                            Text("Not on the map yet (address not found).").font(.caption).foregroundStyle(FieldColor.muted)
                        }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "calendar.badge.plus").foregroundStyle(FieldColor.navy)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint("Pick the days worked")
    }
}

struct ReportDaysSheet: View {
    let workOrder: String
    let customer: String
    @State var picked: Set<String>
    let items: [ReportWorkItem]
    let onSave: ([String], [String]) -> Void
    let onRemove: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var confirmRemove = false

    init(workOrder: String, customer: String, picked: Set<String>, items: [ReportWorkItem], done: Set<String>,
         onSave: @escaping ([String], [String]) -> Void, onRemove: @escaping () -> Void) {
        self.workOrder = workOrder
        self.customer = customer
        _picked = State(initialValue: picked)
        self.items = items
        self.onSave = onSave
        self.onRemove = onRemove
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(PlanDay.allCases, id: \.self) { day in
                        Button {
                            if picked.contains(day.rawValue) { picked.remove(day.rawValue) } else { picked.insert(day.rawValue) }
                        } label: {
                            HStack {
                                Text(day.label).foregroundStyle(FieldColor.ink)
                                Spacer()
                                if picked.contains(day.rawValue) {
                                    Image(systemName: "checkmark").foregroundStyle(FieldColor.navy)
                                }
                            }
                            .frame(minHeight: 44)
                        }
                        .accessibilityValue(picked.contains(day.rawValue) ? "Picked" : "Not picked")
                    }
                } header: {
                    Text([workOrder, customer].filter { !$0.isEmpty }.joined(separator: " \u{00B7} "))
                } footer: {
                    Text("Tap every day this job was worked. A job that took more than one day can have several.")
                }
                Section {
                    if items.isEmpty {
                        Text("This job has no work items written yet.").foregroundStyle(FieldColor.muted)
                    }
                    ForEach(chosenWork(items)) { item in
                        Text("\u{2022} " + item.text).foregroundStyle(FieldColor.ink)
                    }
                } header: {
                    Text("Work done this week")
                } footer: {
                    if !items.isEmpty {
                        Text(items.contains(where: \.done)
                             ? "Only the \(chosenWork(items).count) of \(items.count) items checked Done on the Work order page go on the report."
                             : "Nothing is checked Done on this job's Work order page, so every item goes on the report.")
                    }
                }
                Section {
                    Button("Remove job from this report", role: .destructive) { confirmRemove = true }
                }
            }
            .navigationTitle("Days worked")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(PlanDay.allCases.map(\.rawValue).filter { picked.contains($0) }, [])
                        dismiss()
                    }
                }
            }
            .confirmationDialog("Remove \(workOrder) from this report?", isPresented: $confirmRemove, titleVisibility: .visible) {
                Button("Remove", role: .destructive) {
                    onRemove()
                    dismiss()
                }
                Button("Keep", role: .cancel) {}
            } message: {
                Text("The job itself is not changed.")
            }
        }
    }
}


// MARK: - Truck card, dispatch texts, heavy stop, return jobs

struct DispatchDraft: Equatable {
    var title: String
    var text: String
    var warning: String?
    var triggerWindow: String?
}

enum TruckSheet: Identifiable, Equatable {
    case trigger
    case heavy
    case message(DispatchDraft)
    var id: String {
        switch self {
        case .trigger: return "trigger"
        case .heavy: return "heavy"
        case .message(let draft): return "message-\(draft.text)"
        }
    }
}

/// The truck's diary (truck-log.json in the app's private support folder) and the truck dialogs.
@MainActor
final class TruckStore: ObservableObject {
    @Published var log = TruckLogFile()
    @Published var sheet: TruckSheet?
    @Published var signOffReminder = false
    @Published var askFinishAll = false
    @Published var askReturnJob = false

    var truckName: String { UserDefaults.standard.string(forKey: "truck_name") ?? "" }
    var dispatchPhone: String { UserDefaults.standard.string(forKey: "dispatch_phone") ?? "" }

    private var url: URL { SupportFiles.directory().appendingPathComponent("truck-log.json") }

    func load() {
        guard let data = try? Data(contentsOf: url), let file = try? JSONDecoder().decode(TruckLogFile.self, from: data) else {
            log = TruckLogFile()
            return
        }
        log = file
    }

    private func save(_ next: TruckLogFile) {
        log = next
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(next) { try? data.write(to: url, options: .atomic) }
    }

    func markDone(_ workOrder: String) {
        guard !workOrder.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        load()
        save(log.marking(workOrder, today: Date()))
    }

    func settle(left: Int) {
        let next = log.afterCount(left)
        if next != log { save(next) }
    }

    /// Jobs on this phone not yet Completed and not on this week's report.
    func left(_ model: AppModel) -> Int {
        let week = model.weekly.thisWeek
        let current = weekStartISO()
        return model.jobs.filter { job in
            let status = model.folder?.standardizedFileURL == job.folder.standardizedFileURL ? model.draft.status : job.status
            return stillOnTruck(status: status, onWeekReport: week.weekStart == current && week.has(job.workOrder))
        }.count
    }

    func finishedToday() -> Int { log.finishedOn(Date()).count }

    func startCheckIn(_ model: AppModel) {
        let finished = log.finishedOn(Date())
        let unsigned = finished.filter { wo in
            guard let folder = WorkOrderNames.key(wo).flatMap({ model.store.findJob(folderName: $0) }) else { return false }
            return !model.store.hasSignatures(in: folder)
        }
        sheet = .message(DispatchDraft(
            title: "End of day check-in",
            text: checkInText(truck: truckName, finishedToday: finished.count, left: left(model)),
            warning: unsigned.isEmpty ? nil : "Finished today without saved signatures: \(unsigned.joined(separator: ", ")). Get the homeowner's sign-off today."
        ))
    }

    func startTrigger(window: String) {
        sheet = .message(DispatchDraft(title: "2-Stop Trigger", text: triggerText(truck: truckName, window: window), triggerWindow: window))
    }

    func startHeavy(_ model: AppModel, reasons: Set<String>, note: String) {
        let summary = heavySummary(reasons, note: note)
        model.updateDraft { $0.heavyStop = summary.isEmpty ? "heavy stop" : summary }
        sheet = .message(DispatchDraft(title: "Heavy stop", text: heavyText(truck: truckName, workOrder: model.draft.workOrder, summary: summary)))
    }

    /// Opens Messages with the text typed in. Nothing is sent until the person taps send.
    func openMessages(_ draft: DispatchDraft, model: AppModel) {
        sheet = nil
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: " -_.!~*'()")
        let body = (draft.text.addingPercentEncoding(withAllowedCharacters: allowed) ?? "").replacingOccurrences(of: " ", with: "%20")
        let number = dispatchPhone.filter { $0.isNumber || $0 == "+" }
        guard let link = URL(string: "sms:\(number)&body=\(body)") else { return }
        UIApplication.shared.open(link) { opened in
            Task { @MainActor in
                if !opened {
                    model.alertMessage = "Messages couldn't open on this phone."
                } else if let window = draft.triggerWindow {
                    self.load()
                    var next = self.log
                    next.triggerSent = true
                    next.triggerWindow = window
                    self.save(next)
                }
            }
        }
    }
}

struct TruckCard: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var truck: TruckStore
    @ObservedObject var weekly: WeeklyReportStore

    var body: some View {
        let left = truck.left(model)
        let due = (1...triggerStops).contains(left) && !truck.log.triggerSent
        VStack(alignment: .leading, spacing: 8) {
            Text(truckLabel(truck.truckName).isEmpty ? "My truck" : truckLabel(truck.truckName))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(FieldColor.muted)
            Text(left == 0 ? "No stops left" : left == 1 ? "1 stop left" : "\(left) stops left")
                .font(.title.weight(.bold))
                .foregroundStyle(due ? FieldColor.rust : FieldColor.ink)
            MutedText(text: "Finished today: \(truck.finishedToday()). A job comes off the count when its status is Completed or it is added to this week's report.")
            if truck.truckName.trimmingCharacters(in: .whitespaces).isEmpty {
                Button("Add your truck number in Settings") { model.openSettings() }
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
            }
            if due {
                FieldButton(title: "2 stops left \u{2014} send 2-Stop Trigger", rust: false) { truck.sheet = .trigger }
            } else if truck.log.triggerSent {
                Text("2-Stop Trigger sent" + (truck.log.triggerWindow.isEmpty ? "" : " (return \(truck.log.triggerWindow))"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(FieldColor.navy)
            }
            FieldButton(title: "End of day check-in", prominent: false) { truck.startCheckIn(model) }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(due ? Color(red: 245 / 255, green: 231 / 255, blue: 226 / 255) : FieldColor.card, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(due ? FieldColor.rust : FieldColor.line, lineWidth: due ? 1.5 : 1))
        .onAppear {
            truck.load()
            weekly.loadThisWeek()
        }
        .onChange(of: left) { value in truck.settle(left: value) }
    }
}

struct TripCard: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var weekly: WeeklyReportStore
    @ObservedObject var truck: TruckStore

    var body: some View {
        let draft = model.draft
        let onWeek = weekly.has(draft.workOrder)
        FieldCard {
            Text("This trip").font(.headline)
            if !draft.returnOf.isEmpty {
                MutedText(text: "Return job for \(draft.returnOf).")
            }
            if !draft.heavyStop.isEmpty {
                HStack(alignment: .top, spacing: 8) {
                    Text("HEAVY STOP")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(FieldColor.rust, in: Capsule())
                    Text(draft.heavyStop)
                }
            }
            MutedText(text: onWeek ? "On this week's report." : "Not on this week's report yet.")
            if onWeek {
                FieldButton(title: "Open weekly report") { model.openWeeklyReport() }
                FieldButton(title: "Remove from week", prominent: false) { weekly.removeCurrent(model) }
            } else {
                FieldButton(title: "Add job to current week", enabled: !draft.workOrder.isEmpty) {
                    weekly.add(model)
                    truck.markDone(draft.workOrder)
                }
            }
            if draft.heavyStop.isEmpty {
                FieldButton(title: "Heavy stop", prominent: false) { truck.sheet = .heavy }
            } else {
                FieldButton(title: "Clear heavy stop", prominent: false) { model.updateDraft { $0.heavyStop = "" } }
            }
            if hasOpenWork(draft) {
                FieldButton(title: "Create return job folder", prominent: false) { truck.askReturnJob = true }
            }
        }
        .onAppear { weekly.loadThisWeek() }
    }
}

/// The truck sheets and alerts, attached once at the top of the app.
struct TruckSheets: ViewModifier {
    @ObservedObject var truck: TruckStore
    let model: AppModel

    func body(content: Content) -> some View {
        content
            .sheet(item: $truck.sheet) { sheet in
                switch sheet {
                case .trigger: TriggerSheet(truck: truck)
                case .heavy: HeavySheet(truck: truck, model: model)
                case .message(let draft): DispatchSheet(draft: draft, phone: truck.dispatchPhone) { truck.openMessages(draft, model: model) }
                }
            }
            .alert("Get the sign-off today", isPresented: $truck.signOffReminder) {
                Button("Open signatures") { model.openSignatures() }
                Button("Later", role: .cancel) {}
            } message: {
                Text("This job is Completed but the homeowner's signatures aren't saved yet. Signed paperwork is due the same day.")
            }
            .alert("All work is done", isPresented: $truck.askFinishAll) {
                Button("Set to Completed") { model.setStatus(JobStatuses.completed) }
                Button("Not yet", role: .cancel) {}
            } message: {
                Text("Every task on this work order is checked done. Set the job's status to Completed?")
            }
            .alert("Create return job folder?", isPresented: $truck.askReturnJob) {
                Button("Create") { model.createReturnJob() }
                Button("Cancel", role: .cancel) {}
            } message: {
                let open = model.draft.problems.filter { $0.hasText && !$0.done }.count
                Text("A new job named like Return1-\(model.draft.workOrder) is made with the same customer, the \(open) task\(open == 1 ? "" : "s") not checked done, and copies of this job's photos and videos. This job stays as it is.")
            }
    }
}

private struct DispatchSheet: View {
    let draft: DispatchDraft
    let phone: String
    let onOpen: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let warning = draft.warning { Text(warning).foregroundStyle(FieldColor.rust) }
                    MutedText(text: "This text opens in Messages. Nothing is sent until you tap send.")
                    Text(draft.text)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(red: 230 / 255, green: 237 / 255, blue: 242 / 255), in: RoundedRectangle(cornerRadius: 12))
                    if phone.trimmingCharacters(in: .whitespaces).isEmpty {
                        MutedText(text: "No dispatch phone is saved in Settings, so pick who to send it to in Messages.")
                    }
                    FieldButton(title: "Open Messages", action: onOpen)
                }
                .padding(20)
            }
            .navigationTitle(draft.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

private struct ChipGrid: View {
    let choices: [String]
    let selected: Set<String>
    let onPick: (String) -> Void
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 8)], spacing: 8) {
            ForEach(choices, id: \.self) { choice in
                let on = selected.contains(choice)
                Button { onPick(choice) } label: {
                    HStack(spacing: 4) {
                        if on { Image(systemName: "checkmark") }
                        Text(choice).font(.subheadline.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .foregroundStyle(on ? Color.white : FieldColor.navy)
                    .background(on ? FieldColor.navy : Color(red: 230 / 255, green: 237 / 255, blue: 242 / 255), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityValue(on ? "Picked" : "Not picked")
            }
        }
    }
}

private struct TriggerSheet: View {
    @ObservedObject var truck: TruckStore
    @State private var window = ""
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("When will you be back for the next load? Pick one, or leave it blank.")
                    ChipGrid(choices: returnWindows, selected: [window]) { picked in window = window == picked ? "" : picked }
                    FieldButton(title: "Next") { truck.startTrigger(window: window) }
                }
                .padding(20)
            }
            .navigationTitle("2-Stop Trigger")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { truck.sheet = nil } } }
        }
    }
}

private struct HeavySheet: View {
    @ObservedObject var truck: TruckStore
    let model: AppModel
    @State private var reasons: Set<String> = []
    @State private var note = ""
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("What makes this a heavy stop? Pick all that apply.")
                    ChipGrid(choices: heavyReasons, selected: reasons) { picked in
                        if reasons.contains(picked) { reasons.remove(picked) } else { reasons.insert(picked) }
                    }
                    TextField("Short note (optional)", text: $note)
                        .padding(10)
                        .background(FieldColor.card, in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(FieldColor.line, lineWidth: 1))
                    FieldButton(title: "Next", enabled: !reasons.isEmpty || !note.trimmingCharacters(in: .whitespaces).isEmpty) {
                        truck.startHeavy(model, reasons: reasons, note: String(note.prefix(200)))
                    }
                }
                .padding(20)
            }
            .navigationTitle("Heavy stop")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { truck.sheet = nil } } }
        }
    }
}
