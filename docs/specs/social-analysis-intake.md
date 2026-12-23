# Social analysis intake

How a preserved social post becomes an analysis in Knowledge, and how the result or a removal comes back. The
producers are `ratatoskr-x`, `ratatoskr-instagram` and `ratatoskr-threads`; the payloads are in the crate
`ratatoskr-social-contracts`. [social-capture-lifecycle](social-capture-lifecycle.md) says how the facts are made.

## The fact is the request

- Knowledge starts an analysis run only from `social.source.captured.v1` and `social.source.updated.v1`. No producer
  sends it a command.
- The idempotency key is `social_source_id` plus `content_digest` of the snapshot. A redelivery starts no second run.
- A capture that ended without preserved content publishes no captured, updated or removed fact, because the snapshot
  contract cannot represent it truthfully. The record stays local to the producer, and no analysing service holds
  data for it.

## The result

- `knowledge.analysis.completed.v1` names the owner, `social_source_id`, `content_digest` and the completion time.
  It carries no model output and no private run id.
- A producer links it to its record only by `(social_source_id, content_digest)` and stores no id from Knowledge.
- A result whose digest is not the current one is superseded evidence. It is never merged silently. Both results
  stay readable under their own digests, and a consumer reads the newest digest as current.

## Removal

- `social.source.removed.v1` means that the source must no longer be analysed for its owner. It does not say that the
  provider deleted the post, and it deletes no source record of the producer.
- Knowledge removes the analyses, embeddings and index entries of the source by its privacy policy, for example
  after the reason `user_requested`. They become unavailable to the product, and are deleted or tombstoned.
- After that, no event, retry or new analysis recreates derived data for that owner and source.

Tests: `crates/social-contracts/tests/events.rs` in `ratatoskr-contracts`,
`crates/instagram-archive/tests/publishing.rs` in `ratatoskr-instagram`,
`services/knowledge/tests/ingest_bus/lifecycle.rs` in `ratatoskr-knowledge`.
