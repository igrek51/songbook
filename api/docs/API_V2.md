# Songbook API v2

Status: implemented and used by Songbook v2 (Flutter Web, Android, Linux).

This is the canonical API contract for the unified `songbook-api`, replacing the legacy split backend services and unversioned API.

## 1. Conventions

- Base URL: `https://songbook.igrek.dev/api/v2`.
- Request and response bodies: JSON, UTF-8.
- Catalog and account IDs: UUID strings, for example `5b0f8f1e-5e3a-4c3b-9d2a-1f0e6b7c8d90`.
- Share IDs: 10-character base62 strings, for example `a1b2c3d4e5`.
- Timestamps: ISO 8601 UTC strings, for example `2026-11-06T12:34:56Z`.
- Pagination: opaque `cursor` plus `limit`. Never construct a cursor manually.
- Optional song fields live in a `metadata` JSON object. Clients must ignore unknown keys.
- Catalog sync cursor: `revision`, a monotonically increasing integer.

Error body:

```json
{
  "error": "Human readable message",
  "type": "EntityNotFound",
  "code": "not_found"
}
```

Catalog upserts and deletes are idempotent. Applying the same change event twice is safe.

### Authentication

| Area | Auth |
|---|---|
| Catalog reads | None |
| Account endpoints | `X-Songbook-Device-Id` required |
| Proposals | `X-Songbook-Device-Id` required, rate limited |
| Feedback | `X-Songbook-Device-Id` required, rate limited |
| Shares | `X-Songbook-Device-Id` optional, anonymous shares allowed |
| Editor sync | `X-Songbook-Device-Id` must equal the session ID |
| Cast | `X-Songbook-Device-Id` required |
| Admin API | `X-Auth-Token: <admin token>` with scopes |
| Django admin | Session login |
| Legacy admin aliases | Deprecated |

An account is the device ID. There is no separate token, password, email, or recovery. The device ID is a bearer secret: generate it randomly, store it in app-private storage, and never put it in a URL or log.

### Rate limits

| Action | Limit |
|---|---|
| Proposal creation | 10 per hour per device |
| Feedback thread creation | 5 per hour per device |
| Feedback replies | 30 per hour per device |
| Share creation | 30 per hour per account, or per IP for anonymous shares |
| Failed admin authentication | 20 per 5 minutes per IP |

Exceeding a limit returns HTTP 429 with `code: "rate_limited"`. The limiter is in-process, which matches the current single-process deployment.

## 2. Endpoint map

### 2.1 Catalog

| Method | Path | Purpose |
|---|---|---|
| GET | `/api/v2/catalog/manifest` | Current version, revision, counts |
| GET | `/api/v2/catalog/changes` | Incremental change feed |
| GET | `/api/v2/catalog/songs` | Paginated snapshot, filterable |
| GET | `/api/v2/catalog/songs/{song_id}` | One song with all versions |
| GET | `/api/v2/catalog/artists` | Paginated artist list |
| GET | `/api/v2/catalog/facets` | Counts for filters |

### 2.2 Accounts

| Method | Path | Purpose |
|---|---|---|
| POST | `/api/v2/accounts` | Create or return the device account |
| GET | `/api/v2/accounts/me` | Profile and unread feedback count |
| PATCH | `/api/v2/accounts/me` | Update display name |
| DELETE | `/api/v2/accounts/me` | Anonymize the account and revoke owned data |
| GET | `/api/v2/accounts/me/proposals` | Owned proposals |
| GET | `/api/v2/accounts/me/song-requests` | Owned missing song requests |
| GET | `/api/v2/accounts/me/shares` | Owned shares |
| GET | `/api/v2/accounts/me/feedback` | Owned feedback threads |

### 2.3 Shares

| Method | Path | Purpose |
|---|---|---|
| POST | `/api/v2/shares/songs` | Create a portable shared song |
| GET | `/api/v2/shares/songs/{short_id}` | Resolve a shared song |
| POST | `/api/v2/shares/playlists` | Create a shared playlist |
| GET | `/api/v2/shares/playlists/{short_id}` | Resolve a shared playlist |
| GET | `/api/v2/shares/{short_id}` | Resolve either kind |
| DELETE | `/api/v2/shares/{short_id}` | Revoke, owner only |
| GET | `/s/{short_id}` | Web page and Android deep link |

### 2.4 Proposals

| Method | Path | Purpose |
|---|---|---|
| POST | `/api/v2/proposals` | Submit a song proposal |
| GET | `/api/v2/proposals/{proposal_id}` | Read own proposal status |
| POST | `/api/v2/song-requests` | Request a missing song (title + artist) |

Approval and rejection happen in Django admin or through the admin API.

### 2.5 Admin API

| Method | Path | Purpose |
|---|---|---|
| GET | `/api/v2/admin/me` | Token identity and scopes |
| POST | `/api/v2/admin/songs` | Create a catalog song |
| PUT | `/api/v2/admin/songs/{song_id}` | Update a catalog song or versions |
| DELETE | `/api/v2/admin/songs/{song_id}` | Soft-delete a catalog song |
| POST | `/api/v2/admin/artists` | Create an artist |
| PUT | `/api/v2/admin/artists/{artist_id}` | Rename an artist |
| GET | `/api/v2/admin/proposals` | List proposals for review |
| GET | `/api/v2/admin/proposals/{proposal_id}` | Read one proposal |
| POST | `/api/v2/admin/proposals/{proposal_id}/approve` | Approve a proposal |
| POST | `/api/v2/admin/proposals/{proposal_id}/reject` | Reject a proposal |
| DELETE | `/api/v2/admin/proposals/{proposal_id}` | Delete a proposal |
| GET | `/api/v2/admin/song-requests` | List missing song requests ordered by most requested |
| GET | `/api/v2/admin/feedback/threads` | List feedback threads |
| GET | `/api/v2/admin/feedback/threads/{thread_id}` | Read one feedback thread |
| POST | `/api/v2/admin/feedback/{thread_id}/messages` | Reply to a feedback thread |
| POST | `/api/v2/admin/feedback/{thread_id}/close` | Close a feedback thread |

