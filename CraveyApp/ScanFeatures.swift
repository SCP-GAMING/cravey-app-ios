import CoreLocation
import CraveyCore
import PDFKit
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import Vision

// MARK: - Reading text from a photo

enum ScanError: LocalizedError {
    case unreadable

    var errorDescription: String? {
        "Couldn't read that photo. Try again with the page flat and well lit."
    }
}

/// Reads printed text from a photo, on the phone. Nothing is sent anywhere.
enum TextReader {
    static func lines(in image: UIImage) async throws -> [OcrLine] {
        // Redrawing turns the photo upright and keeps it to a size the reader handles quickly.
        let upright = image.fitted(longEdge: 3000)
        guard let picture = upright.cgImage else { throw ScanError.unreadable }
        let width = Double(picture.width)
        let height = Double(picture.height)
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                // Correction would "fix" serial numbers and names into dictionary words.
                request.usesLanguageCorrection = false
                request.recognitionLanguages = ["en-US"]
                do {
                    try VNImageRequestHandler(cgImage: picture, options: [:]).perform([request])
                    let found = (request.results ?? []).compactMap { seen -> OcrLine? in
                        guard let text = seen.topCandidates(1).first?.string else { return nil }
                        let box = seen.boundingBox
                        return OcrLine.fromBottomLeftFractions(
                            text: text,
                            minX: Double(box.minX), minY: Double(box.minY), maxX: Double(box.maxX), maxY: Double(box.maxY),
                            imageWidth: width, imageHeight: height
                        )
                    }
                    continuation.resume(returning: found)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}

// MARK: - Reading a PDF

/// Turns the first pages of a work order PDF into pictures, so they can be read like a photo.
/// The PDF is only read. It is not copied into the job.
enum PdfPages {
    static let longEdge: CGFloat = 2400

    /// Up to `limit` pages, each on white. Nil when the file can't be opened, for example
    /// because it needs a password.
    static func pictures(of url: URL, limit: Int = 2) -> [UIImage]? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let document = PDFDocument(url: url), !document.isLocked, document.pageCount > 0 else { return nil }
        var pages: [UIImage] = []
        for index in 0..<min(limit, document.pageCount) {
            guard let page = document.page(at: index) else { continue }
            let box = page.bounds(for: .mediaBox)
            // A page stored turned on its side reports its unturned size.
            let turned = page.rotation % 180 != 0
            let width = turned ? box.height : box.width
            let height = turned ? box.width : box.height
            guard width > 0, height > 0 else { continue }
            let scale = longEdge / max(width, height)
            pages.append(page.thumbnail(of: CGSize(width: width * scale, height: height * scale), for: .mediaBox))
        }
        return pages.isEmpty ? nil : pages
    }
}

// MARK: - Scan button

private struct ScanResult: Identifiable {
    let id = UUID()
    let scanned: ScannedCustomer
}

/// "Scan customer info" on a job: a photo of the printed work order fills the customer boxes.
/// With `forNewJob` it is "Scan work order" on the Jobs page instead: the job number comes from
/// the Serial #, and confirming starts that job. The photo is only read. It is never saved.
struct ScanButton: View {
    @EnvironmentObject private var model: AppModel
    var forNewJob = false
    @State private var choosing = false
    @State private var showCamera = false
    @State private var showPicker = false
    @State private var picked: PhotosPickerItem?
    @State private var showPdfPicker = false
    @State private var reading = false
    @State private var result: ScanResult?

    private var title: String {
        if reading { return "Reading…" }
        return forNewJob ? "Scan work order" : "Scan customer info"
    }

    private var guide: String {
        forNewJob
            ? "Take a photo of the top of the printed work order, with the serial or VIN number and the customer's name and address both in the picture. You can also choose a photo you already took, or a PDF of the work order. Works with Cavco, Franklin, and Clayton work orders."
            : "Take a photo of the customer section of the printed work order (Cavco, Franklin, or Clayton). You can also choose a photo you already took, or a PDF of the work order."
    }

