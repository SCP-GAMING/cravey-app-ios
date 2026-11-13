import XCTest
@testable import CraveyCore

final class JobListAndPlaceTests: XCTestCase {
    private let children = [
        FolderEntry(name: "job.json", isDir: false, modified: 1_000),
        FolderEntry(name: "Photos", isDir: true, modified: 2_000),
        FolderEntry(name: "Videos", isDir: true, modified: 1_500),
    ]

    func testStampIsTheSameForTheSameFilesInAnyOrder() {
        XCTAssertEqual(
            JobListCache.stamp(folderModified: 900, children: children, archive: []),
            JobListCache.stamp(folderModified: 900, children: children.reversed(), archive: [])
        )
    }

    func testStampChangesWhenAFileIsSavedAddedOrRemoved() {
        let base = JobListCache.stamp(folderModified: 900, children: children, archive: [])
        XCTAssertNotNil(base)
        var saved = children
        saved[0] = FolderEntry(name: "job.json", isDir: false, modified: 1_001)
        XCTAssertNotEqual(base, JobListCache.stamp(folderModified: 900, children: saved, archive: []))
        var photoAdded = children
        photoAdded[1] = FolderEntry(name: "Photos", isDir: true, modified: 2_500)
        XCTAssertNotEqual(base, JobListCache.stamp(folderModified: 900, children: photoAdded, archive: []))
        XCTAssertNotEqual(base, JobListCache.stamp(folderModified: 900, children: Array(children.dropLast()), archive: []))
        XCTAssertNotEqual(base, JobListCache.stamp(folderModified: 901, children: children, archive: []))
        let review = [FolderEntry(name: "/review.json", isDir: false, modified: 10)]
        XCTAssertNotEqual(base, JobListCache.stamp(folderModified: 900, children: children, archive: review))
    }

    func testStampIgnoresTemporaryAndHiddenFiles() {
        let noisy = children + [
            FolderEntry(name: "job.json.tmp", isDir: false, modified: 9_999),
            FolderEntry(name: ".DS_Store", isDir: false, modified: nil),
        ]
        XCTAssertEqual(
            JobListCache.stamp(folderModified: 900, children: children, archive: []),
            JobListCache.stamp(folderModified: 900, children: noisy, archive: [])
        )
    }

    func testStampIsNotTrustedWhenAChangeTimeIsMissing() {
        XCTAssertNil(JobListCache.stamp(folderModified: nil, children: children, archive: []))
        XCTAssertNil(JobListCache.stamp(folderModified: 0, children: children, archive: []))
        let missing = children + [FolderEntry(name: "PDFs", isDir: true, modified: nil)]
        XCTAssertNil(JobListCache.stamp(folderModified: 900, children: missing, archive: []))
    }

    func testJobsPageShowsTheFiveNewestAndHoldsTheRestBack() {
        let jobs = Array(1...12)
        let split = JobListCache.split(jobs, collapse: true)
        XCTAssertEqual(split.recent, [1, 2, 3, 4, 5])
        XCTAssertEqual(split.older, Array(6...12))
    }

    func testSearchAndShortListsShowEverything() {
        let jobs = Array(1...12)
        XCTAssertEqual(JobListCache.split(jobs, collapse: false).recent, jobs)
        XCTAssertTrue(JobListCache.split(jobs, collapse: false).older.isEmpty)
        XCTAssertEqual(JobListCache.split([1, 2, 3, 4, 5], collapse: true).recent, [1, 2, 3, 4, 5])
        XCTAssertTrue(JobListCache.split([1, 2, 3, 4, 5], collapse: true).older.isEmpty)
    }