### 2.6 Feedback

| Method | Path | Purpose |
|---|---|---|
| POST | `/api/v2/feedback/threads` | Start a feedback thread |
| GET | `/api/v2/feedback/threads` | List own threads and unread count |
| GET | `/api/v2/feedback/threads/{thread_id}` | Read a thread and its messages |
| POST | `/api/v2/feedback/threads/{thread_id}/messages` | Reply to a thread |
| POST | `/api/v2/feedback/threads/{thread_id}/read` | Mark messages read |
| DELETE | `/api/v2/feedback/threads/{thread_id}` | Permanently delete a thread and all messages |

Admin replies happen in Django admin or through the admin API.

### 2.7 Editor sync

| Method | Path | Purpose |
|---|---|---|
| POST | `/api/v2/editor/session` | Create or reuse a session |
| GET | `/api/v2/editor/session/{session_id}` | Pull all songs |
| GET | `/api/v2/editor/session/{session_id}/header` | Pull hashes and tombstones |
| POST | `/api/v2/editor/session/{session_id}/push` | Push the full local set |
| POST | `/api/v2/editor/session/{session_id}/song` | Create one song |
| GET | `/api/v2/editor/session/{session_id}/song/{song_id}` | Read one song |
| PUT | `/api/v2/editor/session/{session_id}/song/{song_id}` | Update one song |
| DELETE | `/api/v2/editor/session/{session_id}/song/{song_id}` | Delete one song |

### 2.8 Cast

| Method | Path | Purpose |
|---|---|---|
| POST | `/api/v2/cast` | Create or rejoin as owner |
| GET | `/api/v2/cast/rejoin` | Rejoin your last session |
| POST | `/api/v2/cast/{short_id}/join` | Join as guest |
| POST | `/api/v2/cast/{short_id}/drop` | Leave the session |
| GET | `/api/v2/cast/{short_id}` | Full session state |
| GET | `/api/v2/cast/{short_id}/song` | Current song |
| POST | `/api/v2/cast/{short_id}/song` | Select a song |
| DELETE | `/api/v2/cast/{short_id}/song` | Clear the song |
| GET | `/api/v2/cast/{short_id}/scroll` | Current scroll state |
| POST | `/api/v2/cast/{short_id}/scroll` | Update scroll state |
| POST | `/api/v2/cast/{short_id}/transpose` | Set transposition |
| GET | `/api/v2/cast/{short_id}/playlist` | Current playlist and position |
| POST | `/api/v2/cast/{short_id}/playlist` | Set or replace the playlist |
| POST | `/api/v2/cast/{short_id}/playlist/select` | Select a playlist item |
| POST | `/api/v2/cast/{short_id}/playlist/next` | Next item |
| POST | `/api/v2/cast/{short_id}/playlist/previous` | Previous item |
| POST | `/api/v2/cast/{short_id}/chat` | Send a chat message |
| POST | `/api/v2/cast/{short_id}/member/{public_member_id}/promote` | Promote a guest |
| WS | `/api/v2/cast/{short_id}/events/ws` | Raw WebSocket events |
| Socket.IO | `/socket.io/cast` | Socket.IO events |

### 2.9 Web, share links, and operations

| Method | Path | Purpose |
|---|---|---|
| GET | `/` | Static Songbook landing page |
| GET | `/app/` | Songbook v2 Flutter Web PWA |
| GET | `/s2/{file_id}`, `/s` | Stateless share link redirects into `/app/` |
| GET | `/c/{short_id}` | SongCast room short link redirect into `/app/#/cast/{short_id}` |
| GET | `/oauth/android` | Android Google Drive OAuth callback bridge |
| GET | `/privacy` | Privacy policy |
| GET | `/song?d=...` | Legacy shared song link |
| GET | `/.well-known/assetlinks.json` | Android app link verification |
| GET | `/ui`, `/ui/editor/...`, `/ui/cast/{short_id}/spectate` | Legacy `/ui/*` redirects into `/app/` |
| GET | `/health` | Liveness and readiness |
| GET | `/metrics` | Prometheus metrics |
| GET | `/docs` | OpenAPI UI |
| GET | `/admin` | Django admin |

`/dump` and every database-download endpoint are removed in v2.

## 3. Catalog model

### 3.1 Song and SongVersion

```text
Song
  id, legacy_id, title, artists, rank
  metadata: JSON
  created_at, updated_at, deleted_at

SongVersion
  id, legacy_id, song_id, version_number, is_default
  language, content
  metadata: JSON
  created_at, updated_at, deleted_at
```

The song owns identity and discovery data. A version is one arrangement and owns the fields that vary by arrangement.

Indexed or structurally required columns:

- `Song.title`, `Song.rank`, `Song.updated_at`, `Song.deleted_at`
- `Song.artists` through the M2M join table
- `SongVersion.language`
- `SongVersion.version_number`, `is_default`, `song`, `updated_at`

`Song.metadata` known keys: `author`, `comment`, `tags`, `external_ids` (plus optional song-level fallback `key`, `capo`).

`SongVersion.metadata` known keys: `chords_notation`, `key`, `capo`, `tabs`, `tempo_bpm`, `strumming_pattern`, `metre`, `scroll_speed`, `initial_delay`, `difficulty`, `tuning`.

- `key`: optional integer `0..11` representing the song's musical key (major / relative minor pair): `0` = C / Am, `1` = Db / Bbm, `2` = D / Bm, `3` = Eb / Cm, `4` = E / C#m, `5` = F / Dm, `6` = F# / D#m, `7` = G / Em, `8` = Ab / Fm, `9` = A / F#m, `10` = Bb / Gm, `11` = B / G#m. When set, clients use it instead of auto-detecting the key from chords.
- `capo`: optional integer `1..12` representing the recommended capo fret position (display badge only; overridden by per-user song preferences).

