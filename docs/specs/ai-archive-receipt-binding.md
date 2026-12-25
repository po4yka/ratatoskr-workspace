# AI-archive receipt binding

How Platform's Edge delivers a verified archive to the ChatGPT or the Claude importer on one host, and how the importer
reports the result. "Receiver" means the receipt side of an importer. The upload from the device to Edge is in
[ai-archive-upload-path.md](ai-archive-upload-path.md).

## The request

After a client finalizes an upload, Edge sends `POST http://127.0.0.1:{8096|8097}/v1/ai-archives/receipt`, to ChatGPT on
8096 and to Claude on 8097.

- `Content-Type` is exactly `application/zip`, without parameters. `Content-Length` equals the declared byte size.
- Edge mints these claims:

| Header | Value |
|---|---|
| `x-ratatoskr-user-id` | UUID |
| `x-ratatoskr-device-id` | UUID, only when a paired device uploaded the archive |
| `x-correlation-id` | 1 to 200 characters |
| `x-ratatoskr-operation-id` | UUID |
| `x-ratatoskr-archive-sha256` | 64 lowercase hexadecimal characters |
| `x-ratatoskr-archive-byte-size` | a decimal integer above zero |

- A receiver accepts a request without the device claim, which is one from a browser session. The claim never decides
  ownership: the owner of the archive is the user claim.
- The request carries no `Authorization` header and no `Cookie`.
- The body is the raw archive, streamed from the verified staging file in 64 KiB frames. Edge never buffers it whole.
- The path, the media type and the six header names are constants of
  `ratatoskr_ai_archive_contracts::platform_receipt`. Platform and both receivers import them and do not restate them.
- The client-facing chunk route stays `PUT`.

## The answer

- A receiver answers `202 Accepted` with an empty body. Edge ignores the upstream body and returns the stored completion.
- Every refusal is `application/json` with an error envelope that has a non-empty code and `retryable: false`. Edge
  replaces any other response with `edge.upstream_invalid_response`. `<provider>` is `chatgpt` or `claude`:

| Status | Code | Cause |
|---|---|---|
| 400 | `<provider>.request.invalid` | The media type is missing or is not `application/zip`, compared as the header value (`application/octet-stream` is refused), or a declared identity disagrees with the bytes. |
| 401 | `<provider>.auth.unauthenticated` | A claim other than the device claim is missing, a claim is malformed, or an `Authorization` header is present. |
| 403 | `<provider>.account.unmapped` | `RATATOSKR__RECEIPT__PLATFORM_ACCOUNTS` does not map the Platform user. The message is `This user is not set up for archive import.` |
| 405 | `<provider>.request.method_not_allowed` | Another method, such as `GET`. The answer carries `Allow: POST`. |
| 413 | `<provider>.request.too_large` | The archive is above the receiver's limit. |
| 500 | `<provider>.server.internal` | An internal failure. |

- A receiver checks the operation, digest and size claims against the bytes that it received. It keeps one raw archive
  identity, runs its import and its completeness check, and publishes one terminal report for the operation.
- A second delivery of the same operation and the same bytes gets the earlier acceptance. It duplicates no raw storage, no
  imported entity and no report.
- Both receivers create the mapped account in the receipt transaction on first use, so no operator inserts one. Claude
  runs `insert into claude_archive.accounts (account_id, external_account_id) values ($1, 'platform-account:' || $1) on conflict (account_id) do nothing`.
  The tenant-token path of Claude still requires an existing account or organization.
- Every refused receipt and every import that failed permanently is logged at WARN with a closed class, such as
  `unmapped_account`, and the operation or run identifier. The log never holds an archive path, a name or content.

Tests: `ratatoskr-platform/crates/public-api/tests/ai_archives_receipt.rs`,
`ratatoskr-chatgpt/crates/chatgpt-archive/tests/receipt_http.rs`,
`ratatoskr-claude/services/claude-archive/tests/boot.rs`,
`ratatoskr-claude/crates/claude-archive/tests/platform_account.rs`.

## When a delivery fails

- A permanent refusal, a `4xx` other than `408` and `429`, ends the delivery in the same request. The transfer session
  becomes `failed`, and the operation is recorded `failed` with `platform.ai_archive.delivery_failed` at stage
  `delivery`, retryable. The staging directory is removed, and a leak is logged. The client gets the receiver's refusal unchanged.
- A `5xx`, a timeout or the mapped 502 leaves the session open and the operation `accepted`. The client gets 502 or 503,
  and the same finalize succeeds after the receiver is back.
- Edge maps an upstream `401` or `407` to `UpstreamInvalidResponse` (`502`, `edge.upstream_invalid_response`), on every
  gateway route and on the receipt. It logs only the class `upstream_unauthenticated` and the route name. Edge
  authenticated the device before it forwarded, so such an answer is a deployment or contract fault and never the
  device's.
