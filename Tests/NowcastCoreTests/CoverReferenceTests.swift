import XCTest
@testable import NowcastCore

final class CoverReferenceTests: XCTestCase {
  func testOnlyContentAddressedSameOriginCoversAreAccepted() {
    let good = "/api/presence-artwork/" + String(repeating: "a", count: 64) + ".jpg"
    XCTAssertTrue(CoverReference.isValid(good))
    for value in ["https://example.com" + good, good + "?token=x", good + "\n", good.replacingOccurrences(of: ".jpg", with: ".svg"), good.replacingOccurrences(of: "aaaa", with: "../a")] {
      XCTAssertFalse(CoverReference.isValid(value))
    }
  }
  func testLateCoverAndOptOutDoNotRestartActivityTimer() {
    var s = ActivityStabilizer()
    var reading = Activity(kind: "reading", title: "Example book", source: "Kindle")
    let start = Date(timeIntervalSince1970: 1000)
    _ = s.update(reading, now: start)
    let initial = s.update(reading, now: start.addingTimeInterval(3))
    reading.image = "/api/presence-artwork/" + String(repeating: "a", count: 64) + ".jpg"
    let illustrated = s.update(reading, now: start.addingTimeInterval(4))
    XCTAssertEqual(illustrated?.image, reading.image)
    XCTAssertEqual(illustrated?.startedAt, initial?.startedAt)
    reading.image = nil
    let optedOut = s.update(reading, now: start.addingTimeInterval(5))
    XCTAssertNil(optedOut?.image)
    XCTAssertEqual(optedOut?.startedAt, initial?.startedAt)
  }
  func testImageDownloadDoesNotExtendPendingActivityDebounce() {
    var s = ActivityStabilizer()
    let start = Date(timeIntervalSince1970: 1000)
    let mac = Activity(kind: "coding", title: "写代码", source: "VS Code")
    _ = s.update(mac, now: start)
    _ = s.update(mac, now: start.addingTimeInterval(3))
    var reading = Activity(kind: "reading", title: "Example book", source: "Kindle")
    _ = s.update(reading, now: start.addingTimeInterval(4))
    reading.image = "/api/presence-artwork/" + String(repeating: "a", count: 64) + ".jpg"
    XCTAssertEqual(s.update(reading, now: start.addingTimeInterval(10))?.source, "VS Code")
    XCTAssertEqual(s.update(reading, now: start.addingTimeInterval(19))?.source, "Kindle")
  }
}
