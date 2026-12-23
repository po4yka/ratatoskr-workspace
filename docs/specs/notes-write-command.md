# Notes write command

How a client asks Ratatoskr to change a file in a connected Obsidian vault, what every write must name, and what
happens when the vault changed first. Edge accepts a write, `ratatoskr-notes` checks it, and
[notes-write-delivery](notes-write-delivery.md) describes how it reaches the vault.

## Edge routes

| Route | Body | Operation kind |
|---|---|---|
| `POST /v1/notes/connections/{connection_id}/writes` | one operation of `notes/write-request.v1` | `notes.file.write` |
| `POST /v1/notes/conflicts/{conflict_id}/resolution` | `connection_id`, `choice`, and `blob` for `custom` | `notes.file.write` |
| `PUT /v1/notes/connections/{connection_id}/write-mode` (class `control`) | `{"write_mode":"on"\|"off"}` | `notes.connection.write_mode` |

- Each needs an authenticated session and an `Idempotency-Key` of 1 to 255 characters. A device credential gets
  403. A missing key gets 400 `platform.request.idempotency_key_required`, and a body that fails its contract
  400 `platform.request.invalid`. Neither creates an operation or a command.
- For the two write routes, one transaction reserves the key, creates the operation and enqueues the command with
  the user as tenant and the origin `platform`. The answer is 202 with the operation id.
- One key names one write across both write routes. The key with another request gets 409
  `platform.request.idempotency_conflict`. The same request again replays its answer.

Tests: `crates/public-api/tests/notes_writes.rs` in `ratatoskr-platform`.

## The command

- `notes.file.write_requested.v1` is a `CommandEnvelope` on `cmd.notes.file.write_requested.v1`. Only
  `ratatoskr-platform` produces it, and only `ratatoskr-notes` consumes it.
- The envelope has a UUIDv7 `command_id`, the aggregate `operation:<operation_id>`, the tenant `user:<uuid>` and the
  schema version. The payload has `operation_id`, `idempotency_key` (a sha256 digest), `connection_id`, `origin` and
  exactly one operation.
- `origin` is `platform`, or `site:<site id>` for a write from a site. Any other value is refused. Notes records it
  and repeats it in a conflict that the write raises.

| Operation | Required fields |
|---|---|
| `create` | path, `blob` |
| `update` | path, `base_hash`, `blob` |
| `rename`, `move` | path, `base_hash`, target path |
| `delete` | path, `base_hash` |
| `set_property` | path, `base_hash`, frontmatter key, and the value as `blob` or the instruction to remove the key |
| `resolve_conflict` | conflict id, choice, and `blob` exactly when the choice is `custom`; no `base_hash` |

A missing required field, or a `blob` with another choice than `custom`, is refused.

## Paths

- A path and a target path are relative to the vault root. A path is refused when it is absolute, has a `..`
  segment, a control character or a colon, has a segment that ends in a dot or an ASCII space, or has `.obsidian`
  in any letter case as its first segment.
- `.obsidian-archive/Plan.md`, `Notes 2026/Plan.md` and `Notes.v1/Plan.md` are allowed.
- The Rust parser and the generated JSON Schema both enforce this, so a name works on every vault adapter.

## Content

- Content is a `BlobRef` owned by `ratatoskr-notes` with its SHA-256. The caller uploads the bytes first through
  `/v1/notes/connections/{connection_id}/blobs`. A property value is a `BlobRef` with the media type
  `application/json`.
- Inline content and an inline property value are refused. No byte of a note enters the outbox of Edge or
  JetStream.
- When notes does not hold the bytes, the operation fails with `notes.write.content_missing`.

Tests: `crates/notes-contracts/tests/write_request.rs`, `tools/contractsc/tests/live_message_types.rs` in
`ratatoskr-contracts`; `services/notes/tests/write_content.rs` in `ratatoskr-notes`.

## Authority and write mode