    var body: some View {
        FieldButton(title: title, prominent: false, enabled: model.busy == nil && !reading) {
            choosing = true
        }
        .confirmationDialog(forNewJob ? "Scan work order" : "Scan customer info", isPresented: $choosing, titleVisibility: .visible) {
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button("Take photo") { showCamera = true }
            }
            Button("Choose photo") { showPicker = true }
            Button("Choose PDF") { showPdfPicker = true }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(guide)
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker(mode: .photo) { image in
                read(image)
            } onVideo: { _ in }
            .ignoresSafeArea()
        }
        .photosPicker(isPresented: $showPicker, selection: $picked, matching: .images)
        .onChange(of: picked) { item in
            guard let item else { return }
            picked = nil
            reading = true
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    read(image)
                } else {
                    reading = false
                    model.alertMessage = "That photo could not be read."
                }
            }
        }
        // On its own background view so it never clashes with another file picker on the page.
        .background(
            Color.clear.fileImporter(isPresented: $showPdfPicker, allowedContentTypes: [.pdf]) { picked in
                guard case .success(let url) = picked else { return }
                reading = true
                Task {
                    let pages = await Task.detached(priority: .userInitiated) { PdfPages.pictures(of: url) }.value
                    if let pages {
                        read(pages, pdf: true)
                    } else {
                        reading = false
                        model.alertMessage = "Couldn't open that PDF. If it needs a password, take a photo of the page instead."
                    }
                }
            }
        )
        .sheet(item: $result) { found in
            ScanReviewSheet(scanned: found.scanned, forNewJob: forNewJob) { result = nil }
        }
    }

    private func read(_ image: UIImage) {
        read([image], pdf: false)
    }

    /// Reads each picture in turn and stops at the first one with anything on it. A photo is one
    /// picture. A PDF is its first page, then its second only when the first gave nothing.
    private func read(_ images: [UIImage], pdf: Bool) {
        reading = true
        Task {
            do {
                var scanned = ScannedCustomer()
                var sawText = false
                for image in images {
                    let lines = try await TextReader.lines(in: image)
                    if !lines.isEmpty { sawText = true }
                    scanned = CustomerScan.parse(lines)
                    if !scanned.isEmpty { break }
                }
                reading = false
                let source = pdf ? "PDF" : "photo"
                if !sawText {
                    model.notice = pdf
                        ? "No text was read from that PDF. Take a photo of the page instead."
                        : "No text was read from that photo. Try again with the page flat and well lit."
                } else if forNewJob && scanned.workOrder.isEmpty {
                    model.notice = pdf
                        ? "Couldn't find the serial or VIN number in that PDF. Check that it is the work order, or type the number."
                        : "Couldn't find the serial or VIN number in that \(source). Get the top of the page in the photo, or type the number."
                } else if !forNewJob && !scanned.hasCustomer {
                    model.notice = pdf
                        ? "Couldn't find the customer info in that PDF. Check that it is the work order, or take a photo of the page."
                        : "Couldn't find the customer info in that \(source). Get the customer section of the work order in the photo."
                } else {
                    result = ScanResult(scanned: scanned)
                }
            } catch {
                reading = false
                model.alertMessage = pdf
                    ? "Couldn't read that PDF. Take a photo of the page instead."
                    : ScanError.unreadable.localizedDescription
            }
        }
    }
}

private struct ScanReviewSheet: View {
    @EnvironmentObject private var model: AppModel
    let scanned: ScannedCustomer
    let forNewJob: Bool
    let close: () -> Void

    private var otherJob: Bool {
        let open = model.draft.workOrder.trimmingCharacters(in: .whitespacesAndNewlines)
        return !forNewJob && !scanned.workOrder.isEmpty && !open.isEmpty
            && scanned.workOrder.caseInsensitiveCompare(open) != .orderedSame
    }

    private var replaces: Bool {
        let draft = model.draft
        return [draft.customerName, draft.customerAddress, draft.cityState, draft.customerPhone]
            .contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    private var footnote: String {
        if forNewJob && !scanned.hasCustomer {
            return "The customer info wasn't in the photo. You can scan or type it on the job page."
        }
        if forNewJob {
            return "The number comes from the serial or VIN number on the page. If that job is already on this phone, it opens and only its empty boxes are filled."
        }
        return replaces
            ? "This replaces what is already in those boxes. You can still edit them after."
            : "You can still edit the boxes after."
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(forNewJob ? "Work order found" : "Customer info found")
                    .font(InterFont.body(20, weight: .bold, relative: .title3))
                if forNewJob {
                    Text("Job number: \(scanned.workOrder)").font(InterFont.body(18, weight: .semibold, relative: .headline))
                }
                if otherJob {
                    Text("This paper is for job \(scanned.workOrder), but the job open now is \(model.draft.workOrder).")
                        .foregroundStyle(FieldColor.rust)
                }
                if !scanned.name.isEmpty { Text("Name: \(scanned.name)") }
                if !scanned.address.isEmpty { Text("Address: \(scanned.address)") }
                if !scanned.cityState.isEmpty { Text("City and state: \(scanned.cityState)") }
                if !scanned.phone.isEmpty { Text("Home phone: \(scanned.phone)") }
                MutedText(text: footnote)
                FieldButton(title: forNewJob ? "Start job" : "Fill boxes") {
                    close()
                    if forNewJob {
                        model.startJob(scanned.workOrder, scanned: scanned)
                    } else {
                        model.applyScanned(scanned)
                    }
                }
                FieldButton(title: "Cancel", prominent: false, action: close)
            }
            .padding(20)
        }
        .presentationDetents([.medium, .large])
    }
}

