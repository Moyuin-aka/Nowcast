import Foundation
import Testing
@testable import NowcastCore

@Test func activityImageIsOptionalAndRemainsProtocolV1() throws {
  let image = "https://i2.hdslb.com/bfs/archive/cover.jpg@1200w_630h"
  let activity = try JSONDecoder().decode(Activity.self, from: JSONSerialization.data(withJSONObject: [
    "kind": "video", "title": "正在看 · 示例", "source": "B站", "image": image
  ]))
  let payload = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(Presence(activity: activity, music: nil))) as? [String: Any])
  #expect(payload["version"] as? Int == 1)
  #expect((payload["activity"] as? [String: Any])?["image"] as? String == image)
  let plain = Activity(kind: "browsing", title: "浏览网页", source: "浏览器")
  let fields = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(plain)) as? [String: Any])
  #expect(fields["image"] == nil)
  #expect(try JSONDecoder().decode(Activity.self, from: JSONEncoder().encode(plain)) == plain)
}

@Test func coverConsentIsIndependentAndMigratesDisabled() throws {
  var titleOnly = Configuration(); titleOnly.collectBilibiliTitle = true
  var fields = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(titleOnly)) as? [String: Any])
  fields.removeValue(forKey: "collectBilibiliCover")
  let migrated = try JSONDecoder().decode(Configuration.self, from: JSONSerialization.data(withJSONObject: fields))
  let encoded = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(migrated)) as? [String: Any])
  #expect(encoded["collectBilibiliCover"] as? Bool == false)
  #expect(migrated.collectBilibiliTitle)
  fields["collectBilibiliCover"] = true
  fields["collectBilibiliTitle"] = false
  let independent = try JSONDecoder().decode(Configuration.self, from: JSONSerialization.data(withJSONObject: fields))
  let saved = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(independent)) as? [String: Any])
  #expect(saved["collectBilibiliCover"] as? Bool == true)
  #expect(!independent.collectBilibiliTitle)
}