- The Export Agent counts a `401` as a rejected credential only when its body is an `ErrorEnvelope` with the code
  `platform.auth.unauthenticated`. Any other 401 is `unavailable` and never removes the pairing. A `403` on a finalize is
  a permanent failure that needs the user's attention, and the device's session stays valid.

Tests: `ratatoskr-platform/crates/public-api/tests/gateway.rs`,
`ratatoskr-export-agent/Tests/AgentCoreTests/PlatformUnauthenticatedVerdictTests.swift`.

## Listeners and the capability document

- Each importer binds the receipt and the capability document on a loopback listener of its own,
  `RATATOSKR__RECEIPT__LISTEN_ADDRESS`, by default `127.0.0.1:8096` for ChatGPT and `127.0.0.1:8097` for Claude. A
  configuration that gives the operator listener the same address is refused at start with a typed error.
- `POST /v1/ai-archives/receipt` and `GET /v1/capabilities` exist only on the receipt listener, and only while the database
  and the staging root are configured. That listener answers `404` for `/metrics`, `/health/*` and `/version`.
- The operator listener, `127.0.0.1:9085` for ChatGPT and `127.0.0.1:9086` for Claude, serves those three and answers `404`
  for the receipt and the capability document.
- `GET /v1/capabilities` needs no header and no claim. It answers `200` with `application/json`, at most 65536 bytes:
  `{"service":"chatgpt"|"claude","capabilities":["ai_archive.receipt"]}`. `service` equals the name of the Edge route, and
  the document equals `receipt_capability_document` for that service.
- The capability probe is the only loopback route without the minted claims, because it carries no tenant data. GitHub
  serves its own document in the same way, and its `POST /v1/gh/repositories/preview` still requires the claim.

Tests: `ratatoskr-chatgpt/services/chatgpt-archive/tests/boot.rs`,
`ratatoskr-chatgpt/crates/chatgpt-archive/tests/config.rs`,
`ratatoskr-claude/crates/claude-archive/tests/config.rs`.

## Readiness

- Edge treats a provider as ready to receive only when its last probe is fresh and the document passes
  `is_receipt_capability_document`: `service` is the expected route name and `capabilities` holds `ai_archive.receipt`.
  Further capabilities and members are tolerated.
- Edge advertises and accepts a provider's archive route only while the staging root, the provider's receiver and
  Edge's own consumer of that provider's reports are all ready. When Claude is down, Edge refuses a new Claude
  preparation, and ChatGPT keeps working.
- The four receiver and report checks appear on Edge's `/health/ready`, but they do not take Edge out of rotation.
- The readiness of an importer covers its database, its raw archive store, its import worker and its authenticated report publisher. An
  importer that cannot authenticate to the bus is not ready. Edge does not read that readiness: it reads the
  capability document only.

Tests: `ratatoskr-platform/crates/public-api/tests/capabilities.rs`,
`ratatoskr-platform/services/edge/tests/boot_receivers.rs`.

## Reports

- ChatGPT and Claude use separate bus identities. ChatGPT reports only on `evt.ai-archive.chatgpt.operation.reported.v1` and
  Claude only on `evt.ai-archive.claude.operation.reported.v1`. Both subjects carry the unchanged
  `platform.operation.reported.v1` envelope. The broker denies a publish on the other provider's subject and
  refuses an importer without its credential.
- Platform applies a report only when the subject and the envelope producer match the provider that the operation is bound
  to, and the envelope tenant is the operation's owner.
- `partially_succeeded` needs a warning or an error, `failed` needs an error, and `succeeded` allows no error. The shared
  check is `OperationReported::validate`. Platform records an invalid report in its inbox as rejected and
  leaves the status of the operation unchanged.
- For an archive that is not complete, a receiver reports `partially_succeeded` with exactly one warning of the code
  `ai_archive.import.incomplete` and the message `The archive was imported, but it is not complete.`, no field path and
  no error.
- A receiver never truncates or splits a conversation. A fact whose envelope is larger than
  `RATATOSKR__RECEIPT__MAX_EVENT_BYTES` (default 8000000, valid 65536 to 8388608) is not enqueued. The terminal report, built
  in the transaction that projects the facts, is then `partially_succeeded` with one warning
  `ai_archive.facts.too_large`, beside `ai_archive.import.incomplete` when that applies too. The facts that fit are published.
- A second upload of bytes that already failed permanently ends `failed` at once. `process_pending_once` also selects a
  `failed` run that has a bound operation without a sent report, and enqueues the same failure:
  `<provider>.archive.invalid`, not retryable.

Tests: `ratatoskr-platform/crates/operations/tests/report_authority.rs`,
`ratatoskr-contracts/crates/operation-contracts/tests/reported.rs`,
`ratatoskr-claude/crates/claude-archive/tests/fact_size_guard.rs`,
`ratatoskr-claude/crates/claude-archive/tests/import_failure.rs`,
`ratatoskr-chatgpt/crates/chatgpt-archive/tests/contract_projection.rs`, and flow F1 of `integration/native/run.sh`.
