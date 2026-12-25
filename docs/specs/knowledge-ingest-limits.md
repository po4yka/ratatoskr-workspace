# Knowledge ingest limits

The size limits, the classes of provider failure and the order rules of Knowledge's intake, as far as a producer or GitHub can see
them. The redelivery delays are in [fleet-ingest-redelivery.md](fleet-ingest-redelivery.md).

## Size of a stored snapshot

- `RATATOSKR__LIMITS__BLOB_BYTES` alone bounds a stored snapshot. The default is 16 MiB. A larger snapshot is
  rejected with a class and leaves no partial state.
- `RATATOSKR__LIMITS__RAW_RESPONSE_BYTES` bounds one HTTP response of a provider and nothing else.
- Knowledge refuses to start with a `blob_bytes` below 8,388,608, the `max_payload` of the broker and so the largest fact a producer can
  publish, or below `raw_response_bytes`. The message names both limits.
- A conversation fact of 2 MiB and one of 7.9 million bytes are stored, analysed and searchable.

Tests: `ratatoskr-knowledge/crates/knowledge/tests/config.rs`,
`ratatoskr-knowledge/services/knowledge/tests/ingest_bus/large_conversation.rs`.

## Provider failures

| Answer | Class | Effect |
|---|---|---|
| 401, 403 | `AuthError` | An operator can fix it. |
| 402 | `PaymentRequired` | An operator can fix it. |
| 404 | `ModelUnavailable` | An operator can fix it. |
| 408, 429, 5xx | transient | Retried. |
| 400, 422, any other 4xx | permanent | Rejected at the first delivery. |

- A failure that an operator can fix is not permanent and does not count as a spent attempt. The delivery then waits in the
  database of Knowledge, not on the bus: its message is acknowledged after the envelope is stored. It is tried again after
  5 minutes, doubling up to 1 hour, and at the start of the process, for as long as the failure lasts.
- A refusal of a spend budget waits in the same way, until the start of the next UTC day.
- No document, note, repository, social fact or conversation is lost to a rejected key, an empty balance, a withdrawn model or a
  used budget. A recap of a channel digest is the exception: its run has a deadline, so it fails at once.
- A newer revision of the same source removes the one that waits. A deletion of the source removes it too.
- `ratatoskr_knowledge_deferred_deliveries` and `ratatoskr_knowledge_deferred_oldest_seconds` show how many wait, and for how long.
- The embeddings and the channel-recap adapters use the same classes.

Tests: `ratatoskr-knowledge/crates/knowledge/tests/failure_permanence.rs`,
`ratatoskr-knowledge/crates/knowledge/tests/openrouter.rs`,
`ratatoskr-knowledge/services/knowledge/tests/ingest_outage.rs`, and flow F2 of `integration/native/run.sh`.

## Repository analysis

GitHub asks with the event `evt.knowledge.repository_analysis.requested.v1`.

- The request waits in the database, as above, without a `knowledge.repository_analysis.failed.v1` fact, when the provider failed
  in a way that an operator can fix, or when the spend budget refuses the call. After the wait one completed fact is published.
- A newer request for the same repository ends the one that waits: Knowledge publishes its `failed` fact with the retryable
  `dependency_unavailable`.
- A transient provider failure, a timeout, a held run, an invalid response or an unavailable README (a 503, for example) is
  retried within five deliveries. The fifth settles the retryable `dependency_unavailable` or `source_unavailable`.
- A permanent source or integrity failure settles `contract_invalid` at once.
- A settlement that cannot be written is redelivered without a budget.
- GitHub keeps a request `pending` from its dispatch until a terminal fact arrives, after any interval. Nothing in GitHub ages,
  fails or dispatches it again. A metadata change during the wait creates a second request with a new idempotency
  key. A retryable `failed` fact still closes its request, and nothing queues it again.

Tests: `ratatoskr-knowledge/crates/knowledge/tests/deferred.rs`,
`ratatoskr-knowledge/services/knowledge/tests/ingest_bus/waiting.rs`,
`ratatoskr-knowledge/services/knowledge/tests/ingest_bus/repository.rs`,
`ratatoskr-github/crates/catalog/tests/watch_pending_open_ended.rs`, and flow F7 of `integration/native/run.sh`.

## Which delivery is current

- For a post, the delivery with the greatest event identifier is current, and one with a text comes before one without. For an
  archived conversation, the later `imported_at` decides, and the greater event identifier when both are equal. Event identifiers
  are UUIDv7, so they are ordered by time. `captured_at` orders nothing, because it can come from the clock of a browser.
- An older delivery stays historical. A redelivery of a claimed event is a duplicate.
- An analysis revision is keyed by the content digest. A changed digest is analysed again, and an unchanged one keeps its analysis.
- A survivor that is announced again after a privacy deletion with the original `imported_at` thus replaces the stale head, and
  text that only the deleted export held is not found any more.

Tests: `ratatoskr-knowledge/crates/knowledge/tests/source_inbox_head.rs`,
`ratatoskr-knowledge/services/knowledge/tests/ingest_bus/lifecycle.rs`.