@Test func playbackPublishesOnlyAllowlistedCoverWithBothConsents() throws {
  var config = Configuration(); config.collectBilibiliTitle = true; config.collectBilibiliCover = true
  func activity(_ image: String, playing: Bool = true, configuration: Configuration? = nil) throws -> Activity? {
    let evidence = try JSONDecoder().decode(BilibiliPlayback.self, from: JSONSerialization.data(withJSONObject: [
      "host": "www.bilibili.com", "path": "/video/BV1xx411c7mD/", "playing": playing,
      "title": " 示例视频 ", "image": image
    ]))
    return evidence.activity(configuration: configuration ?? config)
  }
  for host in ["i0.hdslb.com", "i1.hdslb.com", "i2.hdslb.com"] {
    for ext in ["jpg", "jpeg", "png", "webp"] {
      for suffix in ["", "@1200w_630h"] {
        let cover = "https://\(host)/bfs/archive/a_B-9.\(ext)\(suffix)"
        #expect(try activity(cover)?.image == cover)
      }
    }
    for prefix in ["https://", "//"] {
      let cover = "\(host)/bfs/archive/abcdef123.jpg@1200w_630h"
      #expect(try activity(prefix + cover)?.image == "https://" + cover)
    }
  }
  let prefix = "https://i2.hdslb.com/bfs/archive/"
  let boundary = prefix + String(repeating: "a", count: 512 - prefix.utf8.count - ".jpg".utf8.count) + ".jpg"
  #expect(boundary.utf8.count == 512)
  #expect(try activity(boundary)?.image == boundary)
  #expect(try activity(String(boundary.dropFirst("https:".count)))?.image == boundary)
  #expect(try activity(boundary.replacingOccurrences(of: ".jpg", with: "a.jpg"))?.image == nil)
  #expect(try activity(String(boundary.dropFirst("https:".count)).replacingOccurrences(of: ".jpg", with: "a.jpg"))?.image == nil)
  let valid = "https://i2.hdslb.com/bfs/archive/cover.jpg"
  #expect(try activity(valid, playing: false) == nil)
  var off = config; off.collectBilibiliCover = false
  #expect(try activity(valid, configuration: off)?.image == nil)
  off = config; off.collectBilibiliTitle = false
  #expect(try activity(valid, configuration: off) == nil)
  off = config; off.collectBrowser = false
  #expect(try activity(valid, configuration: off) == nil)
  let encoded = try JSONEncoder().encode(try #require(try activity(valid)))
  let fields = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
  #expect(Set(fields.keys) == ["kind", "title", "source", "image"])
  #expect(fields["title"] as? String == "正在看 · 示例视频")
  #expect(!String(decoding: encoded, as: UTF8.self).contains("BV1xx411c7mD"))
  for invalid in [
    "http://i2.hdslb.com/bfs/archive/cover.jpg", "https://evil.test/bfs/archive/cover.jpg",
    "https://i3.hdslb.com/bfs/archive/cover.jpg", "https://i2.hdslb.com.evil.test/bfs/archive/cover.jpg",
    "https://evil.i2.hdslb.com/bfs/archive/cover.jpg", "https://i2.hdslb.com./bfs/archive/cover.jpg",
    "https://user@i2.hdslb.com/bfs/archive/cover.jpg", "https://i2.hdslb.com:443/bfs/archive/cover.jpg",
    valid + "?tracking=secret", valid + "#secret", valid + "?", valid + "#",
    "https://i2.hdslb.com/bfs/face/cover.jpg", "https://i2.hdslb.com/bfs/archive/",
    "https://i2.hdslb.com/bfs/archive/../tracker.jpg", "https://i2.hdslb.com/bfs/archive/%2e%2e/tracker.jpg",
    "https://i2.hdslb.com/bfs/archive/tracker", "https://i2.hdslb.com/bfs/archive/pixel.gif",
    "https://i2.hdslb.com/bfs/archive/cover.jpg/extra", "https://i2.hdslb.com/bfs/archive/a%3Ftracking.jpg",
    "https://i2.hdslb.com/bfs/archive/" + String(repeating: "a", count: 512) + ".jpg",
    " " + valid, valid + "\n", "data:image/png;base64,abc", "javascript:alert(1)", ""
  ] {
    let rejected = try #require(try activity(invalid))
    #expect(rejected.image == nil, "Rejected cover: \(invalid)")
    #expect(rejected.title == "正在看 · 示例视频")
  }
}

@Test func playingBilibiliTitleIsBoundedAndExplicitlyAllowed() throws {
  var c = Configuration(); c.collectBilibiliTitle = true
  let video = BilibiliPlayback(host: "www.bilibili.com", path: "/video/BV1xx411c7mD/", playing: true, title: "  测试\n 视频\u{202E}  ")
  #expect(video.activity(configuration: c) == Activity(kind: "video", title: "正在看 · 测试 视频", source: "B站"))
  var off = c; off.collectBilibiliTitle = false
  #expect(video.activity(configuration: off) == nil)
  off = c; off.collectBrowser = false
  #expect(video.activity(configuration: off) == nil)
  for host in ["evilbilibili.com", "bilibili.com.evil.test", "live.bilibili.com"] {
    #expect(BilibiliPlayback(host: host, path: video.path, playing: true, title: "private").activity(configuration: c) == nil)
  }
  for path in ["/", "/bangumi/play/ep1", "/video/av123", "/video/BVshort", "/video/BV1xx411c7mD/extra"] {
    #expect(BilibiliPlayback(host: video.host, path: path, playing: true, title: "private").activity(configuration: c) == nil)
  }
  #expect(BilibiliPlayback(host: video.host, path: video.path, playing: false, title: "private").activity(configuration: c) == nil)
  #expect(BilibiliPlayback(host: video.host, path: video.path, playing: true, title: " \n ").activity(configuration: c) == nil)
  let long = BilibiliPlayback(host: video.host, path: video.path, playing: true, title: String(repeating: "😀", count: 200))
  let a = try #require(long.activity(configuration: c))
  #expect(a.title.utf16.count <= 120)
  let payload = try JSONEncoder().encode(Presence(activity: a, music: nil))
  let fields = try #require(JSONSerialization.jsonObject(with: payload) as? [String: Any])
  #expect(fields["version"] as? Int == 1)
  #expect(Set((fields["activity"] as? [String: Any] ?? [:]).keys) == ["kind", "title", "source"])
  #expect(!String(decoding: payload, as: UTF8.self).contains("BV1xx411c7mD"))
}

@Test func videoEvidenceDoesNotSurvivePauseBackgroundOrTitleChange() {
  var s = ActivityStabilizer()
  let t = Date(timeIntervalSince1970: 1000)
  let video = Activity(kind: "video", title: "正在看 · 测试", source: "B站")
  let browsing = Activity(kind: "browsing", title: "逛 B站", source: "B站")
  _ = s.update(video, now: t)
  #expect(s.update(video, now: t.addingTimeInterval(3))?.kind == "video")
  #expect(s.update(browsing, now: t.addingTimeInterval(4))?.kind == "browsing")
  #expect(s.update(video, now: t.addingTimeInterval(5))?.kind == "browsing")
  #expect(s.update(video, now: t.addingTimeInterval(8))?.kind == "video")
  #expect(s.update(nil, now: t.addingTimeInterval(9)) == nil)
}

@Test func coverProbeRequiresExplicitConsentAndReportsPresenceOnly() throws {
  let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
  let probe = try String(contentsOf: root.appendingPathComponent("scripts/probe-bilibili.sh"), encoding: .utf8)
  #expect(probe.contains("--allow-video-cover"))
  #expect(probe.contains("config.collectBilibiliCover"))
  #expect(probe.contains("video cover present:"))
  #expect(!probe.contains("print(sample.activity"))
}

@Test func coverIsRemovedOnNextPauseBackgroundOrConsentRevocationSample() throws {
  var config = Configuration(); config.collectBilibiliTitle = true; config.collectBilibiliCover = true
  let data = Data(#"{"host":"www.bilibili.com","path":"/video/BV1xx411c7mD/","playing":true,"title":"Example","image":"https://i2.hdslb.com/bfs/archive/cover.jpg"}"#.utf8)
  let video = try #require(try JSONDecoder().decode(BilibiliPlayback.self, from: data).activity(configuration: config))
  #expect(video.image != nil)
  let time = Date(timeIntervalSince1970: 1000)
  for next in [nil, Activity(kind: "browsing", title: "逛 B站", source: "B站"),
    Activity(kind: "coding", title: "写代码", source: "VS Code"),
    Activity(kind: video.kind, title: video.title, source: video.source)] as [Activity?] {
    var stabilizer = ActivityStabilizer()
    _ = stabilizer.update(video, now: time)
    #expect(stabilizer.update(video, now: time.addingTimeInterval(3))?.image == video.image)
    #expect(stabilizer.update(next, now: time.addingTimeInterval(4))?.image == nil)
  }
}

@Test func settingsExposeSeparatePublicCoverConsent() throws {
  let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
  let ui = try String(contentsOf: root.appendingPathComponent("Sources/Nowcast/App.swift"), encoding: .utf8)
  #expect(ui.contains("@State private var bilibiliCover = false"))
  #expect(ui.contains("Toggle(\"共享 B站视频公开封面\", isOn: $bilibiliCover)"))
  #expect(ui.contains(".disabled(!browser || !bilibiliTitle)"))
  #expect(ui.contains("独立选择，默认关闭"))
  #expect(ui.contains("公开封面地址"))
  #expect(ui.contains("bilibiliCover: bilibiliCover"))
  #expect(ui.components(separatedBy: "bilibiliCover = model.config.collectBilibiliCover").count == 3)
  let monitor = try String(contentsOf: root.appendingPathComponent("Sources/Nowcast/Monitor.swift"), encoding: .utf8)
  #expect(monitor.contains("bilibiliCover: Bool"))
  #expect(monitor.contains("next.collectBilibiliCover = bilibiliCover"))
  let info = try String(contentsOf: root.appendingPathComponent("Resources/Info.plist"), encoding: .utf8)
  #expect(info.contains("独立开启后的公开封面地址"))
}

@Test func settingsExposeConsentPermissionHelpAndDoNotPreserveForegroundVideo() throws {
  let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
  let ui = try String(contentsOf: root.appendingPathComponent("Sources/Nowcast/App.swift"), encoding: .utf8)
  #expect(ui.contains("Toggle(\"共享正在播放的 B站视频标题（Safari / Chrome）\", isOn: $bilibiliTitle)"))
  #expect(ui.contains("bilibiliTitle: bilibiliTitle"))
  #expect(ui.contains("bilibiliTitle = model.config.collectBilibiliTitle"))
  #expect(ui.contains("Allow JavaScript from Apple Events"))
  #expect(ui.contains("默认关闭"))
  let info = try String(contentsOf: root.appendingPathComponent("Resources/Info.plist"), encoding: .utf8)
  #expect(info.contains("明确开启后的 B站视频标题"))
  let monitor = try String(contentsOf: root.appendingPathComponent("Sources/Nowcast/Monitor.swift"), encoding: .utf8)
  #expect(monitor.contains("warning = sample.warning"))
  #expect(monitor.contains("next.collectBilibiliTitle = bilibiliTitle"))
  #expect(monitor.contains("bundleID != Bundle.main.bundleIdentifier || activity?.kind == \"video\""))
}

@Test func videoTitleSharingIsOptInAndLegacyConfigLoads() throws {
  #expect(!Configuration().collectBilibiliTitle)
  let old = try JSONEncoder().encode(Configuration())
  var fields = try #require(JSONSerialization.jsonObject(with: old) as? [String: Any])
  fields.removeValue(forKey: "collectBilibiliTitle")
  let loaded = try JSONDecoder().decode(Configuration.self, from: JSONSerialization.data(withJSONObject: fields))
  #expect(!loaded.collectBilibiliTitle)
  var enabled = loaded; enabled.collectBilibiliTitle = true
  #expect(try JSONDecoder().decode(Configuration.self, from: JSONEncoder().encode(enabled)).collectBilibiliTitle)
}