`metadata` is the extension point. Adding an optional field does not require a schema migration. Clients must ignore unknown keys.

There is no `is_locked` and no `lock_password`. Locked songs are dropped during migration.

### 3.2 Song response

```json
{
  "id": "5b0f8f1e-5e3a-4c3b-9d2a-1f0e6b7c8d90",
  "legacy_id": 653,
  "title": "Example",
  "artists": [
    { "id": "d0a1c2b3-4e5f-4a6b-8c7d-9e0f1a2b3c4d", "name": "Example Artist" }
  ],
  "rank": 4.5,
  "metadata": {
    "author": null,
    "comment": null,
    "tags": null
  },
  "created_at": "2024-01-01T00:00:00Z",
  "updated_at": "2026-11-06T11:59:00Z",
  "default_version_id": "9e8d7c6b-5a4f-4e3d-8c2b-1a0f9e8d7c6b",
  "versions": [
    {
      "id": "9e8d7c6b-5a4f-4e3d-8c2b-1a0f9e8d7c6b",
      "legacy_id": 653,
      "version_number": 3,
      "language": "en",
      "content": "[C G] lyrics",
      "metadata": {
        "chords_notation": 1,
        "key": 0,
        "capo": 2,
        "tabs": null,
        "tempo_bpm": 92,
        "strumming_pattern": "D DU UDU",
        "metre": "4/4",
        "scroll_speed": null,
        "initial_delay": null
      },
      "created_at": "2024-01-01T00:00:00Z",
      "updated_at": "2026-11-06T11:59:00Z"
    }
  ]
}
```

## 4. Catalog sync

### 4.1 Manifest

```http
GET /api/v2/catalog/manifest
```

```json
{
  "catalog_version": 92,
  "schema_version": 1,
  "revision": 13001,
  "song_count": 825,
  "version_count": 840,
  "artist_count": 301,
  "updated_at": "2026-11-06T12:00:00Z"
}
```

- `catalog_version` is the release marker. It changes only when an admin publishes a new version.
- `revision` is the sync cursor. It changes on every catalog mutation.
- `schema_version` changes only for incompatible client-facing schema changes.

### 4.2 First sync

1. Call `GET /catalog/manifest`.
2. Call `GET /catalog/songs?limit=200` repeatedly until `has_more` is false.
3. Store the `revision` from the first page as `snapshot_revision`.
4. Call `GET /catalog/changes?since_revision={snapshot_revision}` until `has_more` is false.
5. Store the final `next_revision` and `catalog_version`.

Step 4 catches songs that changed while the snapshot pages were fetched. Duplicates are safe.

### 4.3 Incremental sync

1. Call `GET /catalog/manifest`.
2. If the local revision is unknown or the server returns `410 resync_required`, do a full sync.
3. Otherwise call `GET /catalog/changes?since_revision={last_revision}&limit=500`.
4. Apply every event in order.
5. Store `next_revision` when `has_more` is false.

### 4.4 Full snapshot

```http
GET /api/v2/catalog/songs?limit=200&cursor=
```

```json
{
  "catalog_version": 92,
  "revision": 13001,
  "has_more": true,
  "next_cursor": "opaque-token",
  "songs": [ { "...": "song response" } ]
}
```

Rules:

- Only published, non-deleted songs.
- Keyset pagination by song UUID. `limit` is capped at 500.
- `revision` is the snapshot boundary from the first page.
- After the last page, call `changes?since_revision=<revision>` to catch updates made during pagination.
- `GET /api/v2/catalog/songs/{uuid}` returns one song with all versions.

### 4.5 Filtering and facets

`GET /api/v2/catalog/songs` accepts:

| Parameter | Meaning |
|---|---|
| `language` | Any version has this language code |
| `artist_id` | Repeatable artist UUID |
| `artist` | Artist name contains |
| `q` | Title or artist search |
| `tag` | Repeatable tag |
| `chords_notation` | Version notation ID |
| `has_tabs` | Any version has non-empty tabs |
| `has_strumming` | Any version has a strumming pattern |
| `tempo_min`, `tempo_max` | Any version tempo range |
| `rank_min` | Minimum song rank |
| `sort` | `title`, `rank`, or `updated_at` |
| `cursor`, `limit` | Pagination |

Examples:

```http
GET /api/v2/catalog/songs?language=pl&limit=100
GET /api/v2/catalog/songs?artist_id=<uuid>&sort=rank&limit=50
GET /api/v2/catalog/songs?has_tabs=true&language=en
GET /api/v2/catalog/songs?q=floyd&tag=rock
```

`GET /api/v2/catalog/artists?q=&cursor=&limit=` lists artists.

`GET /api/v2/catalog/facets` returns:

```json
{
  "languages": [{"code": "pl", "count": 498}, {"code": "en", "count": 325}],
  "artists": [{"id": "...", "name": "...", "count": 12}],
  "tags": [{"name": "...", "count": 3}]
}
```

`language` is an indexed column. Filters on `tag`, `has_tabs`, `has_strumming`, `chords_notation`, and tempo read `metadata` JSON and scan. At this catalog size that is acceptable. Promote a field to a column if it becomes a hot filter.

Filters apply to snapshots and search. The incremental changes feed is global. A client that displays only Polish songs filters locally after applying changes. A filtered change feed would miss deletions and language changes.

### 4.6 Changes feed

```http
GET /api/v2/catalog/changes?since_revision=12345&limit=500
```

