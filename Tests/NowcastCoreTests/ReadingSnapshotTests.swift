import XCTest
@testable import NowcastCore

final class ReadingSnapshotTests: XCTestCase {
  private func sample(_ overrides: [String: Any] = [:]) throws -> ReadingSnapshot {
    let fields: [String: Any] = ["version": 1, "state": "reading", "title": "Example book", "source": "Kindle", "observedAt": 1000]
    return try JSONDecoder().decode(ReadingSnapshot.self, from: JSONSerialization.data(
      withJSONObject: fields.merging(overrides, uniquingKeysWith: { _, new in new })))
  }
  func testFreshTitleAndExpiry() throws {
    let s = try sample()
    XCTAssertEqual(s.activity(now: Date(timeIntervalSince1970: 1030))?.kind, "reading")
    XCTAssertNotNil(s.activity(now: Date(timeIntervalSince1970: 1090)))
    XCTAssertNil(s.activity(now: Date(timeIntervalSince1970: 1091)))
    XCTAssertNil(s.activity(now: Date(timeIntervalSince1970: 989)))
  }
  func testRejectInvalidMetadataAndIdle() throws {
    for bad: [String: Any] in [["state": "idle"], ["state": "unknown"], ["version": 2],
      ["source": "other"], ["title": "\nprivate"], ["title": " "], ["title": String(repeating: "书", count: 101)]] {
      XCTAssertNil(try sample(bad).activity(now: Date(timeIntervalSince1970: 1010)))
    }
  }

  func testMacPriorityFallbackAndReturnWithDebounce() throws {
    let reading = try XCTUnwrap(sample().activity(now: Date(timeIntervalSince1970: 1000)))
    let mac = Activity(kind: "coding", title: "写代码", source: "VS Code")
    var selection = ActivityStabilizer()
    func time(_ seconds: Double) -> Date { Date(timeIntervalSince1970: 1000 + seconds) }
    XCTAssertNil(selection.update(macActivity: mac, readingActivity: reading, now: time(0)))
    XCTAssertEqual(selection.update(macActivity: mac, readingActivity: reading, now: time(3))?.source, "VS Code")
    // A brief visit to an unmapped app must not immediately replace Mac activity.
    XCTAssertEqual(selection.update(macActivity: nil, readingActivity: reading, now: time(4))?.source, "VS Code")
    XCTAssertEqual(selection.update(macActivity: mac, readingActivity: reading, now: time(5))?.source, "VS Code")
    _ = selection.update(macActivity: nil, readingActivity: reading, now: time(6))
    XCTAssertEqual(selection.update(macActivity: nil, readingActivity: reading, now: time(21))?.source, "Kindle")
    _ = selection.update(macActivity: mac, readingActivity: reading, now: time(22))
    XCTAssertEqual(selection.update(macActivity: mac, readingActivity: reading, now: time(37))?.source, "VS Code")
    // Expiring the fallback must not clear an established Mac activity.
    XCTAssertEqual(selection.update(macActivity: mac, readingActivity: nil, now: time(100))?.source, "VS Code")
  }

  func testExpiredReadingClearsWithoutWaitingForDebounce() throws {
    let reading = try sample().activity(now: Date(timeIntervalSince1970: 1000))
    var selection = ActivityStabilizer()
    _ = selection.update(macActivity: nil, readingActivity: reading, now: Date(timeIntervalSince1970: 1000))
    XCTAssertNotNil(selection.update(macActivity: nil, readingActivity: reading, now: Date(timeIntervalSince1970: 1003)))
    XCTAssertNil(selection.update(macActivity: nil, readingActivity: nil, now: Date(timeIntervalSince1970: 1091)))
  }
}
