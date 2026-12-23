# Deletion delivery across the fleet

How a deletion in a producer reliably removes the derived data in Knowledge and the published copy on the bus. The deletion facts are
`ai_archive.subject.tombstoned.v1` from ChatGPT and Claude, and `social.source.removed.v1` from X, Instagram and Threads.

## Knowledge acknowledges

- Knowledge publishes `evt.knowledge.deletion.acknowledged.v1` (event `knowledge.deletion.acknowledged.v1`, payload
  `KnowledgeDeletionAcknowledged`) once for each delivery of a deletion fact that it applied, that repeats an applied one,
  or that it refuses as `foreign_subject`. "Applied" means that the rows are deleted and the pending blobs are collected in
  the same handler pass.
- The payload holds the acknowledged event identifier, the family (`ai_archive` or `social`), the owner, the subject, the
  outcome (`applied` or `refused`), a refusal exactly when the outcome is `refused`, and the time.
- The envelope producer is `ratatoskr-knowledge`, the tenant is the owner, the aggregate is the subject, the correlation is
  the one of the acknowledged envelope, and the causation is `event:<acknowledged_event_id>`.
- A subject of another tenant is refused, and that tenant's data stays untouched.
- A delivery that Knowledge rejects for another reason (it cannot be decoded, has the wrong producer or no tenant) is not
  attributable and gets no acknowledgement.
- A repeat of an acknowledged fact queues the acknowledgement again when the earlier one is more than a minute old. An
  acknowledgement that the stream dropped is thus produced again after a resend.
- Each producer reads acknowledgements on a durable of its own, `ratatoskr_<service>_deletion_acks`. Edge provisions it with the
  30 second acknowledgement wait. No producer may read the durable of another one.

Tests: `ratatoskr-knowledge/services/knowledge/tests/ingest_bus/deletion_ack.rs`,
`ratatoskr-contracts/crates/operation-contracts/tests/deletion_ack.rs`.

## Producers send again until acknowledged

- The five producers keep the outbox row of a deletion fact after the broker accepted it, with `acknowledged_at`, `ack_outcome`
  (`applied` or `refused`), `resend_count` and `next_resend_at`. No deletion path removes an unacknowledged row.
- When `next_resend_at` has passed without an acknowledgement, the producer publishes the stored envelope bytes again,
  unchanged, with the same event identifier and `Nats-Msg-Id`. The next wait is
  `least(resend_after * 2^resend_count, resend_cap)`.
- Only a set `acknowledged_at` stops the resend. A `refused` outcome sets it too, logs an ERROR and raises
  the refusal counter. The data stays in Knowledge for an operator to inspect.

| Key | Default | Valid |
|---|---|---|
| `RATATOSKR__TOMBSTONE__RESEND_AFTER_SECONDS` | 600 | 30 to 86400 |
| `RATATOSKR__TOMBSTONE__RESEND_CAP_SECONDS` | 21600 | at least the first key, at most 604800 |

- Each service documents both keys in its configuration example. The events stream collapses a repeated `Nats-Msg-Id` inside
  120 seconds, so a sooner resend does nothing at the broker. A test that needs a second copy sets at least 150.
- The operator listener exports `<prefix>_tombstone_refused_total`, `<prefix>_unacknowledged_tombstones` and
  `<prefix>_oldest_unacknowledged_tombstone_age_seconds`. The prefix is `chatgpt_archive`, `claude_archive`, `x`, `instagram` or
  `threads`. Readiness does not depend on them, so a Knowledge outage does not make a producer unready.

Tests: `ratatoskr-chatgpt/crates/chatgpt-archive/tests/tombstone_resend.rs`,
`ratatoskr-claude/services/claude-archive/tests/tombstone_ack_broker.rs`, `ratatoskr-x/services/x/tests/deletion_acks.rs`,
`ratatoskr-instagram/crates/instagram-archive/tests/removal_ack.rs`,
`ratatoskr-threads/crates/threads-archive/tests/removal_acknowledgement.rs`.

## The owner of a tombstone

- ChatGPT and Claude record the owner of every `ai_archive.*` fact in the ledger `announced_subjects`, in the transaction that
  enqueues the fact. A row holds the subject kind and identifier, the archive, the owner reference and the account. It has
  no foreign key to exports, so the deletion of an export does not cascade to it.
- A deletion sends one tombstone per distinct owner that the ledger holds for a subject, addressed to that owner. A
  conversation that was announced under two users gets one for each and none for a third.
- No deletion path reads the live `PLATFORM_ACCOUNTS` mapping. A deletion still works, and still names the original owner, after the
  mapping changed or lost the account. The Claude deletion plan stores the supplied account reference as given.
- A subject without a ledger row was never announced. It gets no tombstone, is no gap, and does not fail the request.
- A survivor that is announced again carries the owner of the retained archive's own ledger row.

