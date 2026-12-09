import AppKit
import NowcastCore

struct Sample {
  var activity: Activity?
  var music: Music?
  var warning: String?
}

/// Scripts run off the UI thread, with a deadline. Never logs URLs or titles.
actor Collector {
  static let browsers: [String: String] = [
    "com.apple.Safari": "Safari",
    "com.google.Chrome": "Chrome",
    "com.microsoft.edgemac": "Edge",
    "company.thebrowser.Browser": "Arc",
    "com.brave.Browser": "Brave",
  ]
  private let runScript: (String) -> String?
  private let foregroundBundleID: () -> String?

  init(runScript: @escaping (String) -> String? = Collector.script,
    foregroundBundleID: @escaping () -> String? = { NSWorkspace.shared.frontmostApplication?.bundleIdentifier }) {
    self.runScript = runScript; self.foregroundBundleID = foregroundBundleID
  }

  private static func script(_ source: String) -> String? {
    let process = Process()
    let output = Pipe()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    process.arguments = ["-l", "JavaScript", "-e", source]
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    do { try process.run() } catch { return nil }
    let deadline = Date().addingTimeInterval(4)
    while process.isRunning && Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
    if process.isRunning { process.terminate(); return nil }
    guard process.terminationStatus == 0 else { return nil }
    let data = output.fileHandleForReading.readDataToEndOfFile()
    return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  /// The page is checked twice: before executing JS, and inside the page after navigation.
  /// Only the active tab is inspected. No document.title, history or tab URL leaves this script;
  /// the separately opted-in public CDN cover is the only permitted image URL.
  static func browserScript(bundleID: String, shareVideoTitle: Bool, shareVideoCover: Bool = false) -> String {
    guard browsers[bundleID] != nil else { return "JSON.stringify({host:null});" }
    let safari = bundleID == "com.apple.Safari"
    let page = #"""
      (() => {
        if (location.protocol !== 'https:' || !/^(www\.)?bilibili\.com$/.test(location.hostname) ||
            !/^\/video\/BV[0-9A-Za-z]{10}\/?$/.test(location.pathname) || document.visibilityState !== 'visible') return null;
        const video = document.querySelector('.bpx-player-video-wrap video, .bilibili-player-video video, video.bilibili-player-video');
        if (!video || video.paused || video.ended || video.seeking || video.readyState < 3 || !(video.currentTime > 0)) return null;
        const heading = document.querySelector('h1.video-title, h1.video-title-special');
        const title = heading ? String(heading.textContent || '').trim().slice(0, 200) : '';
        if (!title) return null;
        const result = {host:location.hostname, path:location.pathname, playing:true, title:title};
        if (__COVER__) {
          const meta = document.querySelector('meta[property="og:image"]');
          const image = meta ? meta.getAttribute('content') : null;
          if (typeof image === 'string' && image.length <= 512 && !/\s/.test(image) &&
              /^(?:https:)?\/\/i[012]\.hdslb\.com\/bfs\/archive\/[A-Za-z0-9_-]+\.(?:jpg|jpeg|png|webp)(?:@[A-Za-z0-9_]+)?$/.test(image)) result.image = image;
        }
        return result;
      })()
      """#.replacingOccurrences(of: "__COVER__", with: shareVideoCover ? "true" : "false")
    // JSON string encoding keeps page JS separate from the JXA source.
    let encodedPage = String(data: try! JSONEncoder().encode("JSON.stringify(" + page + ")"), encoding: .utf8)!
    let execute = safari ? "app.doJavaScript(\(encodedPage), {in: tab})" : "tab.execute({javascript: \(encodedPage)})"
    let video = shareVideoTitle && ["com.apple.Safari", "com.google.Chrome"].contains(bundleID) ? """
      if (/^https:\\/\\/(www\\.)?bilibili\\.com\\/video\\/BV[0-9A-Za-z]{10}\\/?(?:[?#].*)?$/.test(raw || '')) {
        try { result.video = JSON.parse(\(execute)); }
        catch (_) { result.videoUnavailable = true; }
      }
      """ : ""
    return """
      const app = Application('\(bundleID)');
      let result = {host: null};
      if (app.running() && app.windows.length > 0) {
        const tab = app.windows[0].\(safari ? "currentTab()" : "activeTab()");
        const raw = tab.url();
        const match = new RegExp('^https?://([^/:?#]+)', 'i').exec(raw || '');
        if (match && match[1].indexOf('@') === -1) result.host = match[1].toLowerCase().slice(0, 253);
        \(video)
      }
      JSON.stringify(result);
      """
  }

  func sample(
    bundleID: String,
    config: Configuration,
    musicRunning: Bool,
    readActivity: Bool,
    readMusic: Bool
  ) -> Sample {
    var warning: String?
    var host: String?
    var videoActivity: Activity?
    let browser = Self.browsers[bundleID] != nil
    if readActivity && browser && config.collectBrowser && foregroundBundleID() == bundleID {
      let result = runScript(Self.browserScript(bundleID: bundleID, shareVideoTitle: config.collectBilibiliTitle,
        shareVideoCover: config.collectBilibiliCover))
      if let result, let data = result.data(using: .utf8),
        let value = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
        host = value["host"] as? String
        if config.collectBilibiliTitle, ["com.apple.Safari", "com.google.Chrome"].contains(bundleID),
          foregroundBundleID() == bundleID,
          let video = value["video"] as? [String: Any],
          let videoData = try? JSONSerialization.data(withJSONObject: video),
          let playback = try? JSONDecoder().decode(BilibiliPlayback.self, from: videoData),
          playback.host == host {
          videoActivity = playback.activity(configuration: config)
        }
        if value["videoUnavailable"] as? Bool == true {
          warning = "B站播放读取不可用：请启用浏览器 Allow JavaScript from Apple Events（见设置帮助）；当前仅显示网站分类。"
        }
      } else { warning = "浏览器读取失败：请检查系统设置 → 隐私与安全性 → 自动化。" }
    }
    let activity = readActivity
      ? (videoActivity ?? config.activity(bundleID: bundleID, browserHost: host, isBrowser: browser))
      : nil
    var music: Music?
    if readMusic && config.collectMusic && musicRunning {
      let result = runScript("""
        const app = Application('com.apple.Music');
        let result = null;
        if (app.running() && app.playerState() === 'playing') {
          const t = app.currentTrack();
          result = {title: String(t.name() || '').slice(0, 200),
            artist: String(t.artist() || '').slice(0, 200), album: String(t.album() || '').slice(0, 200)};
        }
        JSON.stringify(result);
        """)
      if let result, let data = result.data(using: .utf8) {
        if let value = try? JSONSerialization.jsonObject(with: data) as? [String: String],
          let title = value["title"], !title.isEmpty {
          music = Music(title: title, artist: value["artist"] ?? "", album: value["album"] ?? "")
        }
      } else { warning = "Music 读取失败：请检查自动化权限；暂停共享后可重新开启。" }
    }
    return Sample(activity: activity, music: music, warning: warning)
  }
}
