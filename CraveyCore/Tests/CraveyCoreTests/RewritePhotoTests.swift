import XCTest
@testable import CraveyCore

final class RewritePhotoTests: XCTestCase {
    func testAddRemoveAndPrint() {
        let items = [RewriteItem(id: "a", part: "Floor", reason: "Soft spot"), RewriteItem(id: "b")]
        let (added, left) = addRewritePhotos(items, id: "a", names: ["1.jpg", "2.jpg", "1.jpg"])
        XCTAssertEqual(added[0].photos, ["1.jpg", "2.jpg"])
        XCTAssertEqual(left, 0)
        let (full, over) = addRewritePhotos(added, id: "a", names: (3...9).map { "\($0).jpg" })
        XCTAssertEqual(full[0].photos.count, rewritePhotoLimit)
        XCTAssertEqual(over, 3)
        XCTAssertEqual(removeRewritePhotos(added, names: ["1.jpg"])[0].photos, ["2.jpg"])
        let printed = rewritePrintPhotos(added)
        XCTAssertEqual(printed.map(\.tag), ["ITEM 1", "ITEM 1"])
        XCTAssertEqual(printed.first?.caption, "Floor \u{2014} Soft spot")
    }

    func testOldRewriteStillOpens() throws {
        let item = try JSONDecoder().decode(RewriteItem.self, from: Data(#"{"id":"a","part":"x"}"#.utf8))
        XCTAssertEqual(item.photos, [])
    }
}