extension AppModel {
    /// Copies what the scan found into the customer boxes. A blank the scan left empty is not
    /// copied, so it never wipes out something already typed.
    func applyScanned(_ scanned: ScannedCustomer) {
        updateDraft { draft in
            if !scanned.name.isEmpty { draft.customerName = scanned.name }
            if !scanned.address.isEmpty { draft.customerAddress = scanned.address }
            if !scanned.cityState.isEmpty { draft.cityState = scanned.cityState }
            if !scanned.phone.isEmpty { draft.customerPhone = PhoneNumbers.filterTyped(scanned.phone) }
        }
        notice = "Customer boxes filled."
    }
}

// MARK: - Checking an address before Navigate

/// Looks the typed address up and checks the answer is in the typed town, so a maps app can't
/// be sent to the same street name somewhere else.
enum AddressCheck {
    enum Verdict {
        /// Found in the right town with the house number. Navigate to these coordinates.
        case exact(Double, Double)
        /// The street is in the right town, but the map doesn't have the house number.
        case street(Double, Double)
        case unconfirmed
        /// Neither lookup could be reached. The maps app gets the typed text.
        case offline
    }

    private struct Place {
        let address: String
        let lat: Double
        let lng: Double
    }

    static func check(street: String, cityState: String, full: String) async -> Verdict {
        var places: [Place] = []
        var reached = false
        if let found = await phonePlaces(full) {
            reached = true
            places += found
        }
        var best = TownCheck.best(street: street, cityState: cityState, placeAddresses: places.map(\.address))
        if best?.match != .exact {
            // A second opinion from OpenStreetMap, which often knows a rural address the phone doesn't.
            if let hits = try? await AddressLookup.nominatim(full) {
                reached = true
                places += hits.map { Place(address: $0.label, lat: $0.lat, lng: $0.lng) }
                best = TownCheck.best(street: street, cityState: cityState, placeAddresses: places.map(\.address))
            }
        }
        guard reached else { return .offline }
        guard let best, places.indices.contains(best.index) else { return .unconfirmed }
        let place = places[best.index]
        switch best.match {
        case .exact: return .exact(place.lat, place.lng)
        case .street: return .street(place.lat, place.lng)
        case .townOnly, .elsewhere: return .unconfirmed
        }
    }

    /// Nil when the phone's lookup could not be reached. An empty list means it answered "not found".
    private static func phonePlaces(_ query: String) async -> [Place]? {
        // Held here so the lookup isn't dropped before it answers.
        let geocoder = CLGeocoder()
        let marks: [CLPlacemark]? = await withCheckedContinuation { continuation in
            geocoder.geocodeAddressString(query) { marks, error in
                if let error = error as? CLError, error.code == .network {
                    continuation.resume(returning: nil)
                } else {
                    continuation.resume(returning: marks ?? [])
                }
            }
        }
        _ = geocoder
        guard let marks else { return nil }
        return marks.compactMap { mark in
            guard let spot = mark.location else { return nil }
            let streetLine = [mark.subThoroughfare, mark.thoroughfare].compactMap { $0 }.joined(separator: " ")
            let stateLine = [mark.administrativeArea, mark.postalCode].compactMap { $0 }.joined(separator: " ")
            let pieces = [streetLine, mark.locality ?? "", stateLine, mark.country ?? ""].filter { !$0.isEmpty }
            return Place(address: pieces.joined(separator: ", "), lat: spot.coordinate.latitude, lng: spot.coordinate.longitude)
        }
    }
}

