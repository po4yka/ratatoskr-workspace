# AI-archive upload path

How the Export Agent uploads an archive to Platform's Edge: one operation, one resumable transfer, bounded retries, and the
cleanup of what is abandoned. The delivery to the importer is in
[ai-archive-receipt-binding.md](ai-archive-receipt-binding.md).

## Authority

- Every prepare, open, status, chunk and finalize request needs an active `export_agent` device session of the user and
  the device that own the operation. Another user, another device, another provider or an unknown operation gets the
  same `404`. A revoked device gets `401` from the common authentication. No stored chunk changes.
- A client cannot choose the upstream listener, inject correlation headers or read the transfer of another user.

## Prepare

- `POST /v1/ai-archives/{provider}` takes `sha256` and `byte_size` and an `Idempotency-Key` of 1 to 255 characters, before
  any archive byte. It answers `202` with `operation_id`, `status` `accepted` and `upload_path`. The operation kind is
  `ai_archive.import`.
- One transaction binds the operation, the owner, the device, the provider and the declared identity. The same key and
  body return the same operation. The same key with another body is refused with `409`, and the first binding stays.
- A provider that is not ready answers `404`.
- `RATATOSKR__ARCHIVE_STAGING__MAX_ARCHIVE_BYTES` is the ceiling of one archive (default 2147483648, valid 1048576 to
  10737418240). A declared size above it answers `413` with the `payload_too_large` envelope, not retryable. A size of zero
  or less, a bad digest or a bad key stays `400`.

## Open a transfer

- `POST /v1/ai-archives/{provider}/{operation_id}/uploads` declares the size, the digest, the media type and the chunk size.
  It answers `201` with a token that starts with `rst_`. A session lives for 24 hours.
- A media type other than `application/zip` answers `400`. A size or a digest that differs from the prepared one
  answers `404`.
- A session whose `session_state` is `open` and that has not expired is replayed with its token. The same operation with
  another declaration answers `409`.
- A `failed` or expired session is replaced: the old directory is removed and a new session answers `201`. A `finalized`
  session replays its token, so that finalize returns the stored completion.
- A retry never creates another archive operation. A client that restarts with a stored operation resumes or replaces the
  transfer inside it, without a second prepare.

## Chunks, status and finalize

- `PUT /v1/ai-archives/{provider}/{operation_id}/uploads/{token}/chunks/{index}` accepts a body of up to 16777216 bytes. The
  other archive routes keep the 2 MiB default of the framework.
- A chunk whose body length differs from the declared length is refused with `400`. The same index with the same
  bytes is an idempotent replay. The same index with other bytes answers `409`, and the first chunk stays.
- Status names exactly the received indexes and counts the missing ones, so a client that lost an acknowledgement sends
  only the missing chunks.
- Finalize needs every chunk; a missing one answers `400`. Edge assembles the bytes and compares the size and the SHA-256
  with the declaration. On a mismatch it answers with the digest-mismatch outcome, sets the session to `failed` and sends
  nothing to a provider.
- Only verified bytes reach the receipt route of the operation's provider. The acceptance is not success: the operation
  ends only with the provider's terminal report. A refusal is recorded without private upstream text.
- `status`, `chunk` and `finalize` answer `404` for a token whose row is gone.

Tests: `ratatoskr-platform/crates/public-api/tests/ai_archives.rs`,
`ratatoskr-platform/crates/public-api/tests/ai_archives_reopen.rs`.

## Cleanup of the staging root

Edge runs one reaper over the staging root when an archive receiver is configured, every
`RATATOSKR__ARCHIVE_STAGING__SWEEP_INTERVAL_SECONDS` (default 300, valid 30 to 3600). One sweep handles at most 200 sessions and
200 orphan directories, oldest first.

- A transfer is removed when its `expires_at` has passed, its `session_state` is `failed`, it is `finalized`
  with a directory left over, or its operation has been terminal for more than 600 seconds. The directory goes first
  and the row second, so a failure leaves the row for the next sweep.
- A row that is open, unexpired and owned by a non-terminal operation is never touched.
- An orphan is a directory named `rst_*` without a transfer row and older than 3600 seconds. Stray `.readiness-*` files
  older than that go too.
- The sweep never follows a symbolic link, never leaves the staging root, and removes only names that match the token
  grammar.
- Each sweep checks again that the root is writable and that the free space of the volume is at least twice
  `archive_staging.max_archive_bytes`. It sets the `archive_staging` check of `/health/ready` to the result, both ways.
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
