import AppKit
import Combine
import ServiceManagement
import NowcastCore

@MainActor
final class Monitor: ObservableObject {
  @Published var config = Configuration()
  @Published var enabled = false
  @Published var activity: Activity?
  @Published var music: Music?
  @Published var connection = "尚未连接"
  @Published var warning: String?
  @Published var lastSuccess: Date?
  @Published var kindleEnabled = UserDefaults.standard.bool(forKey: "kindleEnabled")
  @Published var coversEnabled = UserDefaults.standard.bool(forKey: "coversEnabled")
  @Published var loginEnabled = SMAppService.mainApp.status == .enabled
  private let collector = Collector()
  private var stabilizer = ActivityStabilizer()
  private var samplingSchedule = ActivitySamplingSchedule()
  private var timer: Timer?
  private var observations: [NSObjectProtocol] = []
  private var collecting = false
  private var tickPending = false
  private var forceBrowserReadPending = false
  private var suspended = false
  private var generation = 0
  private var lastMusicRead = Date.distantPast
  private var lastQueued = Date.distantPast
  private var lastSignature = ""
  private var pending: Presence?
  private var uploading = false
  private var secret = ""
  private var lastMacActivity: Activity?
  private let artworkUploader = ArtworkUploader()
  private var readingCoverHash: String?
  private var readingCoverImage: String?
  private var currentReadingHash: String?
  private var readingCoverUploading = false
  private var musicCoverUploading = false
  private var readingCoverRetry = Date.distantPast
  private let session = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)

  init() {
    do { config = try Storage.load() } catch { warning = "配置读取失败：\(error.localizedDescription)" }
    secret = Storage.secret()
    enabled = UserDefaults.standard.bool(forKey: "sharingEnabled") && warning == nil
    let center = NSWorkspace.shared.notificationCenter
    observations.append(center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
      Task { @MainActor in self?.tick(forceBrowserRead: true) }
    })
    for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
      observations.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
        Task { @MainActor in self?.setSuspended(true) }
      })
    }
    for name in [NSWorkspace.didWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
      observations.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
        Task { @MainActor in self?.setSuspended(false) }
      })
    }
    timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
      Task { @MainActor in self?.tick() }
    }
    timer?.tolerance = 0.2
    tick()
  }

  func setSharing(_ value: Bool) {
    enabled = value; UserDefaults.standard.set(value, forKey: "sharingEnabled")
    generation += 1; stabilizer.clear(); activity = nil; music = nil; lastMacActivity = nil
    lastSignature = ""; lastMusicRead = .distantPast; samplingSchedule.reset()
    tickPending = false; forceBrowserReadPending = false
    if !value { enqueue(Presence(activity: nil, music: nil)); connection = "已暂停；正在清除公开状态" }
    else { tick() }
  }

  private func setSuspended(_ value: Bool) {
    suspended = value; generation += 1; stabilizer.clear(); activity = nil; music = nil; lastMacActivity = nil
    lastSignature = ""; lastMusicRead = .distantPast; samplingSchedule.reset()
    tickPending = false; forceBrowserReadPending = false
    if value && enabled { enqueue(Presence(activity: nil, music: nil)) }
    else { tick() }
  }

  func save(endpoint: String, newSecret: String, browser: Bool, music: Bool, bilibiliTitle: Bool, bilibiliCover: Bool) {
    // Prevent a queued old destination update from racing configuration changes.
    guard !enabled && !uploading else { warning = "请先暂停共享，等待当前请求结束后再保存。"; return }
    var next = config
    next.endpoint = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
    next.collectBrowser = browser; next.collectMusic = music
    next.collectBilibiliTitle = bilibiliTitle
    next.collectBilibiliCover = bilibiliCover
    do {
      try next.validate()
      if !newSecret.isEmpty { try Storage.saveSecret(newSecret); secret = newSecret }
      try Storage.save(next); config = next; warning = nil; connection = "配置已保存"
    } catch { warning = error.localizedDescription }
  }

  func reload() {
    guard !enabled && !uploading else { warning = "请先暂停共享，再重新载入规则。"; return }
    do { config = try Storage.load(); warning = nil; connection = "规则已载入" }
    catch { warning = error.localizedDescription }
  }

  func toggleLogin() {
    do {
      if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
      else { try SMAppService.mainApp.register() }
      loginEnabled = SMAppService.mainApp.status == .enabled
      if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    } catch { warning = "登录启动设置失败：\(error.localizedDescription)" }
  }

  func tick(forceBrowserRead: Bool = false) {
    guard enabled && !suspended else { return }
    updateActivity()
    publishIfChanged()
    if collecting {
      tickPending = true
      forceBrowserReadPending = forceBrowserReadPending || forceBrowserRead
      return
    }
    let bundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
    // Opening this menu/settings must not replace the user's actual activity.
    guard bundleID != Bundle.main.bundleIdentifier || activity?.kind == "video" else {
      if Date().timeIntervalSince(lastQueued) >= 60 { enqueue(Presence(activity: activity, music: music)) }
      return
    }
    let isBrowser = Collector.browsers[bundleID] != nil
    let readActivity = samplingSchedule.shouldReadActivity(
      isBrowser: isBrowser,
      browserCollectionEnabled: config.collectBrowser,
      forceBrowserRead: forceBrowserRead
    )
    let readMusic = config.collectMusic && Date().timeIntervalSince(lastMusicRead) >= 5
    guard readActivity || readMusic else { return }

    collecting = true
    let token = generation
    let musicRunning = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music").isEmpty == false
    Task {
      let sample = await collector.sample(
        bundleID: bundleID,
        config: config,
        musicRunning: musicRunning,
        readActivity: readActivity,
        readMusic: readMusic,
        readArtwork: coversEnabled
      )
      collecting = false
      let runPendingTick = tickPending
      let forcePendingBrowserRead = forceBrowserReadPending
      tickPending = false; forceBrowserReadPending = false
      defer {
        if runPendingTick { tick(forceBrowserRead: forcePendingBrowserRead) }
      }
      guard token == generation && enabled && !suspended else { return }
      // Discard slow browser replies after the user has switched applications.
      guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundleID else { return }
      if readActivity { lastMacActivity = sample.activity }
      updateActivity()
      if readMusic {
        var previous = music; previous?.image = nil
        var next = sample.music
        if previous == next && coversEnabled { next?.image = music?.image }
        music = next; lastMusicRead = Date()
      }
      warning = sample.warning
      publishIfChanged()
      if coversEnabled, let data = sample.musicArtwork, !musicCoverUploading {
        musicCoverUploading = true
        let image = await artworkUploader.upload(data, endpoint: config.endpoint, secret: secret)
        musicCoverUploading = false
        var current = music; current?.image = nil
        guard token == generation && enabled && !suspended && coversEnabled && current == sample.music else { return }
        music?.image = image
        publishIfChanged()
      }
    }
  }

  func setKindleSharing(_ value: Bool) {
    kindleEnabled = value
    UserDefaults.standard.set(value, forKey: "kindleEnabled")
    // Explicit opt-out clears the title immediately, without the debounce delay.
    stabilizer.clear(); activity = nil
    tick()
  }

  func setCoverSharing(_ value: Bool) {
    coversEnabled = value; UserDefaults.standard.set(value, forKey: "coversEnabled")
    generation += 1
    if !value { music?.image = nil; activity?.image = nil }
    lastMusicRead = .distantPast
    tick()
  }

  private func updateActivity() {
    var reading: Activity?
    currentReadingHash = nil
    if kindleEnabled {
      let url = Storage.directory.appendingPathComponent("kindle-reading.json")
      if let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
        let size = attributes[.size] as? NSNumber, size.intValue <= 2048,
        let data = try? Data(contentsOf: url), data.count <= 2048,
        let snapshot = try? JSONDecoder().decode(ReadingSnapshot.self, from: data) {
        reading = snapshot.activity()
        currentReadingHash = reading != nil ? snapshot.coverHash : nil
        if coversEnabled, reading != nil, let hash = snapshot.coverHash, CoverReference.validHash(hash) {
          if hash == readingCoverHash { reading?.image = readingCoverImage }
          else if lastMacActivity == nil { loadReadingCover(hash) }
        }
      }
    }
    activity = stabilizer.update(macActivity: lastMacActivity, readingActivity: reading)
  }

  private func loadReadingCover(_ hash: String) {
    guard !readingCoverUploading, Date() >= readingCoverRetry else { return }
    let url = Storage.directory.appendingPathComponent("kindle-cover.jpg")
    guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
      let size = attributes[.size] as? NSNumber, size.intValue <= 131_072,
      let data = try? Data(contentsOf: url), Artwork.hash(data) == hash,
      let jpeg = Artwork.thumbnail(data) else { return }
    readingCoverUploading = true
    let token = generation
    Task {
      let image = await artworkUploader.upload(jpeg, endpoint: config.endpoint, secret: secret)
      readingCoverUploading = false
      guard token == generation && enabled && !suspended && kindleEnabled && coversEnabled && currentReadingHash == hash else { return }
      if let image {
        readingCoverHash = hash; readingCoverImage = image
      } else { readingCoverRetry = Date().addingTimeInterval(30) }
      updateActivity(); publishIfChanged()
    }
  }

  private func publishIfChanged() {
    let payload = Presence(activity: activity, music: music)
    let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
    let signature = String(data: (try? encoder.encode(["activity": try? encoder.encode(activity), "music": try? encoder.encode(music)])) ?? Data(), encoding: .utf8) ?? ""
    if signature != lastSignature || Date().timeIntervalSince(lastQueued) >= 60 {
      lastSignature = signature; enqueue(payload)
    }
  }

  private func enqueue(_ payload: Presence) {
    pending = payload; lastQueued = Date()
    guard !uploading else { return }
    uploading = true
    Task {
      while let next = pending {
        pending = nil
        guard let url = Configuration.endpointURL(config.endpoint), !secret.isEmpty else {
          connection = "本地预览 · 请设置 API 地址和密钥"; break
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"; request.timeoutInterval = 10
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(secret, forHTTPHeaderField: "x-now-playing-secret")
        request.httpBody = try? JSONEncoder().encode(next)
        do {
          let (_, response) = try await session.data(for: request)
          let status = (response as? HTTPURLResponse)?.statusCode ?? 0
          guard (200..<300).contains(status) else {
            connection = status == 401 ? "密钥不匹配（401）" : "上报失败（HTTP \(status)）"
            lastSignature = ""; break
          }
          lastSuccess = Date(); connection = enabled ? "已同步" : "已暂停 · 公开状态已清除"
        } catch {
          connection = "网络未连接 · 将自动重试"; lastSignature = ""; break
        }
      }
      uploading = false
      // Keep the newest pending update only; never replay a historical queue.
      if let latest = pending { pending = nil; enqueue(latest) }
    }
  }

  func clearBeforeQuit() async {
    setSharing(false)
    let deadline = Date().addingTimeInterval(2)
    while uploading && Date() < deadline { try? await Task.sleep(nanoseconds: 100_000_000) }
  }
}