/// The dialog shown when Navigate could not confirm the address in the typed town.
struct AddressDoubtSheet: View {
    @EnvironmentObject private var model: AppModel
    let doubt: AddressDoubt

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let lat = doubt.lat, let lng = doubt.lng {
                    Text("House number not found").font(InterFont.body(20, weight: .bold, relative: .title3))
                    Text("Found the street for \"\(doubt.street)\" in \(doubt.cityState), but the map doesn't have that house number.")
                    MutedText(text: "Directions will take you to that street in \(doubt.cityState). Look for the house number from there.")
                    FieldButton(title: "Go to the street") {
                        go(lat: lat, lng: lng, address: doubt.street)
                    }
                } else {
                    Text("Can't confirm that address").font(InterFont.body(20, weight: .bold, relative: .title3))
                    Text("Couldn't find \"\(doubt.street)\" in \(doubt.cityState). Maps could send you to a street with the same name in a different town.")
                    MutedText(text: "Check the spelling against the work order, or go to the town and look from there.")
                    FieldButton(title: "Go to \(doubt.cityState)") {
                        go(lat: nil, lng: nil, address: doubt.cityState)
                    }
                }
                FieldButton(title: "Cancel", prominent: false) { model.addressDoubt = nil }
            }
            .padding(20)
        }
        .presentationDetents([.medium])
    }

    /// Closes this sheet first. The "which maps app" choice can't open while it is still closing.
    private func go(lat: Double?, lng: Double?, address: String) {
        let app = model
        app.addressDoubt = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            app.openDirections(lat: lat, lng: lng, address: address)
        }
    }
}

// MARK: - Fill the service summary from a sheet

/// Fills the service summary from a photo or a PDF of a summary sheet. The text is read on the
/// phone. What is found never replaces a box that is already filled in.
struct SummaryScanButton: View {
    @EnvironmentObject private var model: AppModel
    @State private var choosing = false
    @State private var showCamera = false
    @State private var showPicker = false
    @State private var picked: PhotosPickerItem?
    @State private var showPdfPicker = false
    @State private var reading = false

    var body: some View {
        FieldButton(title: reading ? "Reading…" : "Fill from a photo or PDF", prominent: false, enabled: model.busy == nil && !reading) {
            choosing = true
        }
        .confirmationDialog("Fill from a photo or PDF", isPresented: $choosing, titleVisibility: .visible) {
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button("Take photo") { showCamera = true }
            }
            Button("Choose photo") { showPicker = true }
            Button("Choose PDF") { showPdfPicker = true }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Use a photo or PDF of a work order summary sheet. The app reads the rooms with their measured, design, and cooling numbers, and the written sections. Boxes you already filled in are kept. Smudged or handwritten parts may be missed, so check the form afterwards.")
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker(mode: .photo) { image in
                read([image], pdf: false)
            } onVideo: { _ in }
            .ignoresSafeArea()
        }
        .photosPicker(isPresented: $showPicker, selection: $picked, matching: .images)
        .onChange(of: picked) { item in
            guard let item else { return }
            picked = nil
            reading = true
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    read([image], pdf: false)
                } else {
                    reading = false
                    model.alertMessage = "That photo could not be read."
                }
            }
        }
        // On its own background view so it never clashes with another file picker on the page.
        .background(
            Color.clear.fileImporter(isPresented: $showPdfPicker, allowedContentTypes: [.pdf]) { picked in
                guard case .success(let url) = picked else { return }
                reading = true
                Task {
                    let pages = await Task.detached(priority: .userInitiated) { PdfPages.pictures(of: url, limit: 4) }.value
                    if let pages {
                        read(pages, pdf: true)
                    } else {
                        reading = false
                        model.alertMessage = "Couldn't open that PDF. If it needs a password, take a photo of the page instead."
                    }
                }
            }
        )
    }

    /// Reads every picture top to bottom and treats the lot as one sheet.
    private func read(_ images: [UIImage], pdf: Bool) {
        reading = true
        Task {
            do {
                var rows: [String] = []
                for image in images {
                    rows += CustomerScan.rows(try await TextReader.lines(in: image))
                }
                reading = false
                let found = SummaryScan.parse(rows)
                if rows.isEmpty {
                    model.notice = "No text was read from that. Try a flat, well-lit photo."
                } else if found.isEmpty {
                    model.notice = "That doesn't look like a summary sheet. Nothing was filled in."
                } else {
                    model.applyScannedSummary(found)
                }
            } catch {
                reading = false
                model.alertMessage = pdf
                    ? "Couldn't read that PDF. Take a photo of the page instead."
                    : ScanError.unreadable.localizedDescription
            }
        }
    }
}
