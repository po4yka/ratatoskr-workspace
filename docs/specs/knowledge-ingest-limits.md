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
- An answer that the output bound cut off (`output_truncated`) waits until the start of the next UTC day, or until the next
  start of the process, which reads the bound and the reasoning effort again. An answer cut off far below the bound is
  transient.
- No document, note, repository, social fact or conversation is lost to a rejected key, an empty balance, a withdrawn model, a
  used budget or a cut off answer. A recap of a channel digest is the exception: its run has a deadline, so it fails at once.
- A newer revision of the same source removes the one that waits. A deletion of the source removes it too.
- `ratatoskr_knowledge_deferred_deliveries` and `ratatoskr_knowledge_deferred_oldest_seconds` show how many wait, and for how long.
- The embeddings and the channel-recap adapters use the same classes.

Tests: `ratatoskr-knowledge/crates/knowledge/tests/failure_permanence.rs`,
`ratatoskr-knowledge/crates/knowledge/tests/openrouter.rs`,
`ratatoskr-knowledge/services/knowledge/tests/ingest_outage.rs`, and flow F2 of `integration/native/run.sh`.

## Repository analysis

GitHub asks with the event `evt.knowledge.repository_analysis.requested.v1`.

- The request waits in the database, as above, without a `knowledge.repository_analysis.failed.v1` fact, when the provider failed
  in a way that an operator can fix, when the spend budget refuses the call, or when the output bound cut the answer off.
  After the wait one completed fact is published.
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

- For a post, an archived conversation and an archived project, the delivery with the greatest event identifier is current. The
  producer mints the identifier, a UUIDv7, when it writes the fact, so the fact that was written last decides. `captured_at` and
  `imported_at` order nothing: the first can come from the clock of a browser. A post without a text never replaces one with a text.
- An older delivery stays historical. A redelivery of a claimed event is a duplicate.
- An analysis revision is keyed by the content digest. A changed digest is analysed again, and an unchanged one keeps its analysis.
- After the privacy deletion of an archive, the producer states each conversation and project again that held something of it, after
  the tombstone. This repair names an archive that is left, with its original `imported_at`, or the `observed_at` of the tombstone
  when that archive has no announced time. Knowledge knows it by this: a tombstone was written between the current delivery and the
  fact, and its `observed_at` is not before the `imported_at` of the fact.
- A repair removes at once what Knowledge derived from the earlier revisions, because they can hold deleted text, also under an
  archive that stays. Until the new analysis is accepted, the source has no search entry. An earlier analysis of exactly the text
  that is left stays and answers again.
- Any other fact after a deletion is an ordinary revision: the earlier analysis answers until the new one is accepted. The producer
  therefore guarantees that the last fact it wrote for a deletion holds nothing that was deleted.

Tests: `ratatoskr-knowledge/crates/knowledge/tests/source_inbox_head.rs`,
`ratatoskr-knowledge/crates/knowledge/tests/archive_repair.rs`,
`ratatoskr-knowledge/services/knowledge/tests/ingest_bus/lifecycle.rs`, and flow F6 of `integration/native/run.sh`.