```json
{
  "since_revision": 12345,
  "next_revision": 12348,
  "has_more": false,
  "next_cursor": null,
  "catalog_version": 92,
  "server_time": "2026-11-06T12:00:05Z",
  "events": [
    {
      "revision": 12346,
      "type": "song.upsert",
      "changed_at": "2026-11-06T11:59:00Z",
      "data": { "...": "song response" }
    },
    {
      "revision": 12347,
      "type": "song.delete",
      "changed_at": "2026-11-06T12:00:01Z",
      "data": {
        "id": "8c2e0d1f-2a3b-4c5d-8e9f-0a1b2c3d4e5f",
        "legacy_id": 1024,
        "title": "Removed song",
        "artists": [
          { "id": "d0a1...", "name": "Example Artist" }
        ],
        "deleted_at": "2026-11-06T12:00:01Z"
      }
    },
    {
      "revision": 12348,
      "type": "catalog.version",
      "changed_at": "2026-11-06T12:00:04Z",
      "data": {
        "version": 92,
        "previous_version": 91,
        "published_at": "2026-11-06T12:00:04Z"
      }
    }
  ]
}
```

Event types:

| Type | Meaning |
|---|---|
| `song.upsert` | Create or replace a song and all its versions |
| `song.delete` | Remove a song from the local catalog |
| `artist.upsert` | Create or replace an artist |
| `artist.delete` | Remove an artist |
| `catalog.version` | New release marker |

Rules:

- Events are ordered by `revision` ascending.
- `next_revision` is the revision of the last event returned.
- While `has_more` is true, repeat with the same `since_revision` and the returned `next_cursor`.
- `410 Gone` with `code: "resync_required"` means full snapshot required.
- A version edit emits a single `song.upsert` for the parent song with the full `versions` array. This keeps replay simple. If payloads grow, split into `song_version.upsert` later.

### 4.7 Version bump

`catalog_version` changes only through the Django admin action `Publish new catalog version`. There is no HTTP endpoint for it. Editing a song does not bump the version; the changes feed carries edits immediately.

### 4.8 Why a revision instead of only a timestamp

A raw timestamp is unsafe for a paginated change feed: two edits can share a timestamp, a page boundary can split identical timestamps, and clocks can move backwards. `revision` is monotonic and avoids all three. Every event still carries `changed_at`.

## 5. Proposals

```http
POST /api/v2/proposals
X-Songbook-Device-Id: <device id>
Content-Type: application/json
```

```json
{
  "title": "Song title",
  "artist": "Artist name",
  "content": "lyrics [C G]",
  "language": "en",
  "metadata": {
    "chords_notation": 1,
    "tabs": null,
    "tempo_bpm": null,
    "strumming_pattern": null,
    "metre": null,
    "author": null,
    "comment": null
  },
  "original_song_id": null,
  "app_version": "2.0.0 (200)"
}
```

Response `201 Created`:

```json
{
  "id": "4f1e2d3c-5b6a-4c7d-8e9f-0a1b2c3d4e5f",
  "status": "proposed",
  "submitted_at": "2026-11-06T12:00:00Z"
}
```

- The proposal is owned by the device account.
- `original_song_id` is a catalog UUID when the proposal improves an existing song.
- Rate limit per device and IP.
- Maximum content size is enforced, for example 256 KiB.
- Approval happens in Django admin or through `POST /api/v2/admin/proposals/{id}/approve`. It creates or updates a `Song` plus a default `SongVersion` and emits catalog events.

## 6. Feedback threads

Feedback is two-way. The app can read admin replies.

### Start a thread

```http
POST /api/v2/feedback/threads
X-Songbook-Device-Id: <device id>
Content-Type: application/json
```

```json
{
  "subject": "Wrong chords",
  "message": "The chords in this song are wrong.",
  "category": "Wrong chords",
  "metadata": {
    "application_id": 1,
    "origin_id": 1,
    "app_version": "2.0.0 (200)",
    "db_version": "92",
    "title": "Song title",
    "original_song_id": "5b0f8f1e-5e3a-4c3b-9d2a-1f0e6b7c8d90"
  }
}
```

Response `201 Created`:

```json
{
  "id": "9a8b7c6d-5e4f-4a3b-8c2d-1e0f9a8b7c6d",
  "status": "open",
  "created_at": "2026-11-06T12:00:00Z",
  "unread_count": 0
}
```

### List threads

```http
GET /api/v2/feedback/threads?status=open&cursor=&limit=
X-Songbook-Device-Id: <device id>
```

Response:

```json
{
  "threads": [
    {
      "id": "9a8b...",
      "subject": "Wrong chords",
      "status": "answered",
      "last_message_at": "2026-11-06T12:00:00Z",
      "unread_count": 1,
      "last_message_preview": "Thanks, fixed in version 93."
    }
  ],
  "next_cursor": null,
  "has_more": false,
  "unread_total": 1
}
```

### Read and reply

```http
GET  /api/v2/feedback/threads/{thread_id}
POST /api/v2/feedback/threads/{thread_id}/messages
POST /api/v2/feedback/threads/{thread_id}/read
```

Message body:

```json
{ "body": "Thanks, I can confirm the fix." }
```

Thread response:

```json
{
  "id": "9a8b...",
  "subject": "Wrong chords",
  "status": "answered",
  "created_at": "2026-11-06T12:00:00Z",
  "updated_at": "2026-11-06T12:05:00Z",
  "messages": [
    {
      "id": "1a2b...",
      "author_type": "user",
      "author_name": null,
      "body": "The chords in this song are wrong.",
      "created_at": "2026-11-06T12:00:00Z",
      "read_at": "2026-11-06T12:01:00Z"
    },
    {
      "id": "2b3c...",
      "author_type": "admin",
      "author_name": "Owner",
      "body": "Thanks, fixed in version 93.",
      "created_at": "2026-11-06T12:05:00Z",
      "read_at": null
    }
  ]
}
```

Admin replies happen in Django admin or through `POST /api/v2/admin/feedback/{thread_id}/messages`. A reply sets `status = answered` and sends an optional mail notification. The app sees replies on its next poll. `GET /api/v2/accounts/me` includes `unread_feedback_count`.

