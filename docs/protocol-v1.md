# Nowcast presence protocol v1

Nowcast publishes a current snapshot to a receiver chosen by the user. The protocol is intentionally small so a personal site can implement it with any framework or storage provider.

## Request

```http
POST /api/presence
Content-Type: application/json
x-now-playing-secret: <receiver-specific secret>
```

```json
{
  "version": 1,
  "activity": {
    "kind": "writing",
    "title": "Writing",
    "source": "Notes",
    "startedAt": "2026-09-15T10:00:00Z"
  },
  "music": {
    "state": "playing",
    "title": "Example song",
    "artist": "Example artist",
    "album": "Example album"
  },
  "observedAt": "2026-09-15T10:23:00Z"
}
```

The receiver accepts any `2xx` status as success. `401` means the secret was rejected. The publisher treats every other result as a temporary failure and may retry only its newest snapshot.

## Fields

`activity` and `music` are independent channels. Either may be `null`; sending both as `null` explicitly clears the public presence. Omitted channels are invalid in v1.

`activity.kind` is one of `coding`, `vibe`, `writing`, `ai`, `browsing`, `reading`, `video`, `game`, or `other`. `title` and `source` contain locally selected labels. Explicitly opted-in foreground Bilibili playback may use `kind: "video"`, `title: "正在看 · <sanitized video title>"` (at most 120 UTF-16 code units including the prefix), and `source: "B站"`. `startedAt` is optional and remains stable while the activity continues.

`activity.image` is an optional string, **omitted when unavailable or not separately opted in**, not encoded as `null`. The client emits it only for playing Bilibili BV video with both `collectBilibiliTitle: true` and `collectBilibiliCover: true` (and browser collection enabled). Existing configurations, including title-only users, default cover sharing to false. It is the public cover from page `meta[property="og:image"]`, never a tab URL, title-derived URL or history entry. Protocol-relative covers are normalized to HTTPS. Only exact `i0.hdslb.com`, `i1.hdslb.com`, `i2.hdslb.com` hosts and `/bfs/archive/` paths are allowed, with no credentials, port, query or fragment; maximum 512 ASCII bytes after normalization. The filename must match `[A-Za-z0-9_-]+\.(jpg|jpeg|png|webp)` with an optional `@[A-Za-z0-9_]+` image-transform suffix (including `.jpg@1200w_630h`). Other paths, encoded characters, traversal and tracker endpoints are rejected, not repaired. Missing or rejected covers do not suppress the opted-in title.

This optional field is an agreed additive extension to v1. Receivers must explicitly allow and validate `activity.image` before users enable cover sharing; older strict receivers may reject payloads containing it. Receivers should accept it only for `kind: "video"`, `source: "B站"`, and enforce the same URL allowlist. No arbitrary external image URLs are permitted.

When separately enabled by the user, a Kindle reading adapter may put an explicitly
shared book title in `activity.title`, with `kind: "reading"` and `source: "Kindle"`.
This does not authorize uploading book contents, annotations or filesystem paths.

An explicitly enabled receiver may additionally support the optional
[book/music artwork extension](artwork.md). Deploy that extension on the receiver
before enabling cover sharing; the base text-only protocol is unchanged.

`music.state` is `playing`. Paused or unavailable playback is represented by `music: null`.

`observedAt` is the device's current sample time. It is not an authority for public freshness; the receiver records its own receipt time.

## Receiver requirements

A compatible receiver:

1. accepts HTTPS requests and compares the write secret without exposing it to browser code;
2. rejects unknown keys, unsupported kinds, malformed timestamps, oversized text, and unreasonable request bodies;
3. rejects observations that are already expired, substantially in the future, or older than the newest stored observation;
4. records a trusted server receipt time and stops returning live data when heartbeats expire;
5. stores only the newest snapshot by default and does not turn the protocol into an activity history without explicit user consent;
6. returns only the allowed presence fields from its public read endpoint.

A 180-second receiver TTL is the recommended default for Nowcast's 60-second publisher heartbeat. Receivers may choose another TTL, but it should tolerate brief network loss and expire well before a forgotten status becomes misleading.

## Privacy boundary

The protocol does not contain raw tab/page URLs, window titles, document contents, terminal commands, browser history, device identifiers, or credentials. The separately opted-in, allowlisted public cover URL is the sole image-URL exception. Receivers must not add private values around the payload, including in logs, analytics, query strings, or error responses.

The only optional browser-derived fields are the bounded title of an actively playing Bilibili BV video and, with additional independent consent, its public cover URL. Other page titles are not collected. Browser URL/path checks and playback evidence stay local; no BV identifier field, tab URL or watch history is uploaded. A public cover can reveal the watched content and may be fetched by the receiver or its visitors, so it requires separate informed consent. See [Bilibili playback](bilibili-playback.md).

## Compatibility

Receivers should reject unknown protocol versions. Additive implementation changes that preserve this schema remain v1. Any incompatible field or semantic change requires a new integer version and a documented migration path.
