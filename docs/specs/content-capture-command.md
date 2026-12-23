# Content capture

How a URL or a Telegram PDF becomes a document: the one capture command, Platform's blob route, the Extractor's work on a blob, and what
the Telegram bot sends and answers.

## The command

- `content.capture.requested.v1` is a `CommandEnvelope` on `cmd.content.capture.requested.v1`. `ratatoskr-platform` publishes it for
  `POST /v1/captures`, `POST /v1/captures/blobs` and the webhook adapter, and `ratatoskr-x` for a linked article. The Extractor consumes it.
- The envelope has a UUIDv7 `command_id`, the aggregate `operation:<operation_id>`, a required tenant `user:<uuid>`, the
  issue time and the current schema version.
- The payload is exactly one of `{operation_id, idempotency_key, url}` and `{operation_id, idempotency_key, blob}`. Both the
  deserializer and the generated schema refuse a payload with both members or with neither.
- `idempotency_key` is the sha256 digest of the caller's idempotency string; for X, of the capture identifier. `url` is an `http` or `https`
  string of at most 2048 characters. `blob` is a `BlobRef` with a sha256 digest.
- The Extractor takes the operation from `payload.operation_id`. A command that it cannot decode, that has the wrong
  producer, or whose `aggregate_id` disagrees is permanently invalid: it is acknowledged, counted as `rejected` and never
  processed or delivered again.

Tests: `ratatoskr-contracts/crates/document-contracts/tests/capture_command.rs`.

## The blob route of Platform

`POST /v1/captures/blobs` takes a body `{"blob": <BlobRef>}`. Other members, such as `origin`, are ignored.

| Answer | When |
|---|---|
| `202` with `{"operation_id":"<uuid>","status":"accepted"}` | accepted |
| `400 platform.request.idempotency_key_required` | `Idempotency-Key` is not 1 to 255 characters |
| `400 platform.request.invalid` | the body does not parse, the digest is not `sha256`, or the length is not 1 to 52428800 bytes, the PDF limit of the Extractor |
| `403 platform.auth.forbidden` | the session is not of the Telegram mini app, or the owner of the blob is not `ratatoskr-telegram` |
| `401`, `409`, `429`, `504` | as for `POST /v1/captures` |

- One transaction reserves the key, creates the operation of kind `content.capture.submit`, enqueues the command and writes the
  audit entry. The same blob with the same key replays the first operation and enqueues no second command.
- Platform does not judge whether the media type can be extracted.
- The blob store is shared between users and addressed by content. The guard is therefore the Telegram session kind, the allowed owner and
  the 256-bit digest, which cannot be guessed. This risk remains.

Tests: `ratatoskr-platform/crates/public-api/tests/capture_blobs.rs`.

## The Extractor and a blob

- The Extractor reads the Telegram root `RATATOSKR__BLOBS__TELEGRAM_ROOT`, an absolute path with the default
  `/mnt/nvme/ratatoskr/blobs/ratatoskr-telegram`. The path need not exist at start.
- It checks owner, sha256, length and a fresh hash, and copies the bytes into its own store with the same digest. It never writes, renames or
  deletes in the Telegram root. [blob-references.md](blob-references.md) has the general rules.
- It extracts only `application/pdf`, and publishes `content.document.extracted.v1` with a raw reference that it owns itself.
- A failed run is not retryable and has one class: `blob_owner`, `blob_missing`, `blob_mismatch`, `blob_unreadable`,
  `unsupported_media`, `pdf_encrypted`, `pdf_no_text_layer` or `parse`. `blob_unreadable` also stands for a missing read group on the host.
- The source has the kind `blob`, the address `urn:ratatoskr:blob:sha256:<hex>` and the host `ratatoskr-telegram`. URL normalization and the address policy
  do not apply. The same user with the same PDF reuses the source and starts a new run.

Tests: `ratatoskr-extractor/services/extractor/tests/blob_pdf_pipeline.rs`.

## What Telegram sends

- An `application/pdf` document goes to `POST /v1/captures/blobs` with the blob reference and an optional `origin`. A URL goes to `POST /v1/captures`.
  Both carry an `Idempotency-Key`.
- The key is `hex(sha256("capture.v2|" || sender id || "|" || route path || "|" || exact request body bytes))`, from the same path and body that are
  sent. The same body thus replays its operation. The same PDF forwarded, or with another media type, is a second operation
  over the same content.
- A conflict from Platform is transient: it is retried within the limit of retries, and then answered as unavailable.
- When Platform answers that the session is not authenticated, Telegram drops the cached credential if it is still the current one, exchanges a new
  session and tries once more. A second `401` is a permanent refusal.

Tests: `ratatoskr-telegram/services/webhook/tests/capture_submission/mod.rs`,
`ratatoskr-telegram/services/webhook/tests/capture_identity/mod.rs`, and flow F3 of `integration/native/run.sh`.

## What Telegram answers

| Situation | Title of the reply |
|---|---|
| a photo, another document type or any other attachment | "Unsupported attachment", with "Send a PDF document with a text layer; images, video, voice, and audio are not supported yet." |
| a PDF above the size limit | "Attachment too large", with the limit in bytes |
| the submission retries are used up | "Ratatoskr is temporarily unavailable" |
| Platform refuses permanently | "Could not save this item" |
| the file could not be fetched, stored or typed | "Could not read the attachment" |

- Nothing is submitted for an unsupported attachment. Images stay refused until there is text recognition and an image block in the
  document model.
- The reply is static, and one is enqueued before the update is settled as failed. The update stays failed when the reply cannot be
  enqueued. A pending Platform projection keeps its retry path and gets no reply.

Tests: `ratatoskr-telegram/services/webhook/tests/capture_attachments/mod.rs`,
`ratatoskr-telegram/services/webhook/tests/capture_failures/mod.rs`.

## Telegram and Edge

- The defaults and the examples are `RATATOSKR__PLATFORM__AUDIENCE=edge`, the fixed audience of Edge, and
  `RATATOSKR__PLATFORM__BASE_URL=http://127.0.0.1:8080`.
- After each token exchange Telegram stores the pair of Telegram user and Platform user in `telegram.identities`, so that a notification finds a
  chat. A changed pair overwrites, and a missing identity row is no error.
- The acknowledgement wait of the notification bus must be 30 seconds, the value of the durable `ratatoskr_telegram_notifications`. The dispatcher refuses any
  other value with a message that names Edge's fixed durable. The harness compares `NOTIFICATION_ACK_WAIT_SECONDS` with Edge's table.
- Progress comes from `GET /v1/operations/{id}/events` over a client of its own. Its connect timeout is the configured Platform timeout,
  its read timeout `PLATFORM_STREAM_IDLE_TIMEOUT` is 45 seconds (three of Platform's 15 second keep-alives), and it has no
  total timeout.
- A stream without a byte for 45 seconds ends as a clean close, and the client resumes with `Last-Event-ID`. All other calls to Platform keep the
  timeout for the whole call, and so does the file download from the Bot API.

Tests: `ratatoskr-telegram/services/webhook/tests/deployment_profile.rs`,
`ratatoskr-telegram/crates/core/tests/notification_config.rs`,
`ratatoskr-telegram/crates/platform-api/tests/stream_timeouts.rs`,
`ratatoskr-telegram/services/dispatcher/tests/follow/slow_stream.rs`,
`harness/crates/workspace-core/tests/bus_durables.rs`.
