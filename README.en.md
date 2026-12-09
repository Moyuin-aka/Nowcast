<p align="center">
  <img src="Resources/AppIcon.png" width="128" height="128" alt="Nowcast: a green presence beacon with radiating signal arcs">
</p>

<h1 align="center">Nowcast</h1>

<p align="center"><strong>A little signal of right now.</strong><br>Bring your current Mac activity and music to your personal website.</p>

<p align="center">
  <a href="https://github.com/Moyuin-aka/Nowcast/releases/latest">Download</a> ·
  <a href="#getting-started">Getting started</a> ·
  <a href="#connect-your-website">Website integration</a> ·
  <a href="#development-and-contributing">Contributing</a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-13%2B-24292f?style=flat-square" alt="macOS 13+">
  <img src="https://img.shields.io/badge/Universal-Apple%20Silicon%20%26%20Intel-287a63?style=flat-square" alt="Apple Silicon and Intel">
  <img src="https://img.shields.io/badge/Swift-Native-F05138?style=flat-square" alt="Native Swift">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-287a63?style=flat-square" alt="MIT License"></a>
</p>

<p align="center"><a href="README.md" lang="zh-CN">简体中文</a> · <strong>English</strong></p>

Nowcast is a macOS menu bar app. It turns your foreground app, browser site, and Apple Music playback into a short description on your Mac, then sends it over HTTPS to an API you choose. Your website reads the latest state without rebuilding whenever your activity changes.

Here is an example of what your website could display. The receiver controls the presentation:

```text
● Writing · Obsidian
  For 23 minutes
  ♫ Example song — Example artist
```

## What right now can look like

The bundled activity labels are currently in Chinese. These are their English meanings; you can change the wording in your rules.

| Activity on your Mac | Default description (translated) |
| --- | --- |
| VS Code | Coding |
| Terminal, iTerm2, Ghostty, Warp, Cursor | Vibe Coding |
| Obsidian | Writing |
| Configured sites such as GitHub, Bilibili, and Xiaohongshu | Browsing the named site |
| Configured apps or sites such as Claude and ChatGPT | Chatting with AI |
| Apple Music in the background | Track, artist, and album, alongside foreground activity |

- **At home in the menu bar**: preview your status, pause sharing, and optionally launch at login.
- **In-app updates**: choose **检查更新…** (Check for Updates) from the menu bar or settings window to verify, install, and relaunch.
- **In your own words**: edit app and domain rules. Unknown apps produce no activity; unknown sites use a generic browsing label.
- **Built for everyday switching**: a 3-second delay for starting or clearing activity, a 15-second confirmation before switching activities, and a 60-second heartbeat. Brief detours preserve the original start time. After a connection loss, only the latest state is retained, with no historical replay.
- **For your own website**: a small JSON protocol that works with different frameworks, databases, and hosting providers.

## Getting started

