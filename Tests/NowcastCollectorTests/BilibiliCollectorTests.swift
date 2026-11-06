import Foundation
import JavaScriptCore
import Testing
@testable import NowcastCore
#if !LOCAL_COLLECTOR
@testable import Nowcast
#endif

private func browserFixture(bundleID: String, share: Bool = true, cover: Bool = false, url: String = "https://www.bilibili.com/video/BV1xx411c7mD/?token=private", state: String = "", executeFails: Bool = false, script: String? = nil) throws -> [String: Any] {
  let context = try #require(JSContext())
  let encodedURL = String(data: try JSONEncoder().encode(url), encoding: .utf8)!
  context.evaluateScript("""
    var reads = 0, executions = 0, coverReads = 0;
    var coverURL = '//i2.hdslb.com/bfs/archive/abcdef.jpg@1200w_630h';
    var location = {protocol:'https:', hostname:'www.bilibili.com', pathname:'/video/BV1xx411c7mD/'};
    var video = {paused:false, ended:false, seeking:false, readyState:4, currentTime:12};
    var document = {visibilityState:'visible', querySelector:function(s) {
      if (s === 'meta[property="og:image"]') { coverReads++; return {getAttribute:function(k){return k === 'content' ? coverURL : null;}}; }
      if (s.indexOf('video') >= 0 && s.indexOf('h1') < 0) return video;
      reads++; return {textContent:'测试视频'};
    }};
    Object.defineProperty(document, 'title', {get:function(){throw Error('private document title read');}});
    Object.defineProperty(location, 'href', {get:function(){throw Error('raw URL read');}});
    Object.defineProperty(this, 'history', {get:function(){throw Error('history read');}});
    \(state)
    var tab = {url:function(){return \(encodedURL);}, execute:function(o){executions++; \(executeFails ? "throw Error('permission denied');" : "return eval(o.javascript);")}};
    var win = {currentTab:function(){return tab;}, activeTab:function(){return tab;}};
    var mockApp = {running:function(){return true;}, windows:[win], doJavaScript:function(s,o){executions++; \(executeFails ? "throw Error('permission denied');" : "return eval(s);")}};
    function Application(id){return mockApp;}
    """)
  let source = script ?? Collector.browserScript(bundleID: bundleID, shareVideoTitle: share, shareVideoCover: cover)
  let result = context.evaluateScript(source)?.toString() ?? ""
  #expect(context.exception == nil)
  var value = try #require(JSONSerialization.jsonObject(with: Data(result.utf8)) as? [String: Any])
  value["titleReads"] = context.objectForKeyedSubscript("reads")?.toInt32()
  value["executions"] = context.objectForKeyedSubscript("executions")?.toInt32()
  value["coverReads"] = context.objectForKeyedSubscript("coverReads")?.toInt32()
  return value
}

@Test func browserCoverReadsRequireSeparateConsentAndPlayingEvidence() throws {
  for browser in ["com.apple.Safari", "com.google.Chrome"] {
    let on = try browserFixture(bundleID: browser, cover: true)
    #expect((on["video"] as? [String: Any])?["image"] as? String == "//i2.hdslb.com/bfs/archive/abcdef.jpg@1200w_630h")
    #expect(on["coverReads"] as? Int32 == 1)
    let titleOnly = try browserFixture(bundleID: browser)
    #expect(titleOnly["coverReads"] as? Int32 == 0)
    #expect((titleOnly["video"] as? [String: Any])?["image"] == nil)
    for state in ["video.paused=true;", "document.visibilityState='hidden';", "location.pathname='/';"] {
      let inactive = try browserFixture(bundleID: browser, cover: true, state: state)
      #expect(inactive["coverReads"] as? Int32 == 0)
    }
    let noTitleConsent = try browserFixture(bundleID: browser, share: false, cover: true)
    #expect(noTitleConsent["executions"] as? Int32 == 0)
    #expect(noTitleConsent["coverReads"] as? Int32 == 0)
    for state in ["coverURL=null;", "coverURL='https://evil.test/tracker?private';", "coverURL='x'.repeat(513);", "var query=document.querySelector; document.querySelector=function(s){return s.indexOf('meta')===0 ? null : query(s);};"] {
      let invalid = try browserFixture(bundleID: browser, cover: true, state: state)
      #expect((invalid["video"] as? [String: Any])?["title"] as? String == "测试视频")
      #expect((invalid["video"] as? [String: Any])?["image"] == nil)
    }
    #expect(!String(describing: on).contains("token=private"))
  }
}

