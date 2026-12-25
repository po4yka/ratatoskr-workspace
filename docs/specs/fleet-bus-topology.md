# Bus topology

The NATS JetStream streams, subjects, durables and identities that every Ratatoskr service shares. The deployed files are
`deploy/nats/ratatoskr.conf` and `deploy/nats/compose.yaml` of `ratatoskr-platform`, and Platform's durable table is `crates/eventing/src/stream.rs`.

## Subjects and streams

- A message type travels on `<class>.<contract type name>`: `cmd` for a registered command, `evt` for a registered event. It is wrapped in
  the contract `CommandEnvelope` or `EventEnvelope`. `contracts.toml` registers the producer and the consumers of each type.
- The class is the privilege boundary. Only the Edge outbox pump publishes `cmd.>`, except for the command subjects listed
  under [Identities](#identities).

| Stream | Subjects | When it is full |
|---|---|---|
| `ratatoskr_commands` | `cmd.>` | refuses the publish |
| `ratatoskr_events` | `evt.>` | drops the oldest message |

Each stream keeps messages for 7 days up to 1 GiB and drops a repeated `Nats-Msg-Id` within 120 seconds.

Tests: `ratatoskr-contracts/tools/contractsc/tests/live_message_types.rs`,
`ratatoskr-platform/crates/eventing/tests/stream_limits.rs`.

## Producer outboxes

- A row stores the complete canonical envelope and never a bare payload. Its id equals the envelope's `event_id` or `command_id` and
  is sent as the `Nats-Msg-Id` header.
- A `CHECK` constraint lists the allowed event types. A row of an unknown type stops the worker with a hard error. It is
  neither skipped nor retried forever.
- `published_at` is set only after the JetStream acknowledgement. A failed publish leaves the row unpublished, raises its attempt
  count, records a safe error class and sets a later `next_attempt_at`. Later rows are still published.
- The outboxes of notes and sites are different: they publish strictly in order. A row that fails keeps the later rows waiting, and
  the relay tries again after at most 30 seconds.
- The client sees a permission denial only as a missing acknowledgement. The error text tells the operator to look for a
  `Publish Violation` in the log of the NATS server.
- A transient failure (broker unreachable, publish error, acknowledgement error or timeout) gets a capped backoff. It
  never dead-letters or deletes the row, however long the outage lasts. Platform removes a command that waits when its operation
  ends, so that a long outage does not start work that was already given up. The request to cancel stays.
- X, ChatGPT and Claude have a relay of their own. There a permanent failure (the serialized envelope is larger than the server's
  `max_payload` minus 1 KiB, or it cannot be serialized) marks the row undeliverable at once, logs only the
  class and goes on with the next rows. An undeliverable row does not make the service unready. These services count such rows in
  `<service>_outbox_undeliverable_total{class}`.
- The relay of `ratatoskr-service-runtime` does the same, and the service shows the number of rows that it holds now in a gauge:
  `ratatoskr_<service>_outbox_undeliverable`, or without the prefix `github_catalog_outbox_undeliverable`,
  `instagram_outbox_undeliverable`, `threads_outbox_undeliverable`, `vault_outbox_undeliverable` and
  `channel_digests_outbox_undeliverable`. The name in Platform is `platform_outbox_dead_lettered`.
- Such a service deletes a published row after 7 days, the extractor after 24 hours and Platform after 30 days, and a consumed inbox row after 8 days. A
  redelivery cannot be older than the stream, so the rows are no longer needed to stop a second publication or a second effect. A service that sends a published
  row again until it gets an answer keeps the rows (`keep_published: None`) and deletes them itself.

Tests: `ratatoskr-extractor/crates/eventing/tests/outbox.rs`, `ratatoskr-x/crates/x-capture/tests/outbox_relay.rs`,
`ratatoskr-contracts/crates/service-runtime/tests/cleanup.rs`.

## Readiness

- When a relay, publisher or consumer task returns before an orderly shutdown, the service sets its bus readiness to
  false and exits non-zero. A service that uses `ratatoskr-service-runtime` keeps running instead. The task is logged with its error,
  its readiness component is down, and it starts again after 1 to 30 seconds. Its outbox component is down while the oldest pending
  message has 3 failed attempts, or has failed and is older than 300 seconds. `docs/specs/service-runtime.md` of
  `ratatoskr-contracts` describes it.
- Edge has one check for its outbox and one for each of its seven consumers. A failed one makes Edge answer `503` on
  `/health/ready`, except the two consumers of archive reports. When a consumer is down while the broker answers, Edge creates again
  the streams and durables that are missing, also those of the other services.
- A service with a bus consumer must also have the credentials and endpoints that it needs to finish the work. Otherwise
  it exits with code 78 and an error that names the missing setting.
- A service with the crate has the check `bus` for the first connection, `outbox` for the relay and one for each durable. It
  serves without the broker and is not ready until the broker answers.
- X keeps one `bus` readiness check. It is unhealthy when the last pass had a failed publish and
  the oldest unpublished publishable row has `attempt_count >= 3` or is older than 300 seconds. It is healthy again after a
  pass that publishes every due row or finds none.
- An unhealthy check stops neither the relay nor the process. In ChatGPT and Claude the check `outbox` of their own relay is
  down after a failed pass until a later pass publishes.

Tests: `ratatoskr-github/services/catalog/tests/bus_health.rs`, `ratatoskr-x/crates/x-capture/tests/outbox_relay.rs`.

## Durables

Edge declares the two streams, then creates every durable below and the key-value bucket `browser_worker_completions` (maximum age 24
hours, direct get allowed). All are pull consumers with instant replay and no delivery subject. There are 33 service durables:

| Stream | Durable | Filter | Ack wait | Max deliver | Owner |
|---|---|---|---|---|---|
| commands | `ratatoskr_extractor_capture` | `cmd.content.capture.requested.v1` | 30 s | 12 | EXTRACTOR |
| commands | `ratatoskr_browser_worker` | `cmd.content.render.requested.v1` | 300 s | 12 | EXTRACTOR_BROWSER_WORKER |
| commands | `ratatoskr_knowledge_channel_recap` | `cmd.knowledge.channel_digest_recap.requested.v1` | 30 s | unlimited | KNOWLEDGE |
| commands | `ratatoskr_channel_digest_subscriptions` | `cmd.channel_digest.subscription.set_requested.v1` | 30 s | unlimited | CHANNEL_DIGESTS |
| commands | `ratatoskr_channel_digest_runs` | `cmd.channel_digest.run.requested.v1` | 30 s | unlimited | CHANNEL_DIGESTS |
| commands | `ratatoskr_channel_digest_schedule_occurrences` | `cmd.channel_digest.schedule.occurrence_requested.v1` | 30 s | unlimited | CHANNEL_DIGESTS |
| commands | `ratatoskr_vault_backup_policy` | `cmd.vault.backup_policy.apply_requested.v1` | 30 s | unlimited | VAULT |
| commands | `ratatoskr_notes_write_requests` | `cmd.notes.file.write_requested.v1` | 30 s | unlimited | NOTES |
| commands | `ratatoskr_sites_release_builds` | `cmd.sites.release.build_requested.v1` | 300 s | unlimited | SITES |
| commands | `ratatoskr_github_sync_requests` | `cmd.github.sync.requested.v1` | 300 s | unlimited | GITHUB |
| commands | `ratatoskr_extractor_operation_cancels` | `cmd.platform.operation.cancel_requested.v1` | 30 s | unlimited | EXTRACTOR |
| commands | `ratatoskr_knowledge_operation_cancels` | `cmd.platform.operation.cancel_requested.v1` | 30 s | unlimited | KNOWLEDGE |
| commands | `ratatoskr_chatgpt_operation_cancels` | `cmd.platform.operation.cancel_requested.v1` | 30 s | unlimited | CHATGPT |
| commands | `ratatoskr_claude_operation_cancels` | `cmd.platform.operation.cancel_requested.v1` | 30 s | unlimited | CLAUDE |
| events | `ratatoskr_knowledge_documents` | `evt.content.document.extracted.v1` | 120 s | unlimited | KNOWLEDGE |
| events | `ratatoskr_knowledge_social_sources` | `evt.social.source.>` | 120 s | unlimited | KNOWLEDGE |
| events | `ratatoskr_knowledge_ai_archive` | `evt.ai_archive.>` | 120 s | unlimited | KNOWLEDGE |
| events | `ratatoskr_knowledge_repository_requests` | `evt.knowledge.repository_analysis.requested.v1` | 120 s | unlimited | KNOWLEDGE |
| events | `ratatoskr_knowledge_notes_files` | `evt.notes.file.changed.v1` | 120 s | unlimited | KNOWLEDGE |
| events | `ratatoskr_knowledge_notes_vaults` | `evt.notes.vault.>` | 120 s | unlimited | KNOWLEDGE |
| events | `ratatoskr_github_analysis_completed` | `evt.knowledge.repository_analysis.completed.v1` | 30 s | unlimited | GITHUB |
| events | `ratatoskr_github_analysis_failed` | `evt.knowledge.repository_analysis.failed.v1` | 30 s | unlimited | GITHUB |
| events | `ratatoskr_github_policy_acknowledged` | `evt.vault.backup_policy.acknowledged.v1` | 30 s | unlimited | GITHUB |
| events | `ratatoskr_x_extractor_reports` | `evt.platform.operation.reported.v1` | 30 s | unlimited | X |
| events | `ratatoskr_channel_digest_recap_completed` | `evt.knowledge.channel_digest_recap.completed.v1` | 30 s | unlimited | CHANNEL_DIGESTS |
| events | `ratatoskr_channel_digest_recap_failed` | `evt.knowledge.channel_digest_recap.failed.v1` | 30 s | unlimited | CHANNEL_DIGESTS |
| events | `ratatoskr_chatgpt_deletion_acks` | `evt.knowledge.deletion.acknowledged.v1` | 30 s | unlimited | CHATGPT |
| events | `ratatoskr_claude_deletion_acks` | `evt.knowledge.deletion.acknowledged.v1` | 30 s | unlimited | CLAUDE |
| events | `ratatoskr_x_deletion_acks` | `evt.knowledge.deletion.acknowledged.v1` | 30 s | unlimited | X |
| events | `ratatoskr_instagram_deletion_acks` | `evt.knowledge.deletion.acknowledged.v1` | 30 s | unlimited | INSTAGRAM |
| events | `ratatoskr_threads_deletion_acks` | `evt.knowledge.deletion.acknowledged.v1` | 30 s | unlimited | THREADS |
| events | `ratatoskr_extractor_render_awaits` | `evt.content.render.>` | 30 s | unlimited | EXTRACTOR |
| events | `ratatoskr_sites_note_changes` | `evt.notes.file.changed.v1` | 120 s | unlimited | SITES |
| events | `ratatoskr_sites_vault_disconnections` | `evt.notes.vault.disconnected.v1` | 30 s | unlimited | SITES |
| events | `ratatoskr_sites_approvals` | `evt.platform.site_approval.changed.v1` | 30 s | unlimited | SITES |

The cancel command does not name a service. So each service that reads it has a durable of its own, gets every
cancellation and ignores the operations that it does not run.

`ratatoskr_extractor_render_awaits` uses no acknowledgement and delivers only messages that are published after its creation. Every other
one uses explicit acknowledgement and delivers all messages.

These durables have a 30 second wait, unlimited deliveries and explicit acknowledgement:

| Durable | Filter | Owner |
|---|---|---|
| `ratatoskr_x_browser_capture` | `cmd.x.capture.requested.v1` | X |
| `ratatoskr_instagram_browser_capture` | `cmd.instagram.capture.requested.v1` | INSTAGRAM |
| `threads_browser_capture` | `cmd.threads.capture.requested.v1` | THREADS |
| `ratatoskr_telegram_notifications` | `evt.platform.notification.raised.v1` | TELEGRAM |
| `platform_ai_archive_chatgpt_projection` | `evt.ai-archive.chatgpt.operation.reported.v1` | EDGE |
| `platform_ai_archive_claude_projection` | `evt.ai-archive.claude.operation.reported.v1` | EDGE |
| `platform_edge_projection` | `evt.platform.operation.reported.v1` | EDGE |
| `platform_schedule_registration` | `cmd.platform.schedule.registration_requested.v1` | EDGE |
| `platform_stream_erasure` | `cmd.platform.stream_erasure.requested.v1` | EDGE |
| `platform_notes_conflict_projection` | `evt.notes.conflict.>`; projects note conflicts onto `notes.file.write` operations | EDGE |
| `platform_site_events` | `evt.sites.release.published.v1` and `evt.sites.draft.changed.v1`; feeds `/v1/sites/{site}/events` | EDGE |

- Edge refuses to start with a bus error, and changes nothing, when an existing durable differs in filter, acknowledgement policy, wait
  or delivery limit.
- A worker fetches its durable by name and checks filter, acknowledgement policy and wait. A mismatch keeps it unready. It never creates
  or updates a durable on a `ratatoskr_*` stream. The start order is NATS, Edge, then the other services. If Edge has not created the
  durable yet, the service fails its start and its supervisor starts it again. A service that uses
  `ratatoskr-service-runtime` starts anyway, also while the bus is down: it is live and not ready, and becomes ready without a restart.
- A development switch for a local broker without authentication may create topology. It is refused together with an nkey
  seed.
- A consumer acknowledges after the durable outcome is committed and terminates a permanently invalid message. For a transient failure it asks for
  redelivery after two seconds. The write requests of notes, the durables of sites and the capture commands of X wait five seconds, and
  Knowledge uses the growing delay of [fleet-ingest-redelivery.md](fleet-ingest-redelivery.md). The extractor and the browser worker
  send no such request: the message returns after the acknowledgement wait, and the extractor acknowledges an invalid command.
- `RATATOSKR__INGEST__ACK_WAIT_SECONDS` of Knowledge must be 120, and `RATATOSKR__CHANNEL_RECAP__ACK_WAIT_SECONDS` must be 30. Any other
  value is refused with a message that names the value that Edge fixes.
- The owning repository holds the durable name and the filter as string literals. The harness compares them with Platform's
  table and counts the 33 rows.

Tests: `ratatoskr-platform/crates/eventing/tests/stream_table.rs`,
`ratatoskr-platform/crates/eventing/tests/fixed_topology.rs`,
`harness/crates/workspace-core/tests/bus_durables.rs`, `ratatoskr-knowledge/crates/knowledge/tests/config.rs`.

## Identities

`ratatoskr.conf` is the only deployed authorization file. It holds exactly fifteen identities: EDGE, TELEGRAM, CHATGPT, CLAUDE, X, INSTAGRAM,
THREADS, EXTRACTOR, EXTRACTOR_BROWSER_WORKER, KNOWLEDGE, GITHUB, VAULT, CHANNEL_DIGESTS, NOTES and SITES.

- Each public nkey is a unique placeholder `UREPLACE_ME_WITH_THE_PUBLIC_NKEY_OF_RATATOSKR_<NAME>_<X+>`. The name ends at the last
  underscore.
- EDGE may publish exactly `cmd.>`, `evt.platform.site_approval.changed.v1`, `evt.platform.notification.raised.v1`, `$JS.API.>` and
  `$JS.ACK.>`. It has a `deny` for `$JS.API.STREAM.DELETE.>` and `$JS.API.STREAM.PURGE.>`, so it can delete one message
  and never a whole stream.
- No other identity has a `deny` block, `$JS.API.>`, `evt.>`, `cmd.>`, or a right to create a consumer, a durable or a
  stream, to update a stream, or to get a message or a direct message on a `ratatoskr_*` stream.
- No other identity may publish under `$JS.API.STREAM.`, except the read-only `$JS.API.STREAM.INFO.KV_<bucket>`. So
  only Edge can delete a stream message.
- The only wildcards in another identity's publish list are `$JS.ACK.<stream>.<durable>.>`, `$JS.API.DIRECT.GET.KV_<bucket>.>` and
  `$KV.<bucket>.>`.
- The consumer-info, next-message and acknowledgement permissions of a durable are in exactly one stanza, the one of its owner.

These identities may publish a command:

| Identity | Command subjects |
|---|---|
| CHATGPT, CLAUDE | `cmd.platform.stream_erasure.requested.v1` |
| X | `cmd.content.capture.requested.v1` |
| EXTRACTOR | `cmd.content.render.requested.v1` |
| GITHUB | `cmd.vault.backup_policy.apply_requested.v1`, `cmd.platform.schedule.registration_requested.v1` |
| CHANNEL_DIGESTS | `cmd.knowledge.channel_digest_recap.requested.v1`, `cmd.platform.schedule.registration_requested.v1` |

- NOTES publishes `evt.notes.conflict.raised.v1` and `evt.notes.conflict.resolved.v1` beside its vault and file events, and no
  command. Only EDGE publishes `cmd.notes.file.write_requested.v1`.
- SITES publishes `evt.sites.release.published.v1`, `evt.sites.draft.changed.v1`, `evt.platform.operation.reported.v1` and
  `evt.platform.notification.raised.v1`, and no command. Only EDGE publishes `cmd.sites.release.build_requested.v1`.
- Only EDGE, KNOWLEDGE, SITES, VAULT, X, THREADS, GITHUB and CHANNEL_DIGESTS publish `evt.platform.notification.raised.v1`.
- A service keeps a copy of its stanza in `deploy/nats/identity*.conf`. It equals the deployed stanza when comments, whitespace and the
  nkey are ignored. There are fourteen copies, one for each identity except EDGE. The extractor has no
  `extractor-permissions.conf`.

Tests: `harness/crates/workspace-core/tests/bus_acl.rs`,
`ratatoskr-platform/crates/eventing/tests/nats_permissions.rs`.

### Inbox prefixes

- EDGE subscribes to `_INBOX.>`. Every other identity may subscribe only to `_INBOX_<name>.>`, with the identity name in
  lower case and its underscores kept: `telegram`, `chatgpt`, `claude`, `x`, `instagram`, `threads`, `extractor`,
  `extractor_browser_worker`, `knowledge`, `github`, `vault`, `channel_digests`, `notes`, `sites`. `_INBOX.>` does not match
  `_INBOX_x.>`, because the broker compares whole tokens.
- Every connection that a service opens calls `async_nats::ConnectOptions::custom_inbox_prefix` with that prefix, held as one constant beside its
  durable names. That includes both Knowledge connections, both extractor connections, and the KV handle of the browser worker. Without the prefix a JetStream
  request times out.
- A change of these stanzas reloads NATS, and the services of one snapshot are deployed together with it.

Tests: `ratatoskr-platform/crates/eventing/tests/deployed_inbox_prefixes.rs`,
`harness/crates/workspace-core/tests/bus_acl.rs`.

### The shared report subject

Nine identities publish `evt.platform.operation.reported.v1`: extractor, Knowledge, X, Instagram, Threads, channel-digests, notes,
sites and github. Its authenticity rests only on the `producer` field of the envelope. One of them can therefore forge a report for another one, and X can read the
report metadata of every tenant through its durable. The lane check in Platform limits a forged report to the lanes of the forger.
The lane of sites is the kind `sites.release.build`, reported only by `ratatoskr-sites`, and the lane of github is the kind
`github.sync`, reported only by `ratatoskr-github`. Knowledge has no lane of its own: it may end a capture,
whichever lane took it, and nothing else. No code or test may claim more. To close the gap,
each producer would need a subject of its own.

## The broker

- The server binds `0.0.0.0` for clients and `0.0.0.0:8222` for monitoring inside its container. The container publishes
  `127.0.0.1:4222:4222` and `127.0.0.1:8222:8222` and no other address. The publication is the boundary, not the bind. The client port
  also requires an nkey.
- `max_payload` is `8MB` (8388608 bytes), and the streams have no `max_msg_size`, so a stream stores every message that the broker accepts.

Tests: `ratatoskr-platform/crates/eventing/tests/deployed_max_payload.rs`,
`ratatoskr-platform/crates/eventing/tests/deployed_nats_config.rs`.

## Edge routes and their listeners

Each address `RATATOSKR__GATEWAY__ROUTES__<NAME>__LISTENER` in Platform's Edge example with an implemented service is bound by that service's own
example, on a listener that is not its operator listener.

| Service | Upstream | Key | Operator listener |
|---|---|---|---|
| Knowledge | 8091 | `RATATOSKR__API__LISTEN_ADDRESS` | 9081 |
| GitHub | 8092 | `RATATOSKR__API__LISTEN_ADDRESS` | 9095 |
| Vault | 8093 | `RATATOSKR__API__BIND` | 9570 |
| Instagram | 8095 | `RATATOSKR__API__LISTEN_ADDRESS` | 9082 |
| ChatGPT | 8096 | `RATATOSKR__RECEIPT__LISTEN_ADDRESS` | 9085 |
| Claude | 8097 | `RATATOSKR__RECEIPT__LISTEN_ADDRESS` | 9086 |
| notes | 8099 | `RATATOSKR__API__LISTEN_ADDRESS` | 9471 |
| sites | 8100 | `RATATOSKR__API__LISTEN_ADDRESS` | 9472 |
| Threads | 8101 | `RATATOSKR__API__LISTEN_ADDRESS` | 9084 |

- An operator listener serves health, metrics and version only, and only on the host.
- X does not serve its route `X` 8094 yet, and Edge reports its capability as stale.
- The harness fails when an owner does not bind a route's port, when a new route is not classified, and when two examples
  bind one port or a port that is not allocated.

Tests: `harness/crates/workspace-core/tests/edge_upstreams.rs`,
`harness/crates/workspace-core/tests/port_allocation.rs`.

## Configuration examples and seeds

Each service ships `deploy/systemd/<service>.conf.example` (channel-digests ships `api.conf.example` and `worker.conf.example`). The example sets every key
that the flow needs, with `CHANGE-ME` for secrets and absolute seed paths. A test of the service loads it through the
service's own configuration loader and checks the values that enable the flow.

| Service | Seed variable | Path |
|---|---|---|
| Edge | `RATATOSKR__BUS__NKEY_SEED_PATH` | `/etc/ratatoskr/edge.nkey` |
| Telegram dispatcher | `RATATOSKR__NOTIFICATION_BUS__CREDENTIALS_FILE` | `/etc/ratatoskr/telegram.nkey` |
| ChatGPT, Claude | `RATATOSKR__RECEIPT__EVENT_BUS_NKEY_SEED_PATH`, with `RATATOSKR__RECEIPT__EVENT_BUS_URL` | `/etc/ratatoskr/chatgpt.nkey`, `/etc/ratatoskr/claude.nkey` |
| X, Instagram, Threads, extractor, GitHub, Vault, channel-digests, notes, sites | `RATATOSKR__BUS__NKEY_SEED_PATH` | `/etc/ratatoskr/<name>.nkey` |
| Browser worker | `BROWSER_NKEY_SEED_PATH` | `/etc/ratatoskr/extractor-browser-worker.nkey` |
| Knowledge | `RATATOSKR__CHANNEL_RECAP__BUS_CREDENTIALS_FILE` and `RATATOSKR__INGEST__BUS_CREDENTIALS_FILE` | `/etc/ratatoskr/knowledge.nkey` |

Tests: `ratatoskr-knowledge/services/knowledge/tests/deployment_profile.rs`,
`ratatoskr-chatgpt/services/chatgpt-archive/tests/boot.rs`,
`ratatoskr-sites/services/sites/tests/deployment_profile.rs`.

## Integration profiles

- Every profile renders its NATS configuration from the deployed file of the Platform revision under test with `render_nats_conf`. It replaces
  each placeholder with a generated key. The seeds of the identities that it runs are stored with mode 0600, and the others
  get throwaway keys without a stored seed.
- Outside the stanzas only `jetstream.store_dir` and, on request, `host` may differ. `max_file_store` stays at the deployed
  value.
- A profile that needs a publisher for a test appends one user stanza with `append_nats_test_user`. It never edits the identity of a
  service.
- A service with two listeners runs with both: ChatGPT 8096 and 9085, Claude 8097 and 9086, Knowledge 8091 and 9081,
  sites 8100 and 9472.

Tests: `integration/tests/nats_conf_test.sh`, `integration/tests/no_unauthenticated_broker_test.sh`.