1. Download the universal DMG from [Releases](https://github.com/Moyuin-aka/Nowcast/releases/latest), for Apple Silicon and Intel.
2. Open the DMG, drag **Nowcast** to **Applications**, and launch it. Open **状态与设置…** (Status & Settings) from the menu bar.
3. Sharing is paused on first launch. Enter your API endpoint and write secret, click **保存设置** (Save Settings), then **开始共享** (Start Sharing). Leave the endpoint empty to preview locally first.
4. Allow macOS Automation access when prompted to read your browser or Music, if you want those features. Launch at login is opt-in.

For later versions, choose **检查更新…** (Check for Updates) from the menu bar or settings window to install directly. Nowcast does not check for updates in the background by default.

The app's interface is currently in Chinese; the labels below help you find each setting.

| Setting | What to enter or enable |
| --- | --- |
| API 地址 — API endpoint | An HTTPS endpoint implementing the Nowcast protocol, such as `https://example.com/api/presence` |
| 写入密钥 — Write secret | The shared secret configured on your receiver. Stored in macOS Keychain; leaving it blank when saving keeps the existing secret |
| 识别浏览器中的网站 — Identify browser sites | Generate activity descriptions using domain rules |
| 共享正在播放的 B站视频标题（Safari / Chrome） — Share playing Bilibili title | Off by default; requires explicit consent and browser JavaScript Apple Events permission |
| 共享 B站视频公开封面 — Share public Bilibili cover | Independently off by default, including for existing title-only users; also requires title sharing. Publishes an allowlisted public cover URL for visitors to see |
| 显示后台 Apple Music — Share Apple Music | Include the currently playing track |

Pause sharing before changing your connection settings or rules. Your website needs a receiver implementation; entering its homepage URL alone will not connect it.

### If macOS blocks the first launch

Current releases are ad-hoc signed, without Apple Developer ID signing or notarization. If macOS cannot verify the developer, confirm you downloaded the app from this repository and moved it to Applications, then open **Terminal** and run:

```sh
xattr -dr com.apple.quarantine /Applications/Nowcast.app
open /Applications/Nowcast.app
```

This removes the download quarantine flag from Nowcast itself and launches the app. It does not disable Gatekeeper globally. You may need to repeat this after downloading a new version.

## You choose what becomes public

Apps and domains are matched locally. Only activity descriptions from your rules, information about the playing track, explicitly opted-in playing Bilibili video titles, and separately opted-in public Bilibili covers are uploaded. The protocol excludes raw tab/page URLs, other page titles, window titles, document contents, terminal commands, and browsing history. The sole image-URL exception is an HTTPS `i0/i1/i2.hdslb.com/bfs/archive/` public cover from page `og:image`, with no credentials, port, query or fragment and a 512-byte cap. Cover sharing requires both `collectBilibiliTitle` and `collectBilibiliCover`; missing cover consent defaults to false. The write secret is not stored in the JSON configuration file.

When you pause sharing or your Mac sleeps, the client attempts to send an empty state. Receivers should use a **180-second expiry** so old activity disappears even if the connection drops. Nowcast is designed for one user's current presence on a single Mac.

Site identification supports Safari, Chrome, Edge, Arc, and Brave. Firefox does not yet support tab-level identification; permissions and compatibility depend on the browser version. Recognizing a site does not mean a video is playing. Music comes only from the local Music.app; album artwork, playback progress, and iPhone playback are not currently supported.

Optional Bilibili playback recognition is limited to the active tab of foreground Safari / Chrome and HTTPS `/video/BV…` pages on `bilibili.com` or `www.bilibili.com`. With explicit consent, it shows `正在看 · <title>` only for a ready, unpaused, non-ended, non-seeking player. Loss of playback evidence removes the title on the next browser sample (about every 3 seconds), without the ordinary 15-second activity hold. No extension is needed; JavaScript from Apple Events must be enabled manually. See [playback permissions, limitations, and local verification](docs/bilibili-playback.md).

## Connect your website

```mermaid
flowchart LR
    A[Foreground app / Browser] --> C[Nowcast · Local rules]
    B[Apple Music] --> C
    C -->|HTTPS POST · Write secret| D[Your website API]
    D --> E[Latest state · 180-second expiry]
    E --> F[Website status card]
```

The receiver provides an authenticated write endpoint and lets your page read unexpired state. Here is a synthetic request example:

```http
POST /api/presence
Content-Type: application/json
x-now-playing-secret: <your-secret>
```

```json
{
  "version": 1,
  "activity": {
    "kind": "writing",
    "title": "Writing",
    "source": "Obsidian",
    "startedAt": "2026-09-15T10:00:00Z"
  },
  "music": null,
  "observedAt": "2026-09-15T10:23:00Z"
}
```

`activity` and `music` are independent channels and must both appear in every request. Setting both to `null` clears the state. `startedAt` preserves the activity's start time; `observedAt` identifies the current sample. The client treats any `2xx` response as success.

Receivers must authenticate writes, validate an allowlisted schema, reject stale and out-of-order requests, calculate expiry from server receipt time, and keep the write secret out of browser code. See [Protocol v1](docs/protocol-v1.md) and the [receiver contract](docs/integrations.md) for the full requirements. Receiver implementations and deployment configuration belong in their respective website repositories.

## Customize your rules

Pause sharing, click **编辑规则** (Edit Rules), edit `~/Library/Application Support/Nowcast/config.json`, save it, and click **重新载入** (Reload). For example, add or update this entry inside the existing `apps` object:

```json
"md.obsidian": { "kind": "writing", "title": "Organizing ideas", "source": "Obsidian" }
```

`apps` matches application bundle IDs. `domains` matches a domain and its subdomains, with more specific domains taking priority. Preserve the other fields and rules in your file, and edit only the entries you need.

Supported `kind` values are `coding`, `vibe`, `writing`, `ai`, `browsing`, `reading`, `video`, `game`, and `other`. These categories are available for custom mappings; they do not imply automatic detection of every kind of content.

## Development and contributing

Use macOS with a full Xcode toolchain. Nowcast is built with Swift, AppKit, and SwiftUI; in-app updates use Sparkle 2, and the remaining runtime has no third-party dependencies.

```sh
git clone https://github.com/Moyuin-aka/Nowcast.git
cd Nowcast
swift test
bash scripts/package.sh native
open dist/Nowcast.app
```

Build a universal package for Apple Silicon and Intel:

```sh
bash scripts/package.sh universal
```

The app, DMG, and SHA-256 checksum file are written to `dist/`. Use the packaged `.app` to verify system permissions and launch-at-login behavior; `swift run` does not represent the distributed app.

| Path | Purpose |
| --- | --- |
| `Sources/Nowcast/` | Menu bar, settings, collection, storage, and uploads |
| `Sources/NowcastCore/` | Protocol, rules, and debounce logic |
| `Tests/NowcastCoreTests/` | Core behavior tests |
| `Resources/`, `scripts/` | Icon, app metadata, and packaging tools |
| `docs/` | Protocol, integration, and release documentation |

Issues and PRs are welcome. Read the [repository guidelines](AGENTS.md) and [development notes](DEVELOPMENT.md) (in Chinese) before making changes. Validate with synthetic data and report your test results. `VERSION` is the single version source; a matching `vX.Y.Z` tag triggers a DMG build and GitHub Release. Signing is optional; see the [release guide](docs/releasing.md).

## License

[MIT](LICENSE) © Nowcast contributors