@Test func browserScriptsOnlyReadPlayingVideoTitleOnAllowedPage() throws {
  for browser in ["com.apple.Safari", "com.google.Chrome"] {
    let allowed = try browserFixture(bundleID: browser)
    #expect((allowed["video"] as? [String: Any])?["title"] as? String == "测试视频")
    #expect(allowed["executions"] as? Int32 == 1)
    #expect(!String(describing: allowed).contains("token"))
    for url in ["https://evilbilibili.com/video/BV1xx411c7mD", "https://www.bilibili.com/", "https://www.bilibili.com/bangumi/play/ep1", "https://www.bilibili.com/video/BVshort", "https://user@www.bilibili.com/video/BV1xx411c7mD"] {
      let result = try browserFixture(bundleID: browser, url: url)
      #expect(result["executions"] as? Int32 == 0)
      #expect(result["titleReads"] as? Int32 == 0)
    }
    for state in ["video.paused=true;", "video.ended=true;", "video.readyState=2;", "video.seeking=true;", "video.currentTime=0;", "document.visibilityState='hidden';", "location.hostname='evil.test';", "location.pathname='/';", "video=null;"] {
      let result = try browserFixture(bundleID: browser, state: state)
      #expect(result["titleReads"] as? Int32 == 0)
      #expect(result["video"] is NSNull || result["video"] == nil)
    }
    let off = try browserFixture(bundleID: browser, share: false)
    #expect(off["executions"] as? Int32 == 0)
    let denied = try browserFixture(bundleID: browser, executeFails: true)
    #expect(denied["host"] as? String == "www.bilibili.com")
    #expect(denied["videoUnavailable"] as? Bool == true)
  }
}

@Test func collectorForwardsCoverConsentAndValidatesEvidence() async throws {
  var config = Configuration(); config.collectBilibiliTitle = true; config.collectBilibiliCover = true
  for browser in ["com.apple.Safari", "com.google.Chrome"] {
    let collector = Collector(runScript: { source in
      guard let fields = try? browserFixture(bundleID: browser, script: source),
        let data = try? JSONSerialization.data(withJSONObject: fields) else { return nil }
      return String(decoding: data, as: UTF8.self)
    }, foregroundBundleID: { browser })
    let on = await collector.sample(bundleID: browser, config: config, musicRunning: false, readActivity: true, readMusic: false)
    #expect(on.activity?.image == "https://i2.hdslb.com/bfs/archive/abcdef.jpg@1200w_630h")
    var off = config; off.collectBilibiliCover = false
    let titleOnly = await collector.sample(bundleID: browser, config: off, musicRunning: false, readActivity: true, readMusic: false)
    #expect(titleOnly.activity?.image == nil)
    #expect(titleOnly.activity?.title == "正在看 · 测试视频")
    off = config; off.collectBilibiliTitle = false
    let noTitle = await collector.sample(bundleID: browser, config: off, musicRunning: false, readActivity: true, readMusic: false)
    #expect(noTitle.activity?.kind == "browsing")
    #expect(noTitle.activity?.image == nil)
  }
}

@Test func actualCollectorPipelineUsesOptInAndGracefullyFallsBack() async throws {
  var config = Configuration(); config.collectBilibiliTitle = true
  let collector = Collector(runScript: { _ in
    #"{"host":"www.bilibili.com","video":{"host":"www.bilibili.com","path":"/video/BV1xx411c7mD/","playing":true,"title":"测试视频"}}"#
  }, foregroundBundleID: { "com.apple.Safari" })
  let playing = await collector.sample(bundleID: "com.apple.Safari", config: config, musicRunning: false, readActivity: true, readMusic: false)
  #expect(playing.activity?.title == "正在看 · 测试视频")
  config.collectBilibiliTitle = false
  let off = await collector.sample(bundleID: "com.apple.Safari", config: config, musicRunning: false, readActivity: true, readMusic: false)
  #expect(off.activity?.kind == "browsing")
  let denied = Collector(runScript: { _ in #"{"host":"www.bilibili.com","videoUnavailable":true}"# }, foregroundBundleID: { "com.apple.Safari" })
  config.collectBilibiliTitle = true
  let fallback = await denied.sample(bundleID: "com.apple.Safari", config: config, musicRunning: false, readActivity: true, readMusic: false)
  #expect(fallback.activity?.title == "逛 B站")
  #expect(fallback.warning?.contains("Apple Events") == true)
  let background = Collector(runScript: { _ in nil }, foregroundBundleID: { "com.apple.Terminal" })
  let stale = await background.sample(bundleID: "com.apple.Safari", config: config, musicRunning: false, readActivity: true, readMusic: false)
  #expect(stale.activity?.kind == "browsing")
}