`DELETE /api/v2/feedback/threads/{thread_id}` permanently deletes the thread and every message in it, including user messages, admin replies, and system notes. The app can use this to let a user remove their own feedback immediately.

Every feedback thread and every message in it is automatically and permanently deleted 90 days after the thread's last message. This applies whether the thread is open, answered, or closed. There is no soft delete and no anonymized feedback. Sent and received messages are treated the same.

## 7. Device accounts

An account is the device ID. The app generates a random UUID on first launch and sends it as `X-Songbook-Device-Id`.

- `EditorSession.id` and `Account.id` are the same UUID.
- Cast uses the same header.
- The device ID is a bearer secret. Store it in app-private storage, never log it, never put it in a public URL.
- There is no recovery and no rotation. A new device ID creates a new account.

`POST /api/v2/accounts`

Response:

```json
{
  "id": "0123456789abcdef0123456789abcdef",
  "display_name": null,
  "created_at": "2026-11-06T12:00:00Z",
  "last_seen_at": "2026-11-06T12:00:00Z",
  "unread_feedback_count": 0
}
```

`GET /api/v2/accounts/me` returns the same shape.

`PATCH /api/v2/accounts/me` accepts `{"display_name": "..."}`.

`DELETE /api/v2/accounts/me` permanently deletes owned proposals, shares, feedback threads, and every message in those threads, including admin responses. Approved catalog songs remain, but the proposal and account rows are gone. A new device ID creates a new account.

`GET /api/v2/accounts/me/proposals`, `/shares`, and `/feedback` list owned data.

## 8. Admin API and tokens

The Android admin panel remains supported. It authenticates with a database-backed, scoped token.

```text
AdminToken
  id, name, token_hash, token_prefix, scopes
  created_at, created_by, last_used_at, expires_at, revoked_at

AdminAuditLog
  id, token, action, target_type, target_id, ip_address, created_at
```

- Send the token as `X-Auth-Token: <token>`.
- The token is generated once, shown once, and stored only as a SHA-256 hash.
- Tokens have scopes, expiry, and revocation.
- Failed authentication is rate limited.
- Every admin mutation writes an audit row.
- HTTPS is required.
- Never log the raw token.

Scopes:

| Scope | Allows |
|---|---|
| `admin:read` | Read admin identity and lists |
| `songs:write` | Create, update, delete catalog songs and versions |
| `artists:write` | Create and rename artists |
| `proposals:review` | Approve, reject, delete proposals |
| `feedback:reply` | Reply to and close feedback threads |

Setup before using the admin panel:

1. Apply migrations and create a Django superuser.
2. Create a token:

   ```bash
   python crude/djangoapp/manage.py create_admin_token \
     --name android-admin \
     --scopes songs:write,artists:write,proposals:review,feedback:reply \
     --expires-in 365d
   ```

3. Copy the printed token. It is shown only once.
4. Enter it in the Android admin panel.
5. Verify:

   ```http
   GET /api/v2/admin/me
   X-Auth-Token: <token>
   ```

   Response:

   ```json
   {
     "id": "3f1e...",
     "name": "android-admin",
     "scopes": ["songs:write", "artists:write", "proposals:review", "feedback:reply"],
     "expires_at": "2027-11-26T12:00:00Z"
   }
   ```

6. Revoke or rotate the token from Django admin if it leaks.

Admin endpoints:

```text
GET    /api/v2/admin/me
POST   /api/v2/admin/songs
PUT    /api/v2/admin/songs/{song_id}
DELETE /api/v2/admin/songs/{song_id}
POST   /api/v2/admin/artists
PUT    /api/v2/admin/artists/{artist_id}
GET    /api/v2/admin/proposals
GET    /api/v2/admin/proposals/{proposal_id}
POST   /api/v2/admin/proposals/{proposal_id}/approve
POST   /api/v2/admin/proposals/{proposal_id}/reject
DELETE /api/v2/admin/proposals/{proposal_id}
GET    /api/v2/admin/feedback/threads
GET    /api/v2/admin/feedback/threads/{thread_id}
POST   /api/v2/admin/feedback/{thread_id}/messages
POST   /api/v2/admin/feedback/{thread_id}/close
```

Admin song writes use the same `Song` and `SongVersion` shape as the catalog responses. When `versions` is provided on update, it is treated as the full live set: listed versions are created or updated, and omitted versions are soft-deleted. A create or update body looks like:

```json
{
  "title": "Song title",
  "artist_ids": ["d0a1..."],
  "rank": 4.5,
  "metadata": { "author": null, "comment": null, "tags": null },
  "versions": [
    {
      "version_number": 1,
      "is_default": true,
      "language": "en",
      "content": "lyrics [C G]",
      "metadata": { "chords_notation": 1, "tabs": null }
    }
  ]
}
```

`POST /api/v2/admin/artists` accepts `{"name": "Artist name"}`.

`POST /api/v2/admin/proposals/{id}/approve` accepts an empty body or overrides for the generated `Song`. `POST /api/v2/admin/feedback/{thread_id}/messages` accepts `{"body": "..."}`.

A version edit emits a catalog change event. Approval creates or updates a catalog song and emits events. Version bump remains a Django admin action only.

## 9. Shares

A playlist can contain custom songs, so do not inline every song in the playlist. Share each custom song once, then reference it from the playlist. This keeps playlists small.

### 9.1 Share a song

```http
POST /api/v2/shares/songs
X-Songbook-Device-Id: <device id>   (optional)
Content-Type: application/json
```

