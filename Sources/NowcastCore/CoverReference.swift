import Foundation

/// Content-addressed, same-origin media; never arbitrary URLs or local paths.
public enum CoverReference {
  public static func validHash(_ value: String) -> Bool {
    value.count == 64 && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
  }
  public static func isValid(_ value: String) -> Bool {
    let prefix = "/api/presence-artwork/"
    guard value.hasPrefix(prefix), value.hasSuffix(".jpg") else { return false }
    return validHash(String(value.dropFirst(prefix.count).dropLast(4)))
  }
}