    func testAJobFolderStampHoldsStillThenChangesWithTheJob() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("stamp-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let job = root.appendingPathComponent("72123", isDirectory: true)
        let photos = job.appendingPathComponent("Photos", isDirectory: true)
        try FileManager.default.createDirectory(at: photos, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: job.appendingPathComponent("job.json"))
        let store = JobStore(root: root)

        let first = store.jobStamp(job)
        XCTAssertNotNil(first)
        XCTAssertEqual(first, store.jobStamp(job))

        // A new photo moves the Photos folder's change time on.
        let later = Date().addingTimeInterval(120)
        try Data([1, 2, 3]).write(to: photos.appendingPathComponent("a.jpg"))
        try FileManager.default.setAttributes([.modificationDate: later], ofItemAtPath: photos.path)
        let second = store.jobStamp(job)
        XCTAssertNotEqual(first, second)

        // An import review saved in place still changes the stamp.
        let imported = job.appendingPathComponent("Imported", isDirectory: true)
        try FileManager.default.createDirectory(at: imported, withIntermediateDirectories: true)
        let review = imported.appendingPathComponent("review.json")
        try Data("{}".utf8).write(to: review)
        let third = store.jobStamp(job)
        XCTAssertNotEqual(second, third)
        try FileManager.default.setAttributes([.modificationDate: later.addingTimeInterval(60)], ofItemAtPath: review.path)
        XCTAssertNotEqual(third, store.jobStamp(job))
    }

    func testNavigateOpensThePlaceAndNeverStartsDriving() {
        let address = "321 A Juniper Lane, Claxton, GA"
        let links = [
            appleMapsURL(lat: nil, lng: nil, address: address),
            appleMapsURL(lat: 32.1612, lng: -81.904, address: address),
            googleMapsAppURL(lat: nil, lng: nil, address: address),
            googleMapsAppURL(lat: 32.1612, lng: -81.904, address: address),
            wazeURL(lat: nil, lng: nil, address: address),
            wazeURL(lat: 32.1612, lng: -81.904, address: address),
        ].compactMap { $0?.absoluteString }
        XCTAssertEqual(links.count, 6)
        for link in links {
            XCTAssertFalse(link.contains("daddr"), link)
            XCTAssertFalse(link.contains("dirflg"), link)
            XCTAssertFalse(link.contains("directionsmode"), link)
            XCTAssertFalse(link.contains("navigate=yes"), link)
        }
    }

    func testPlaceLinksCarryTheAddressOrThePin() {
        XCTAssertEqual(
            appleMapsURL(lat: nil, lng: nil, address: " 123 Main St, Douglas, GA ")?.absoluteString,
            "https://maps.apple.com/?q=123%20Main%20St,%20Douglas,%20GA"
        )
        XCTAssertEqual(
            appleMapsURL(lat: 31.5, lng: -82.85, address: "123 Main St")?.absoluteString,
            "https://maps.apple.com/?ll=31.500000,-82.850000&q=123%20Main%20St"
        )
        XCTAssertEqual(
            appleMapsURL(lat: 31.5, lng: -82.85, address: "")?.absoluteString,
            "https://maps.apple.com/?ll=31.500000,-82.850000&q=31.500000,-82.850000"
        )
        XCTAssertEqual(
            googleMapsAppURL(lat: nil, lng: nil, address: "Smith & Sons, 4 Oak Rd")?.absoluteString,
            "comgooglemaps://?q=Smith%20%26%20Sons,%204%20Oak%20Rd"
        )
        XCTAssertEqual(
            googleMapsAppURL(lat: 31.5, lng: -82.85, address: "x")?.absoluteString,
            "comgooglemaps://?q=31.500000,-82.850000&center=31.500000,-82.850000"
        )
        XCTAssertEqual(wazeURL(lat: 31.5, lng: -82.85, address: "x")?.absoluteString, "waze://?ll=31.500000,-82.850000")
        XCTAssertNil(appleMapsURL(lat: nil, lng: nil, address: "  "))
        XCTAssertNil(googleMapsAppURL(lat: nil, lng: nil, address: ""))
        XCTAssertNil(wazeURL(lat: nil, lng: nil, address: ""))
    }
}

final class FooterDateTests: XCTestCase {
    func testTheFooterCarriesTheBuildDay() {
        XCTAssertEqual(companyFooter(revised: "11/12/2026"), "Cravey Contractors LLC- Revised on 11/12/2026")
    }

    func testTheBuildDayIsShownInGeorgiaTime() {
        // 02:30 UTC on the 13th is still the evening of the 12th in Georgia.
        var parts = DateComponents()
        parts.timeZone = TimeZone(identifier: "UTC")
        parts.year = 2026; parts.month = 11; parts.day = 13; parts.hour = 2; parts.minute = 30
        let built = Calendar(identifier: .gregorian).date(from: parts)!
        XCTAssertEqual(revisedDateText(built), "11/12/2026")
    }
}
