import Foundation
import AppKit
import ImageIO
import CryptoKit
import NowcastCore

enum Artwork {
  static func thumbnail(_ data: Data) -> Data? {
    guard data.count <= 8_000_000,
      let source = CGImageSourceCreateWithData(data as CFData, nil),
      let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      let width = props[kCGImagePropertyPixelWidth] as? Int,
      let height = props[kCGImagePropertyPixelHeight] as? Int,
      width > 0, height > 0, width <= 8192, height <= 8192,
      width * height <= 20_000_000,
      let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceThumbnailMaxPixelSize: 384,
        kCGImageSourceCreateThumbnailWithTransform: true,
      ] as CFDictionary) else { return nil }
    let bitmap = NSBitmapImageRep(cgImage: image)
    guard let jpeg = bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.75]),
      jpeg.count <= 131_072 else { return nil }
    return jpeg
  }
  static func hash(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
}

actor ArtworkUploader {
  private var cache: [String: (String, Date)] = [:]
  private var retryAfter = Date.distantPast
  private let session = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)

  func upload(_ data: Data, endpoint: String, secret: String) async -> String? {
    guard let base = Configuration.endpointURL(endpoint), base.scheme == "https", !secret.isEmpty,
      data.count <= 131_072 else { return nil }
    let key = Artwork.hash(Data((endpoint + secret).utf8)) + Artwork.hash(data)
    if let (reference, saved) = cache[key], Date().timeIntervalSince(saved) < 3600 { return reference }
    guard Date() >= retryAfter else { return nil }
    let url = base.deletingLastPathComponent().appendingPathComponent(base.lastPathComponent + "-artwork")
    var request = URLRequest(url: url)
    request.httpMethod = "POST"; request.timeoutInterval = 8
    request.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
    request.setValue(secret, forHTTPHeaderField: "x-now-playing-secret")
    request.httpBody = data
    do {
      let (body, response) = try await session.data(for: request)
      guard (response as? HTTPURLResponse)?.statusCode == 200, body.count <= 1024,
        let result = try JSONSerialization.jsonObject(with: body) as? [String: String],
        let image = result["image"], CoverReference.isValid(image) else { throw URLError(.badServerResponse) }
      if cache.count >= 12 { cache.removeAll() }
      cache[key] = (image, Date()); retryAfter = .distantPast
      return image
    } catch {
      retryAfter = Date().addingTimeInterval(30)
      return nil
    }
  }
}