```json
{
  "song": {
    "title": "My custom song",
    "artists": [{ "name": "Me" }],
    "metadata": {
      "author": null,
      "comment": null,
      "tags": null
    },
    "versions": [
      {
        "version_number": 1,
        "language": "en",
        "content": "lyrics [C G]",
        "metadata": {
          "chords_notation": 1,
          "tabs": null,
          "tempo_bpm": 92,
          "strumming_pattern": "D DU UDU"
        }
      }
    ]
  },
  "expires_in_days": 30
}
```

Response `201 Created`:

```json
{
  "id": "4f1e2d3c-5b6a-4c7d-8e9f-0a1b2c3d4e5f",
  "short_id": "a1b2c3d4e5",
  "type": "song",
  "url": "https://songbook.igrek.dev/s/a1b2c3d4e5",
  "created_at": "2026-11-06T12:00:00Z",
  "expires_at": "2026-12-06T12:00:00Z"
}
```

`GET /api/v2/shares/songs/{short_id}` returns:

```json
{
  "short_id": "a1b2c3d4e5",
  "type": "song",
  "created_at": "2026-11-06T12:00:00Z",
  "expires_at": "2026-12-06T12:00:00Z",
  "revoked_at": null,
  "song": {
    "title": "My custom song",
    "artists": [{ "name": "Me" }],
    "metadata": {},
    "versions": []
  }
}
```

### 9.2 Share a playlist

```http
POST /api/v2/shares/playlists
X-Songbook-Device-Id: <device id>   (optional)
Content-Type: application/json
```

```json
{
  "name": "Campfire",
  "entries": [
    { "type": "catalog", "song_id": "5b0f8f1e-5e3a-4c3b-9d2a-1f0e6b7c8d90" },
    { "type": "catalog", "song_id": "8c2e0d1f-2a3b-4c5d-8e9f-0a1b2c3d4e5f", "version_id": "9e8d7c6b-5a4f-4e3d-8c2b-1a0f9e8d7c6b" },
    { "type": "shared_song", "short_id": "a1b2c3d4e5" }
  ],
  "expires_in_days": 30
}
```

Response `201 Created`:

```json
{
  "id": "9a8b7c6d-5e4f-4a3b-8c2d-1e0f9a8b7c6d",
  "short_id": "f6e5d4c3b2",
  "type": "playlist",
  "url": "https://songbook.igrek.dev/s/f6e5d4c3b2",
  "created_at": "2026-11-06T12:00:00Z",
  "expires_at": "2026-12-06T12:00:00Z"
}
```

Rules:

- Catalog entries resolve to the current official song at read time. An optional `version_id` pins a specific arrangement.
- `shared_song` entries resolve to the stored portable song.
- Creating a playlist extends the expiry of referenced shared songs to at least the playlist expiry, capped at 30 days from now.
- A shared song is stored once and can be used by many playlists.
- If a referenced shared song expired or was revoked, return `"unavailable": true` for that entry and keep the rest usable.
- Default and maximum lifetime is 30 days. The owner may revoke earlier.
- Anonymous shares are allowed. If the device header is present, the account owns the share and can revoke it.

`GET /api/v2/shares/playlists/{short_id}` response:

```json
{
  "short_id": "f6e5d4c3b2",
  "type": "playlist",
  "name": "Campfire",
  "created_at": "2026-11-06T12:00:00Z",
  "expires_at": "2026-12-06T12:00:00Z",
  "entries": [
    { "type": "catalog", "song": { "...": "song response" } },
    { "type": "shared_song", "song": { "...": "portable song" } },
    { "type": "shared_song", "short_id": "expired1", "unavailable": true }
  ]
}
```

`GET /api/v2/shares/{short_id}` resolves either kind:

```json
{
  "type": "song",
  "song": { "...": "shared song response" },
  "playlist": null
}
```

or:

```json
{
  "type": "playlist",
  "song": null,
  "playlist": { "...": "resolved playlist response" }
}
```

`GET /s/{short_id}` is the web page and Android deep link. `DELETE /api/v2/shares/{short_id}` revokes a share, owner only.

### 9.3 Storage options

Recommended: SQLite tables with a 30-day TTL. The playlist stores only references, so size is small, and the data is revocable.

| Option | Good | Bad |
|---|---|---|
| DB with TTL | Simple, revocable, queryable | Server holds content up to 30 days |
| Object storage with lifecycle rules | Offloads large blobs, automatic expiry | Extra service; still server storage |
| Client-side encryption, key in URL fragment | Server cannot read content; key stays in `#fragment` and is not sent in HTTP | Crypto and key handling in the app |
| Self-contained compressed URL | No server storage | Too large for playlists; no revocation; current `/song?d=` approach |
| Peer-to-peer or nearby transfer | No server storage | Only when both users are online or nearby |
| Google Sheets or Drive | No backend DB | OAuth, quotas, latency, privacy, no reliable TTL or revocation |

If content privacy matters more than simplicity, use client-side encryption and store only ciphertext. The share key goes in the URL fragment. Do not use spreadsheets as a production share store.

The legacy `/song?d=` link remains supported for old self-contained shares. New shares use short IDs.

## 10. Editor sync

Editor sync is available at both `/api/editor` and `/api/v2/editor`. The v2 alias uses the same schema as the current app so existing clients keep working.

Editor sessions are temporary. Lifetime is 24 hours. Editor sync is single-version per custom song in v2. Catalog `SongVersion` rows are a separate feature.

**Editor timestamps are integer Unix seconds**, not ISO strings. This is the one remaining part of the API that keeps the old time format.

### Song object

```json
{
  "id": "5b0f8f1e-5e3a-4c3b-9d2a-1f0e6b7c8d90",
  "update_timestamp": 1796740000,
  "title": "Song title",
  "artist": "Artist",
  "content": "lyrics [C G]",
  "chords_notation_id": 1
}
```

### Endpoints

`POST /api/v2/editor/session`

```json
{ "device_id": "0123456789abcdef0123456789abcdef" }
```

Response:

```json
{
  "id": "0123456789abcdef0123456789abcdef",
  "create_timestamp": 1796740000,
  "update_timestamp": 1796740000
}
```

