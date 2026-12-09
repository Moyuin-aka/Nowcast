# KOReader reading-state prototype

This is a development preview. It produces a local snapshot and optionally sends
it to a separately deployed HTTPS relay. The macOS client can consume a local
copy written by an external bridge; the relay and bridge deployments stay outside
this repository. No credentials or host-specific configuration belong here.

Copy `nowcast.koplugin` into KOReader's `plugins` directory, restart KOReader
through its menu, and open a book. It writes the latest snapshot atomically to
`/tmp/nowcast-reading.json`, with these fields only:

```json
{"version":1,"state":"reading","title":"Example book","source":"Kindle","observedAt":1234567890}
```

`state` is `reading` or `idle`. An idle snapshot has an empty title. The time is
Unix seconds. This is a local adapter format, **not** presence protocol v1.
The title comes from KOReader's display metadata; inspect it before enabling
future sharing, since metadata may contain a filename when a book has no title.
No paths are explicitly collected, and no contents, annotations or history are
stored. Titles longer than 100 Unicode code points or 400 UTF-8 bytes, and titles
containing ASCII control characters, are rejected.

While a book is open and the reader is awake, a UI timer refreshes the snapshot
every 30 seconds. Closing, suspending or exiting writes idle and cancels the
timer. No Wi-Fi enablement or wake lock is used. With transport configured, a
separate worker polls the local snapshot every two seconds without blocking the
reader UI, and stops after the snapshot has been stale for 120 seconds. Opening
a book or resuming starts the worker if needed. This power behavior still needs
long-duration testing; no battery-life guarantee is made.
This indicates an open book, not proof that someone is actively reading.
KOReader standby can delay the timer; consumers must fail closed when stale.

Consumers must expire a snapshot after 90 seconds, reject future/invalid times,
and never refresh its freshness simply because the same file was fetched again.
An eventual network adapter must also use receipt-time expiry and reject replay.
Book titles must be explicitly enabled for sharing, and must not enter logs.

## Optional HTTPS transport

Explicitly provision a private `settings/nowcast/curl.conf` with the HTTPS relay
URL, a Kindle-only write credential, `Content-Type: application/json`, and a
trusted CA file. Set `connect-timeout = 3`, `max-time = 5`, `silent`, `fail`, and
`noproxy = "*"`. Restrict configuration files to mode 600. Never use `insecure`,
redirect following, or a URL containing credentials. Configure a stable DNS name,
not a device IP. Removing `curl.conf` disables successful future uploads; stop
the worker as well when uninstalling.

`sender.lua` only uploads fresh snapshots, keeps the latest state rather than a
queue, and retries at most once every five seconds. The relay must authenticate
separate read/write roles, validate the exact schema, reject stale/replayed
observations, retain only the latest snapshot, and expire it within 90 seconds.
An explicit idle event is best-effort during suspend; expiry is the fallback.

For optional covers, also provision `settings/nowcast/share-covers` and a separate
`cover-curl.conf` using the relay's authenticated cover endpoint and JPEG content
type. Embedded reflowable e-book covers are resized to at most 384 pixels and
131,072 bytes. PDF pages and screenshots are never used as a fallback. Snapshots
may add `coverHash` (SHA-256); cover bytes are sent separately only on change. The
relay must verify this digest and serve bytes only for the current fresh reading
snapshot. The Mac bridge verifies the hash again before writing `kindle-cover.jpg`
beside its snapshot. No cover bytes belong in status JSON sent to the website.

## Mac input

An external bridge writes the received snapshot atomically to
`~/Library/Application Support/Nowcast/kindle-reading.json` (mode 600), preserving
the original `observedAt`. Delete the file on bridge failures or an empty relay
response. Never replace its timestamp with the current poll time.

In Nowcast, enable “分享 Kindle 正在阅读的书名” and start sharing. The option is off
by default. Mac activity takes priority; a fresh reading snapshot fills the
activity channel only when Mac collection has no reportable activity. A generic
browser activity still counts as reportable. Music remains independent. Idle,
invalid or stale input removes the Kindle activity.
The global pause and Mac sleep/session-lock behavior still apply. The switch
controls publication by Nowcast, not the separately configured private transport.

## Validation

On a Kindle with KOReader, from the KOReader directory:

```sh
./luajit /path/to/test.lua plugins/nowcast.koplugin/main.lua
```

The test substitutes UI scheduling and file I/O, so it does not modify the live
snapshot. It covers open, metadata change, suspend/resume, close, missing title,
and the exact allowed fields. Real UI lifecycle and power behavior still need
interactive verification. Syntax and this test passed on KOReader v2026.03.

To remove: exit KOReader, stop the process identified by `/tmp/nowcast-sender.pid`
after checking it is this sender, remove only `plugins/nowcast.koplugin`,
`settings/nowcast`, and `/tmp/nowcast-*.json`, then start KOReader again. Remove the
external bridge and relay separately using their host-local deployment records.

## DHCP-independent addressing

- Direct: use DNS-SD/mDNS to discover a paired service and re-resolve on failure.
  A `.local` hostname requires mDNS support on the resolving device; ordinary
  DNS support alone is insufficient. Same-link multicast must be allowed.
- Homelab: use a stable local DNS name for a relay, resolved afresh on reconnect.
  DHCP-to-DNS updates or a DHCP reservation for the relay keep that name valid.
  Both clients connect outward, so neither client needs a fixed IP.

Discovery does not establish trust. A network implementation needs pairing and
authenticated transport, bounded messages, expiry and pause controls. Actual
hostnames, addresses, credentials and relay deployments stay outside this repo.
An installation-time SSH address is not a product discovery mechanism.
Receiver implementations stay outside this repository.
