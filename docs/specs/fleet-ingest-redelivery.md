# Redelivery of ingest failures

How Knowledge treats a fact that it cannot process yet. Producers rely on it: a fact that they published is not lost while
Knowledge, its database or its model provider is down.

## Failures without a budget

- The families are documents, social (a capture and a removal) and AI archive (a tombstone and every other fact). A
  transient failure is redelivered with a delay of `min(2 s * 2^(delivered - 1), 60 s)` for as long as it lasts. Knowledge never
  terminates such a message after a number of deliveries.
- A failure that redelivery can never fix, such as a message that cannot be decoded or a payload that the contract
  refuses, is rejected with a closed class at its first delivery and does not block the durable.
- Each error variant that maps to a retry is decided one by one as redeliverable or rejected, with a test.
- After provider errors and a PostgreSQL outage of eight or more deliveries, each fact is applied once, with no
  terminated message and no dead-letter row.

## The repository family has a budget

- A repository-analysis request has five deliveries, because its last one settles a
  `knowledge.repository_analysis.failed.v1` fact that the requester waits for. The constant is `TERMINAL_DELIVERY`.
- [knowledge-ingest-limits.md](knowledge-ingest-limits.md) names the failures of this family that wait without the budget.

## Visibility

- Knowledge logs a WARN on every redelivery from the second on, with the family, the class and the delivery count and
  never with content.
- The operator listener has a counter without labels, `knowledge_ingest_redeliveries_total`, beside the counter for recap redeliveries.
- Nothing is dead-lettered into a table: `knowledge.ingest_failures` does not exist.

Tests: `ratatoskr-knowledge/services/knowledge/tests/ingest_bus/redelivery.rs`,
`ratatoskr-knowledge/services/knowledge/tests/ingest_outage.rs`,
`ratatoskr-knowledge/services/knowledge/tests/ingest_bus/repository.rs`,
`ratatoskr-knowledge/crates/knowledge/tests/schema.rs`, and flow F2 of `integration/native/run.sh`.
