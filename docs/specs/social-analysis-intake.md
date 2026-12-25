# Social analysis intake

How a preserved social post becomes an analysis in Knowledge, and how the result or a removal comes back. The
producers are `ratatoskr-x`, `ratatoskr-instagram` and `ratatoskr-threads`; the payloads are in the crate
`ratatoskr-social-contracts`. [social-capture-lifecycle](social-capture-lifecycle.md) says how the facts are made.

## The fact is the request

- Knowledge starts an analysis run only from `social.source.captured.v1` and `social.source.updated.v1`. No producer
  sends it a command.
- The idempotency key is `social_source_id` plus `content_digest` of the snapshot. A redelivery starts no second run.
- A post without a text starts no run: absent and white space only are the same. Instagram and Threads publish such a
  fact for a link that the user saved, so that the source is known. X publishes none for a capture that it could not
  read.
- A revision with a text is current before a revision without one, whatever their times say. So a link that is saved
  after the text hides nothing.

## The operation of a capture

A fact with `operation_id` hands the operation over, and Knowledge writes its terminal report. A fact without it is
reported nowhere: bookmarks, own posts and Data Exports carry none, and a connector that knows no text ends the
operation itself.

| What happened | Status | Result or warning |
|---|---|---|
| The analysis is accepted, also when it existed before | `succeeded` | `knowledge.analysis`, `analysis:<uuid>` |
| It waits for a spend budget, an operator or another output bound | `partially_succeeded` | `knowledge.analysis.deferred` |
| No revision of the post has a text | `partially_succeeded` | `knowledge.analysis.post_without_text` |
| The post was removed, and the capture is not newer | `partially_succeeded` | `knowledge.analysis.source_removed` |
| The provider refused the call, or its answer stayed invalid | `partially_succeeded` | `knowledge.analysis.provider_refused`, `knowledge.analysis.answer_invalid` |
| Any other permanent failure | `partially_succeeded` | `knowledge.analysis.failed` |
| The user cancelled | `cancelled` | none |

- `succeeded` always names the analysis of the current revision. An unchanged post makes no second provider call.
- Knowledge reports once for each operation, also after a redelivery. A deferred analysis still comes, and the user then
  gets the notification `analysis_ready` instead of a second report.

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
- A removal covers the captures that the producer recorded up to `removed_at`, by the time in their `event_id`. An older
  capture that arrives late recreates nothing. A newer one, which the user made after the removal, is accepted and
  analysed like a new post, and a late repeat of the removal does not touch it.

Tests: `crates/social-contracts/tests/events.rs` in `ratatoskr-contracts`,
`crates/instagram-archive/tests/publishing.rs` in `ratatoskr-instagram`,
`services/knowledge/tests/ingest_bus/lifecycle.rs`, `services/knowledge/tests/ingest_bus/social_operation.rs` and
`crates/knowledge/tests/social_removal.rs` in `ratatoskr-knowledge`.