`GET /api/v2/editor/session/{session_id}`

```json
{
  "id": "0123456789abcdef0123456789abcdef",
  "create_timestamp": 1796740000,
  "update_timestamp": 1796740000,
  "current_hash": "sha256-hex",
  "songs": []
}
```

`GET /api/v2/editor/session/{session_id}/header`

```json
{
  "session_id": "0123456789abcdef0123456789abcdef",
  "create_timestamp": 1796740000,
  "update_timestamp": 1796740000,
  "session_hash": "sha256-hex",
  "song_headers": [
    {
      "song_id": "5b0f...",
      "song_hash": "sha256-hex",
      "update_timestamp": 1796740000
    }
  ],
  "deleted_songs": [
    {
      "song_id": "8c2e...",
      "delete_timestamp": 1796740000
    }
  ]
}
```

`POST /api/v2/editor/session/{session_id}/push`

```json
{ "songs": [ { "id": "...", "update_timestamp": 1796740000, "title": "...", "artist": "...", "content": "...", "chords_notation_id": 1 } ] }
```

Full-set reconciliation. Songs present locally are created or updated; songs absent from the payload are deleted. Deletions are retained as tombstones.

`POST /api/v2/editor/session/{session_id}/song`

```json
{
  "title": "Song title",
  "artist": "Artist",
  "content": "lyrics [C G]",
  "chords_notation_id": 1
}
```

`PUT /api/v2/editor/session/{session_id}/song/{song_id}` accepts any subset of those fields. `GET` reads one song. `DELETE` returns `204 No Content`.

The deprecated `POST /api/v2/editor/session/{session_id}` still accepts a full song set and returns the resulting session.

Editor conflicts use last-write-wins with `update_timestamp`.

## 11. Song Cast

### Session object

```json
{
  "short_id": "809102",
  "created_at": "2026-11-06T12:00:00Z",
  "updated_at": "2026-11-06T12:00:00Z",
  "ttl": 3600,
  "members": [
    {
      "public_member_id": "d0a1...",
      "name": "Presenter",
      "type": "owner"
    }
  ],
  "song": {
    "id": "5b0f...",
    "chosen_by": "d0a1...",
    "title": "Song title",
    "artist": "Artist",
    "content": "lyrics [C G]",
    "chords_notation_id": 1,
    "metadata": {
      "language": "en",
      "tempo_bpm": 92,
      "strumming_pattern": "D DU UDU",
      "tabs": null
    }
  },
  "playlist": {
    "name": "Campfire",
    "playlist_short_id": "f6e5d4c3b2",
    "current_index": 0,
    "songs": [
      {
        "id": "5b0f...",
        "title": "Song title",
        "artist": "Artist",
        "content": "lyrics [C G]",
        "chords_notation_id": 1,
        "metadata": {
          "language": "en",
          "tempo_bpm": 92,
          "strumming_pattern": "D DU UDU",
          "tabs": null
        }
      }
    ]
  },
  "scroll": {
    "view_start": 0.0,
    "view_end": 10.5,
    "visible_text": "lyrics",
    "mode": 1,
    "scroll_fraction": 0.53
  },
  "chat_messages": [
    {
      "timestamp": "2026-11-06T12:00:00Z",
      "author": "Presenter",
      "text": "hello"
    }
  ],
  "song_transposition": null
}
```

### Mutations

- `POST /cast` with `{"member_name": "..."}` creates or rejoins an owned session.
- `POST /cast/{short_id}/join` with `{"member_name": "..."}` joins as a guest.
- `POST /cast/{short_id}/song` with `{"id", "title", "artist", "content", "chords_notation_id", "song_transposition", "metadata"}` selects a song. Owners only.
- `DELETE /cast/{short_id}/song` clears the song. Owners only.
- `POST /cast/{short_id}/scroll` updates scroll. Owners only.
- `POST /cast/{short_id}/transpose` updates transposition. Owners only.
- `POST /cast/{short_id}/playlist` with `{"playlist_short_id": "..."}` sets the playlist. Owners only.
- `GET /cast/{short_id}/playlist` returns the playlist and `current_index`.
- `POST /cast/{short_id}/playlist/select` with `{"index": 2}` or `{"song_id": "..."}` selects an item. Owners only.
- `POST /cast/{short_id}/playlist/next` and `/previous` move by one item. Owners only.
- `POST /cast/{short_id}/chat` sends chat. Members only.
- `POST /cast/{short_id}/member/{public_member_id}/promote` promotes a guest. Owners only.

Scroll modes: 0 none, 1 share scroll, 2 slides 1, 3 slides 2, 4 slides 4, 5 slides 8.

Playlist flow:

1. Presenter creates a shared playlist with `POST /api/v2/shares/playlists`.
2. Presenter posts `{"playlist_short_id": "..."}` to the cast playlist endpoint.
3. Server resolves it, stores a snapshot plus the short ID, and sets `current_index = 0`.
4. Presenter selects an item.
5. Server sets the current song and emits `SongSelectedEvent` and `PlaylistPositionChangedEvent`.
6. Spectators re-fetch the session and see the same playlist, position, and song.

The session stores a snapshot so a 3-hour cast keeps working even if the share is revoked. The short ID is kept for attribution.

This is the same playlist data used by the Preview screen. The cast adds shared state and position.

### Realtime

Socket.IO:

1. Connect to `/socket.io/cast`.
2. Emit `subscribe_for_session_events` with `{"session_id": "809102"}`.
3. Receive `subscribe_for_session_events_ack`.
4. Receive `broadcast_new_event` with `{"type": "SongSelectedEvent", "data": {...}}`.

Event types:

- `SongSelectedEvent`
- `SongDeselectedEvent`
- `SongScrolledEvent`
- `SongTransposedEvent`
- `ChatMessageReceivedEvent`
- `CastMembersUpdatedEvent`
- `PlaylistSelectedEvent`
- `PlaylistPositionChangedEvent`

