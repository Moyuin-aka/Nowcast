import Foundation

/// Local adapter input, not the public presence protocol. Only book titles are allowed.
public struct ReadingSnapshot: Decodable {
  public let version: Int
  public let state: String
  public let title: String
  public let source: String
  public let observedAt: Int
  public let coverHash: String?

  public func activity(now: Date = Date()) -> Activity? {
    let age = now.timeIntervalSince1970 - Double(observedAt)
    guard version == 1, source == "Kindle", state == "reading",
      age >= -10, age <= 90,
      !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      title.count <= 100,
      !title.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
    else { return nil }
    return Activity(kind: "reading", title: "我在看书：《\(title)》", source: "Kindle")
  }
}

extension ActivityStabilizer {
  /// Mac activity wins; Kindle fills an otherwise empty activity channel.
  /// Expired Kindle data must not linger through a normal activity transition.
  public mutating func update(macActivity: Activity?, readingActivity: Activity?, now: Date = Date()) -> Activity? {
    if current?.source == "Kindle" && readingActivity == nil { clear() }
    return update(macActivity ?? readingActivity, now: now)
  }
}
