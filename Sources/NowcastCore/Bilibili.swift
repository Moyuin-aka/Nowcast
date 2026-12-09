import Foundation

/// Local-only evidence. Never encode this type into a presence or a log.
public struct BilibiliPlayback: Decodable {
  public let host: String
  public let path: String
  public let playing: Bool
  public let title: String
  public let image: String?
  public init(host: String, path: String, playing: Bool, title: String) {
    self.host = host; self.path = path; self.playing = playing; self.title = title
    self.image = nil
  }
  public func activity(configuration: Configuration) -> Activity? {
    guard configuration.collectBrowser, configuration.collectBilibiliTitle, playing,
      ["bilibili.com", "www.bilibili.com"].contains(host.lowercased()),
      path.range(of: #"^/video/BV[0-9A-Za-z]{10}/?$"#, options: .regularExpression) != nil else { return nil }
    let scalars = title.unicodeScalars.filter {
      !CharacterSet.controlCharacters.contains($0) || CharacterSet.whitespacesAndNewlines.contains($0)
    }.filter { !CharacterSet(charactersIn: "\u{200B}\u{200E}\u{200F}\u{202A}\u{202B}\u{202C}\u{202D}\u{202E}\u{2066}\u{2067}\u{2068}\u{2069}\u{FEFF}").contains($0) }
    let clean = String(String.UnicodeScalarView(scalars)).split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    guard !clean.isEmpty else { return nil }
    var label = "正在看 · "
    // Bound UTF-16 too: common JS receivers enforce String.length <= 120.
    for character in clean {
      guard label.utf16.count + String(character).utf16.count <= 120 else { break }
      label.append(character)
    }
    return Activity(kind: "video", title: label, source: "B站",
      image: configuration.collectBilibiliCover ? Self.publicCover(image) : nil)
  }

  /// Reject rather than repair anything except a protocol-relative public CDN URL.
  private static func publicCover(_ raw: String?) -> String? {
    guard let raw, raw.utf8.count <= 512 else { return nil }
    let value = raw.hasPrefix("//") ? "https:" + raw : raw
    // An anchored ASCII grammar also excludes encoded traversal, credentials, ports,
    // queries, fragments, whitespace and non-image/tracker endpoints before URL parsing.
    guard value.utf8.count <= 512,
      value.range(of: #"\Ahttps://i[012]\.hdslb\.com/bfs/archive/[A-Za-z0-9_-]+\.(?:jpg|jpeg|png|webp)(?:@[A-Za-z0-9_]+)?\z"#,
        options: .regularExpression) != nil else { return nil }
    return value
  }
}
