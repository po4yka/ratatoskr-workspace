# AI-archive event lifecycle

How the AI-archive facts of ChatGPT and Claude behave under replay, and how a deletion reaches Knowledge. The facts
themselves are in [ai-archive-analysis-intake.md](ai-archive-analysis-intake.md); the delivery guarantees of a
deletion are in [fleet-deletion-delivery.md](fleet-deletion-delivery.md).

## Provenance

- The archive fact and every conversation and project fact link their subject to the import that owns it. They
  expose the immutable reference of the raw export, the parser name and version, the owner, the provider and the
  digest of the normalized content.
- A consumer can check that these agree without reading a producer's database.

## Replay

- Knowledge deduplicates published facts durably. A duplicate fact, or an older revision that arrives after a newer
  one, leaves at most one current head per source. It never moves the content digest or the parser revision back.
- [knowledge-ingest-limits.md](knowledge-ingest-limits.md) states which delivery replaces the head when two
  carry the same instant.

Tests: `ratatoskr-knowledge/crates/knowledge/tests/source_inbox_head.rs`.

## Tombstones

- The subject of a tombstone is an archive, a conversation, a project or an artifact. The fact carries the owner, the
  provider, the stable archive and subject identities, the reason, an immutable evidence reference, the time of the
  observation, and the parser identity when a parser created the record.
- The reason vocabulary is closed:

| Reason | Evidence |
|---|---|
| `provider_deletion_event` | The provider deleted the subject explicitly. |
| `compliance_event` | A compliance deletion. |
| `reconciliation_policy` | Evidence that an approved reconciliation policy accepts. |
| `user_requested` | The owner asked for a privacy deletion and was authorized. |

- A privacy deletion always uses `user_requested`, with evidence that is immutable and not sensitive. It is never
  relabelled as one of the other reasons.
- Absence from one snapshot never produces a tombstone.

Tests: `ratatoskr-contracts/crates/ai-archive-contracts/tests/events.rs`.

## Removal in Knowledge

- Knowledge removes every analysis, embedding and search projection that derives from exactly the named subject,
  whatever the reason is. Another conversation or project of the same tenant, and every other tenant, stays
  unchanged and searchable.
- Knowledge holds no raw export bytes of a producer.
- A repeated tombstone completes without recreating state, removing it twice or touching unrelated state.
- A published tombstone stays valid when its producer is stopped: Knowledge can still replay it, and the deleted
  state does not come back.

Tests: `ratatoskr-knowledge/services/knowledge/tests/ingest_bus/tombstone.rs`,
`ratatoskr-knowledge/crates/knowledge/tests/deletion_isolation.rs`.
