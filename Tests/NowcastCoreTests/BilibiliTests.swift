import Foundation
import Testing
@testable import NowcastCore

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