Tests: `ratatoskr-chatgpt/crates/chatgpt-archive/tests/privacy_deletion_owner.rs`,
`ratatoskr-chatgpt/crates/chatgpt-archive/tests/announced_subjects.rs`,
`ratatoskr-claude/crates/claude-archive/tests/privacy_deletion_owner.rs`.

## Erasing the published copy

Edge is the only identity with `$JS.API.>`. It erases single messages of `ratatoskr_events` when ChatGPT or Claude asks.

- The command is `platform.stream_erasure.requested.v1` on `cmd.platform.stream_erasure.requested.v1`. Its payload
  `PlatformStreamErasureRequested` holds a `privacy_request` reference, the owner, and 1 to 500 strictly ascending stream
  sequences.
- Every path of a producer that deletes a published content-bearing fact (archive, conversation, project or artifact) enqueues the command in
  the same transaction, one per owner. A tombstone or an operation report is never erased.
- Edge consumes the command on its own durable `platform_stream_erasure`. It requires that the envelope producer is ChatGPT or Claude,
  that the tenant equals the payload owner, and that the aggregate equals the request reference.
- Edge erases a sequence only when its subject is one of the seven content-bearing `evt.ai_archive.*` subjects, the stored
  envelope has the command's producer, and its tenant is the payload owner. Anything else is counted `refused` and left
  alone. A sequence that is gone is counted `missing`.
- Edge writes one audit row per command, with the producer, the owner and three counts and no content, and counts
  `platform_stream_erasure_total` with an `outcome` of `erased`, `missing` or `refused`.
- The erasure is eventual, normally within 30 seconds, and a deletion does not wait for it. The facts of
  other conversations stay.
- Only CHATGPT and CLAUDE may publish the command, and no identity but EDGE may publish under `$JS.API.STREAM.`, except the
  read-only info of a KV bucket's stream.
- Social facts stay in the events stream after a deletion in X, Instagram or Threads, until retention drops them.

Tests: `ratatoskr-platform/crates/eventing/tests/stream_erasure.rs`,
`ratatoskr-chatgpt/crates/chatgpt-archive/tests/stream_erasure_request.rs`,
`ratatoskr-claude/crates/claude-archive/tests/stream_erasure_request.rs`.

## No published copy is forgotten

- ChatGPT and Claude record the stream sequence of every broker acknowledgement of a row in
  `outbox_events.published_stream_seqs`, ascending and without duplicates. A duplicate acknowledgement adds nothing.
- A privacy deletion reads the sequences in the statement that removes the rows. It enqueues, in the same transaction, one
  erasure command per distinct owner with at most 500 ascending sequences each.
- Marking a row as published must change exactly one row. Any other count raises `chatgpt_archive_outbox_mark_lost_total` or
  `claude_archive_outbox_mark_lost_total` and is never ignored.
- The first publication of a row is one short transaction. It locks the row with `for update skip locked` while the row is unpublished and
  deliverable, publishes, waits for the acknowledgement, records the sequences and commits.
- A row that is deleted or held by a deletion is skipped, and nothing is published for it. The pump never waits on a
  lock. It holds its own for at most the JetStream request timeout, 5 seconds. A deletion that meets the lock waits,
  and then sees the committed sequences.
- The resend of a published tombstone takes no lock.
- The pump keeps in memory the owner and the sequences of every acknowledgement whose transaction did not commit. It merges them into the
  row at its next first publication. At the start of each pass it checks every kept entry: when the row no longer exists, the pump
  enqueues the erasure command itself in the owner's name.
- One gap stays. If the process dies between the acknowledgement and the commit, and the row is published again after the
  120 second duplicate window, one stream copy is named by no record. It ages out at 7 days or 1 GiB.

Tests: `ratatoskr-chatgpt/crates/chatgpt-archive/tests/stream_erasure_in_flight.rs`,
`ratatoskr-chatgpt/crates/chatgpt-archive/tests/stream_sequence.rs`,
`ratatoskr-claude/crates/claude-archive/tests/stream_erasure_in_flight.rs`,
`ratatoskr-claude/crates/claude-archive/tests/stream_sequence.rs`, and flow F6 of `integration/native/run.sh`, which checks the end state
and does not force the race.

## What the workspace checks

- `tombstone_acks.rs` fails when the set of identities that may publish `evt.ai_archive.subject.tombstoned.v1` or
  `evt.social.source.removed.v1` differs from the set of services with a `*_deletion_acks` durable, and names the identity.
  It also checks that only KNOWLEDGE may publish `evt.knowledge.deletion.acknowledged.v1`.
- `bus_durables.rs` fails when a durable name differs between Edge's table and the service, and names the durable.
- `bus_acl.rs` fails when an identity other than EDGE gets a right such as
  `$JS.API.STREAM.MSG.DELETE.ratatoskr_events`, and names the identity and the subject.

Tests: `harness/crates/workspace-core/tests/tombstone_acks.rs`,
`harness/crates/workspace-core/tests/bus_durables.rs`, `harness/crates/workspace-core/tests/bus_acl.rs`.
