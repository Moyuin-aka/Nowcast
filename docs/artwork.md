# Optional book and music artwork

Artwork is an opt-in receiver extension. Receivers must deploy support before a
client enables it. Unsupported uploads fail back to text-only presence.

`activity.image` is allowed only for `kind: "reading", source: "Kindle"`.
`music.image` belongs to the independent music channel. Both are optional strings
of the form `/api/presence-artwork/<64 lowercase hexadecimal characters>.jpg`.
They are same-origin content references, not arbitrary URLs, file paths or data
URLs. An absent image means no cover. Artwork changes do not restart activity
timing or change the Mac-first activity selection rule.

## Upload

For a presence endpoint ending in `/presence`, the artwork endpoint is its sibling
`/presence-artwork`. Send `POST`, `Content-Type: image/jpeg`, the same explicitly
configured `x-now-playing-secret`, and a JPEG body of at most 131,072 bytes.
The client downsizes to a maximum dimension of 384 pixels and removes metadata.
Receivers must independently authenticate, bound the streaming request body,
decode and re-encode images, strip metadata, and enforce pixel and storage limits.

Success is `200` with `{"image":"/api/presence-artwork/<hash>.jpg"}`. Clients cache
successful uploads rather than including image bytes in every heartbeat. Failure
must not suppress the activity/music text. Redirects must not receive credentials.

## Public access and lifecycle

Store images privately. Public image GET must verify that fresh current presence
references the exact image, in either the activity or music channel. Unreferenced,
paused or expired images return 404. Use `Cache-Control: no-store`, JPEG content
type and `X-Content-Type-Options: nosniff`; retain an icon fallback on load errors.
Garbage-collect unreferenced cached objects rather than building a cover history.

The Kindle adapter only extracts an embedded e-book cover, never a screenshot or
arbitrary page. Missing covers (including unsupported document formats) retain
text-only status. Its local relay authenticates cover uploads independently of
public website access, and binds cover bytes to status using a SHA-256 digest.
Host implementations, credentials, image files and deployment details stay out
of the Nowcast repository.
