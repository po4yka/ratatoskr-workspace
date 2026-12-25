# AI-archive upload path

How the Export Agent or a browser session uploads an export of ChatGPT or Claude to Platform's Edge: one operation, one resumable transfer, bounded retries, and the
cleanup of what is abandoned. The delivery to the importer is in
[ai-archive-receipt-binding.md](ai-archive-receipt-binding.md).

## Authority

- Every prepare, open, status, chunk and finalize request needs an active `export_agent` device session or a browser session
  of the user. The sessions of the other devices, the Mini App and an API token get the `404` of an unknown provider. A
  deploy command gets `403` and a site owner `401` from the common authentication.
- An archive from an agent belongs to its device. One from a browser belongs to the user, so another browser session of the
  same user can go on with it. Neither of the two sees the transfers of the other.
- Another user, another device, another provider or an unknown operation gets the same `404`. A revoked device gets `401`
  from the common authentication. No stored chunk changes.
- The web client offers the upload only with the capability `ai_archives.chatgpt` or `ai_archives.claude`, which is present
  while the whole path to that importer is ready and the caller may upload.
- A client cannot choose the upstream listener, inject correlation headers or read the transfer of another user.

## Prepare

- `POST /v1/ai-archives/{provider}` takes `sha256` and `byte_size` and an `Idempotency-Key` of 1 to 255 characters, before
  any archive byte. It answers `202` with `operation_id`, `status` `accepted` and `upload_path`. The operation kind is
  `ai_archive.import`.
- One transaction binds the operation, the owner, the device of an agent, the provider and the declared identity. The same
  key and body return the same operation. The same key with another body is refused with `409`, and the first binding stays.
- A key belongs to the kind of caller that used it first. An agent gets `409` for the key of a browser, and the other way
  round. The agent makes its key as `ratatoskr-export-agent/sha256/<sha256>`, and the web client as `<provider>:<sha256>`, so
  a page that was closed goes on when the user chooses the same file again.
- The key is known for 24 hours. A later repeat is a new operation with its own upload.
- A provider that is not ready answers `404`.
- `RATATOSKR__ARCHIVE_STAGING__MAX_ARCHIVE_BYTES` is the ceiling of one archive (default 10737418240, valid 1048576 to
  10737418240). A declared size above it answers `413` with the `payload_too_large` envelope, not retryable. A size of zero
  or less, a bad digest or a bad key stays `400`.
- When the staging volume has no room for the archive, the answer is `503` with `platform.ai_archive.storage_full`, retryable,
  and nothing is created. Room means twice the declared size, for the chunks and the copy of the importer, the same for each
  other live transfer, and a reserve of 1 GiB. An open has the same check.

## Open a transfer

- `POST /v1/ai-archives/{provider}/{operation_id}/uploads` declares the size, the digest, the media type and the chunk size.
  It answers `201` with a token that starts with `rst_`.
- A session lives for 24 hours from the open, and each newly stored chunk gives it 24 hours again, up to 7 days after the
  open. The operation stays open while its session lives. When the session has expired and nobody reported for a day, the
  operation ends as `failed` with `platform.operation.stale`.
- A media type other than `application/zip` answers `400`. A size or a digest that differs from the prepared one
  answers `404`.
- A session whose `session_state` is `open` and that has not expired is replayed with its token. The same operation with
  another declaration answers `409`.
- A `failed` or expired session is replaced: the old directory is removed and a new session answers `201`. A `finalized`
  session replays its token, so that finalize returns the stored completion.
- An operation that has ended opens no new session: `409` with `platform.ai_archive.cancelled` for a cancelled one and
  `409` with `platform.ai_archive.ended` for every other end, both not retryable. The operation says how it ended, and the
  archive needs a new preparation.
- A retry never creates another archive operation. A client that restarts with a stored operation resumes or replaces the
  transfer inside it, without a second prepare.

## Chunks, status and finalize

- `PUT /v1/ai-archives/{provider}/{operation_id}/uploads/{token}/chunks/{index}` accepts a body of up to 16777216 bytes. The
  other archive routes keep the 2 MiB default of the framework.
- A chunk whose body length differs from the declared length is refused with `400`. The same index with the same
  bytes is an idempotent replay. The same index with other bytes answers `409`, and the first chunk stays.
- Every request counts toward the request limit of the user, `public.actor_requests_per_minute` (default 120), which all
  sessions of the user share. A chunk above it answers `429` with `Retry-After` and stores nothing, and the client sends
  the same chunk again after that time.
- Status names exactly the received indexes and counts the missing ones, so a client that lost an acknowledgement sends
  only the missing chunks.
- Finalize needs every chunk; a missing one answers `400`. Edge assembles the bytes and compares the size and the SHA-256
  with the declaration. On a mismatch it answers with the digest-mismatch outcome, sets the session to `failed` and sends
  nothing to a provider.
- Finalize starts the delivery to the importer or joins the one that runs. The delivery does not depend on the connection of
  the device. While it runs, the answer is `503` with `platform.ai_archive.finalize_running`, retryable, after 30 seconds at most,
  and the device asks again. After a success the same receipt is returned for 24 hours.
- Only verified bytes reach the receipt route of the operation's provider. The acceptance is not success: the operation
  ends only with the provider's terminal report. A refusal is recorded without private upstream text.