- Notes checks that the tenant owns the connection or the conflict. A foreign and a missing connection both fail
  with `notes.connection.not_found`, so nothing tells whether it exists.
- Every connection starts with write mode off. A write then fails with `notes.write.disabled`.
- Edge proxies the write-mode route to notes and answers 202 with the operation, which notes reports. A foreign
  connection fails it with `notes.connection.not_found`, and the mode does not change.
- Turning the mode off fails every write that was not delivered with `notes.write.disabled`. On `sync`, that includes
  a delivered write that is not in the working tree yet. Any other delivered write can still finish.
- None of these failures changes a revision.
- The same `idempotency_key` and `connection_id` with the same payload queues nothing and reports the earlier
  outcome again. With another payload the command is permanently invalid and changes nothing.

Tests: `services/notes/tests/write_authority.rs`, `services/notes/tests/write_mode.rs`,
`services/notes/tests/write_idempotency.rs` in `ratatoskr-notes`.

## Queue and base check

- Writes to one file run one at a time, in the order of acceptance. A write reaches the head only after the one
  before it was acknowledged or failed. So a second edit can name the hash that the first will produce.
- At the head, notes compares `base_hash` with the current revision. On a match it delivers the write. On a mismatch
  it raises a conflict, keeps the writer's content only as the writer's side, and does not change the current
  revision.
- A `create` needs a path that no live file has after NFC and case folding; a `rename` and a `move` need such a
  target. Otherwise the outcome is a conflict.
- The new revision becomes current, and exactly one `evt.notes.file.changed.v1` names it, only after the channel
  acknowledged the write. Before that, no event and no read of the current file shows it.

Tests: `services/notes/tests/write_queue.rs`, `services/notes/tests/write_base_hash.rs`,
`services/notes/tests/write_pending.rs` in `ratatoskr-notes`.

## What the operation reports

Notes reports through `evt.platform.operation.reported.v1`.

| Status | Detail |
|---|---|
| `running` | the stage `queued`, then `awaiting_device` (`plugin`, `cli`) or `awaiting_obsidian` (`sync`) |
| `succeeded` | the new revision hash |
| `failed` | a typed error. A conflict is the non-retryable `notes.write.conflict` with the conflict id |

Tests: `services/notes/tests/write_operation.rs` in `ratatoskr-notes`.

## Conflicts

- `evt.notes.conflict.raised.v1` (contract `notes/conflict.v1`) names the conflict id, the connection id, the path,
  the origin, the base hash of the writer, the current revision hash and the hash of the writer's content. It
  never carries file content.
- For a write group it also has the optional `stale_paths`: every stale file, with `path` equal to the first.
  `GET /v1/notes/conflicts/{conflict_id}` returns the same list. These are private paths and stay in the
  owner-scoped event. An event without the list omits the field, and consumers accept both forms.
- A Markdown or plain-text conflict whose base revision is still stored carries a three-way merge proposal: the
  hash of the merged content, and whether hunks overlap. Each side must be UTF-8 of at most 1 MiB and 20 000
  lines. Any other file has no proposal. Notes never applies a proposal on its own.
- A conflict stays open until a `resolve_conflict` names `keep_current`, `keep_writer`, `accept_merge` or `custom`.
  `accept_merge` without a proposal is refused.
- A resolution is queued and checked like any other write, against the current revision that the conflict
  recorded. When the vault changed again, a second conflict is raised and nothing is overwritten.
- After the acknowledgement, notes publishes `evt.notes.conflict.resolved.v1` with the conflict id and the
  resulting revision hash.

Tests: `services/notes/tests/conflict_merge.rs`, `services/notes/tests/link_rewrite_atomic.rs` in `ratatoskr-notes`;
`crates/notes-contracts/tests/conflict.rs` in `ratatoskr-contracts`; `crates/operations/tests/notes_conflicts.rs` in
`ratatoskr-platform`.