The payload is a notification. Re-fetch `GET /cast/{short_id}` for authoritative state.

Raw WebSocket:

- `/api/v2/cast/{short_id}/events/ws`
- `/ws/cast/{short_id}/events`
- JSON strings with the same `{type, data}` shape.
- Server sends `ping` every 10 seconds.

## 12. Legacy aliases

| Old | New |
|---|---|
| `POST /api/editor/session` and subpaths | `/api/v2/editor/session` |
| `POST /api/cast` and subpaths | `/api/v2/cast` |
| `POST /api/v4/songs` | `POST /api/v2/proposals` |
| `POST /api/v1/send` | `POST /api/v2/feedback/threads` |
| `GET /api/v5/songs_version` | `GET /api/v2/catalog/manifest` |
| `GET /api/v5/songs_db` | removed; use the JSON snapshot |
| `POST /api/v5/songs`, `PUT /api/v5/songs/{id}` | `/api/v2/admin/songs` |
| `POST /api/v5/category` | `/api/v2/admin/artists` |
| `POST /api/v4/songs/{id}` approve flow | `/api/v2/admin/proposals/{id}/approve` |
| `GET /song?d=<legacy payload>` | still works; new shares use `/s/{short_id}` |
| `GET /songs/raw`, `/songs/dump`, `/dump` | removed |

The merged service serves `/api/v2` and `/api/v2/admin` alongside legacy compatibility routes. Legacy split-service hostnames are not part of the v2 API.

## 13. Retention

| Data | Retention |
|---|---|
| Editor session | 24 hours after last update |
| Cast session | 3 hours after last update |
| Shared song or playlist | Maximum 30 days, default 30 |
| Feedback thread and all messages | Permanently deleted 90 days after the last message, regardless of status |
| Rejected or abandoned proposal | Permanently deleted after 90 days |
| Approved proposal | Catalog data remains; proposal row deleted after 90 days |
| Inactive account | Permanently deleted with all owned user data after 365 days without activity |
| Catalog song, artist, version | Permanent unless soft-deleted by an admin |

A cleanup task runs hourly and removes expired shares, orphaned shared songs, feedback threads with no message for 90 days, old rejected proposals, and inactive accounts.

Deletion cascade:

- Deleting a thread deletes every `FeedbackMessage` in it, including user messages and admin replies.
- Deleting an account deletes owned proposals, shares, shared songs, playlists, feedback threads, and all messages. Approved catalog songs remain.
- Deleting a share deletes its shared song or playlist. A shared song referenced by another live playlist stays until that playlist expires.
- Editor session deletion cascades to songs and trash. Cast session deletion cascades to members and chat.
- User data is hard-deleted from the primary database. No soft delete and no anonymized feedback.

Deletion does not remove rows from existing backups or from mail already sent to the owner. Keep backups for a short window, for example 14 to 30 days, and delete them on schedule. If strict erasure is required, avoid sending full feedback bodies by email.

## 14. Flutter migration notes

1. Replace the SQLite download with manifest plus changes, or manifest plus paginated songs on first launch.
2. Persist `last_revision` and `catalog_version`.
3. Apply events in order. Treat upserts as replace and deletes as remove.
4. Keep user playlists, favourites, history, and custom songs when a public song is deleted. Mark missing songs instead of cascading deletes.
5. Replace `songs_category.type_id` with the `artists` array. There is no CUSTOM or OTHERS type in v2.
6. Replace flat song rows with `Song` plus `versions`. Open `default_version_id` by default. Store all versions locally.
7. Store optional fields from `metadata`. Do not assume every key exists. Ignore unknown keys.
8. Remove all lock and unlock logic. Locked songs are not migrated.
9. Use filters on `GET /catalog/songs` for language, artist, tag, tabs, tempo, and rank.
10. Use UUID strings as public catalog IDs. `legacy_id` is for debugging only.
11. Offline first-launch seed is deferred to the Flutter rewrite. Do not add a public database dump back.
12. Handle `410 resync_required` by discarding the local public catalog and doing a full snapshot.
13. Keep a separate local `custom` namespace. Public catalog sync must never delete custom songs.
14. Use the existing device ID as the account ID. Do not add a second token. Store it in app-private storage.
15. Use `POST /shares/songs` for custom songs and `POST /shares/playlists` for playlists. Open new links from `/s/{short_id}`. Keep `/song?d=` only for old links.
16. Use cast playlist endpoints to attach a shared playlist and move through it. The server tracks `current_index`.
17. Poll `GET /feedback/threads` on startup or after sending feedback to receive admin replies.
18. Offer thread deletion with `DELETE /feedback/threads/{id}`. It permanently removes the thread and all user and admin messages.
19. The Android admin panel remains. Replace the old hardcoded token with a database-backed `AdminToken`. Create one with `create_admin_token`, enter it in the app, and send it as `X-Auth-Token`. Tokens have scopes, expiry, and revocation.
20. Official catalog edits can go through `/api/v2/admin/...` or Django admin. Version bump remains Django admin only.

Editor sync remains one flat song per custom song in v2. Catalog versions are separate.

## 15. Error codes

| HTTP | `code` | Meaning |
|---|---|---|
| 400 | `validation_error` | Invalid input |
| 401 | `unauthorized` | Missing or invalid device ID or admin token |
| 403 | `forbidden` | Not a member or not an owner |
| 404 | `not_found` | Entity does not exist, including an expired share |
| 409 | `conflict` | Duplicate or state conflict |
| 410 | `resync_required` | Catalog cursor too old; full snapshot required |
| 429 | `rate_limited` | Too many submissions |
| 500 | `internal_error` | Unexpected server error |

Response shape remains `{"error": "...", "type": "..."}` with an added `code`.