- `status`, `chunk` and `finalize` answer `404` for a token whose row is gone.

## Cancel

- Until the delivery starts, a cancel of the operation ends it as `cancelled` at once and removes the upload. The device then
  gets `409` with `platform.ai_archive.cancelled` for an open, a chunk, a status read and a finalize, and stops.
- After the start of the delivery the importer decides. `ratatoskr-chatgpt` and `ratatoskr-claude` stop an import until its
  commit. A cancelled import leaves the raw archive in the service and nothing else.
- The member `cancellable` of the operation says what is possible now. The same archive can be sent again under a new key.

Tests: `ratatoskr-platform/crates/public-api/tests/ai_archives.rs`,
`ratatoskr-platform/crates/public-api/tests/ai_archives_reopen.rs`,
`ratatoskr-platform/crates/public-api/tests/archive_deliveries.rs`,
`ratatoskr-platform/crates/public-api/tests/archive_staging_room.rs`.

## Data Exports of Instagram and Threads

A user uploads the official Data Export of Instagram or Threads in the same way with `POST /v1/social-exports/{provider}` and
the routes below it. Only this differs:

- A browser session, a phone or the browser extension sends it. The export belongs to the user and not to a device.
- A client offers the upload only for a provider whose capability `social_exports.instagram` or `social_exports.threads` is
  present.
- The client makes the idempotency key from the provider and the digest, so the same file goes on after a closed page.
- An export has at most 536870912 bytes. On `413` with `platform.social_export.too_large` the client tells the user to export only
  the saved posts, as JSON.
- The codes start with `platform.social_export.` instead of `platform.ai_archive.`. `409` with `ended` or `cancelled` is not
  repeated with the same key.
- After the start of the delivery nothing stops the import.

Tests: `ratatoskr-platform/crates/public-api/tests/social_exports.rs`.

## Cleanup of the staging root

Edge runs one reaper over the staging root when an archive receiver, a Data Export receiver or a root for captured files is
configured, every
`RATATOSKR__ARCHIVE_STAGING__SWEEP_INTERVAL_SECONDS` (default 300, valid 30 to 3600). One sweep handles at most 200 sessions and
200 orphan directories, oldest first.

- A transfer is removed when its `expires_at` has passed, its `session_state` is `failed`, or it is `open` and its operation
  has been terminal for more than 600 seconds. The directory goes first and the row second, so a failure leaves the row
  for the next sweep. A `finalized` row stays until it expires.
- A row that is open, unexpired and owned by a non-terminal operation is never touched, and neither is one whose delivery
  runs.
- An orphan is a directory named `rst_*` without a transfer row or with a `finalized` one, older than 3600 seconds. Stray
  `.readiness-*` files older than that go too.
- The sweep never follows a symbolic link, never leaves the staging root, and removes only names that match the token
  grammar.
- Each sweep checks again that the root is writable and that the volume has the reserve of 1 GiB free. It sets the `archive_staging` check of `/health/ready` to the result, both ways.
- The operator listener exports `platform_archive_staging_removed_total` with a `reason` of `expired`, `failed`,
  `finalized`, `terminal` or `orphan`, and the gauges `platform_archive_staging_oldest_directory_age_seconds` and
  `platform_archive_staging_directories`.

Tests: `ratatoskr-platform/crates/public-api/tests/archive_staging_reaper.rs`,
`ratatoskr-platform/crates/public-api/tests/archive_staging_watch.rs`.

## How the Export Agent reads an answer

| Route | Status | Meaning |
|---|---|---|
| any | 401 with `platform.auth.unauthenticated` | the pairing is lost |
| any | any other 401 | retryable, never removes the pairing |
| any | 403, 413 | permanent, never retried |
| any | 409 with `platform.ai_archive.cancelled` | the import is cancelled; only a new upload of the user goes on |
| open | 409 with `platform.ai_archive.ended` | the operation is over |
| prepare, open | 503 with `platform.ai_archive.storage_full` | retryable: the server has no room now |
| prepare, open | 400, 409, 422 | permanent |
| prepare, open | 404 | retryable, counts toward the attempt limit |
| status, chunk, finalize | 404 | the session expired: reopen the transfer |
| chunk, finalize | 400 | retryable: the next attempt reconciles through status |

- The rows of the table come first. For every other answer the `retryable` member of a parsed error envelope decides.
  Without one, 408, 429 and 5xx are retryable and another 4xx is permanent.
- Every retryable answer honours `Retry-After`.
- A reopen clears the stored token and the acknowledged chunks and uses a new `Idempotency-Key`. An entry reopens at most 3
  times, counted in its checkpoint, and the fourth fails it.
- Consecutive retryable failures have a limit of 24 attempts, with delays that double from 5 seconds to at most 3600
  seconds. The 25th stops the entry with the reason `retries_exhausted`, which the menu shows.

Tests: `ratatoskr-export-agent/Tests/AgentCoreTests/PlatformArchiveStatusClassificationTests.swift`,
`ratatoskr-export-agent/Tests/AgentCoreTests/PlatformArchiveSessionReopenTests.swift`,
`ratatoskr-export-agent/Tests/AgentCoreTests/UploadRetryBoundTests.swift`. The native smoke does not run the Swift client.
