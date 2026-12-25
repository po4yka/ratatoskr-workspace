# Channel digest chain

How a digest of public Telegram channels goes from a request in Platform to a stored recap. `ratatoskr-channel-digests` acquires the posts and
owns the run, Knowledge writes the recap, and Platform owns the operation and the public API.

## Knowledge reads the manifest

Knowledge reads the manifest of a run with `GET /v1/manifests/{manifest_id}` on the channel-digests API, `127.0.0.1:8098`. The
identifier is the bare lowercase UUID of the manifest reference.

| Header | Value |
|---|---|
| `Authorization` | `Bearer <RATATOSKR__AUTH__SERVICE_SECRET>` |
| `x-ratatoskr-owner-id` | the bare lowercase UUID of the user, never `user:<uuid>` |
| `x-ratatoskr-digest-run-id` | a bare UUID |
| `x-ratatoskr-manifest-digest` | 64 lowercase hexadecimal characters, the sha256 of the response body |

The path template, the readiness path and the three header names are constants of `ratatoskr_channel_digest_contracts::manifest`, and
both repositories import them. Every answer has `cache-control: no-store`.

| Answer | When |
|---|---|
| `200` | `application/json`. The body is exactly the stored canonical bytes and never a new serialization. |
| `401` | The bearer is missing or wrong, or the owner header does not parse. |
| `404`, empty body | The manifest is absent, belongs to another owner, or is of another run; the digest differs; or a claim is missing or malformed. The cases cannot be told apart. |
| `410`, empty body | Owner, run and digest all match a manifest whose text was minimized. |
| `503` | The database failed. |

- Knowledge hashes the body, compares it with the digest that it asked for, and parses it with
  `ChannelDigestManifest::from_canonical_bytes`. That fails with an integrity error when a new canonical form of the
  parsed value is not equal to the input.
- `GET /ready` with the bearer and no owner header answers `200` when the database answers `select 1`, otherwise
  `503`. `/live` is `404` on this listener.
- A `410` settles the recap as `manifest_unavailable` at once, because a minimized manifest never comes back. An answer
  that is unavailable or late gets one retry. The copy that Knowledge stored in `knowledge.channel_recap_manifests` is its own
  and stays.

Tests: `ratatoskr-channel-digests/services/api/tests/api.rs`,
`ratatoskr-contracts/crates/channel-digest-contracts/tests/manifest.rs`,
`ratatoskr-knowledge/crates/knowledge/tests/channel_digest_recap_manifest.rs`.

## The manifest

- It carries the schema tag `channel_digest_manifest.v1`, its reference, the owner, the run, the window and 1 to 100
  sources. Unknown fields are refused.
- It has at most 20 different channels. Every `published_at` lies in `[window.start_at, window.end_at)`. Revision references are unique, and
  so is the triple of channel, message identifier and revision.
- A post longer than 16384 bytes of UTF-8 is cut at a character boundary and carries `content_truncated: true`. A post that Telegram
  did not give completely carries it too, and so does a longer post when the canonical text would pass 1048576 bytes. The
  `content_digest` covers the text that is left. Knowledge tells the model that such a post is only a part.
- Sources are in ascending order of publication time, channel, message identifier compared as a decimal integer, and
  revision. `validate` names the ordering rule when they are not.
- The canonical bytes are compact UTF-8 JSON with object keys in lexicographic order and no trailing newline. They do not depend
  on a map-ordering feature of a consumer.

## The public API

Platform exposes these routes to a signed-in user:

| Route | Meaning |
|---|---|
| `PUT /v1/channel-digests/subscriptions/{channel_username}` | sets a subscription, operation kind `channel_digest.subscription.set` |
| `POST /v1/channel-digests/runs` | starts a run, operation kind `channel_digest.run` |
| `GET /v1/channel-digests/subscriptions` | lists the subscriptions |
| `GET /v1/channel-digests/results` | lists the results |
| `GET /v1/channel-digests/results/{result_id}` | one result |

- The two writes require `Idempotency-Key` and answer `202` with `{operation_id, status:"accepted"}`. A repeat with the same key replays the
  stored answer and creates no second operation.
- The channel username must match `^[a-z][a-z0-9_]{4,31}$`. The route answers `400` for an uppercase letter and does not
  normalize it.
- The three reads call the channel-digests API through a typed loopback client with the shared secret and the user's identifier. They do
  not use the generic reverse proxy, which strips `Authorization`.
- Both lists take `page_size` and `cursor` and pass them on. A `cursor` that is not 1 to 512 characters of `A-Za-z0-9_-`, and an
  upstream `400`, are `400` with `platform.request.invalid`. The client then starts the list again.
- An upstream `404` stays `404`. A transport failure or a timeout is an upstream-unavailable or an upstream-timeout error, and any
  other non-success or an unparsable body is an upstream-invalid-response error. Answers have `cache-control: no-store`.
- Without a configured channel-digests API the reads answer upstream-unavailable, and the writes still work.
- `channel_digests.manage` in `GET /v1/capabilities` says that a client can offer the digests: the database is reachable, the
  bus and the listener of the digest service are configured, and its API answered the last background probe (`GET /ready`)
  with `200`. It says nothing about the Telegram session of the worker.

channel-digests serves the reads itself, with the bearer and `x-ratatoskr-owner-id`: `GET /v1/subscriptions` and `GET /v1/results` with
`page_size` 1 to 100 (default 50), and `GET /v1/results/{result_id}`. The bodies are `ChannelDigestSubscriptionPage`,
`ChannelDigestResultPage` and `ChannelDigestResultView`. The result list is newest first and holds summaries without recap
content. Both lists take `cursor`, the opaque `next_cursor` of the page before; the last page has none. A valid `page_size` above `RATATOSKR__LIMITS__PAGE_SIZE` is reduced to that limit and not refused, because
Platform sends up to 100.

- A summary and a result have the `window`, the `output_language`, the `trigger` (`on_demand` or `scheduled`) and `created_at`
  of the run, also when it failed. Runs that never reached Knowledge are not in the list.
- A result has the recap of Knowledge and `sources`: the channel, the publication time and the public link of each cited
  post, and never its text. A cited revision that the service no longer has is a citation without a source.
- `citation_count` is the number of posts that went into the recap, the same as `coverage.included_count`.
- A subscription has `read_state`, what Telegram last answered about the channel, and `read_state_at`, the time of that answer:

| `read_state` | Meaning |
|---|---|
| `not_read_yet` | No run of the owner has asked Telegram yet. It is the only state without `read_state_at` |
| `available` | Telegram resolved the name to a public channel. Its posts can still have failed to load |
| `not_found` | Telegram knows no public channel with this username |
| `unavailable` | Every request failed or was delayed, and Telegram has never answered for this subscription |

- The state belongs to the subscription, so an owner does not see the reads of another owner. A failure keeps an earlier
  answer. Setting a subscription does not ask Telegram.

Tests: `ratatoskr-platform/crates/public-api/tests/channel_digests.rs`,
`ratatoskr-platform/crates/public-api/tests/channel_digests_reads.rs`,
`ratatoskr-channel-digests/services/api/tests/api.rs`.

## Commands from Platform

- In the transaction that reserves the idempotency key and creates the operation, Platform enqueues one `CommandEnvelope`, after
  `validate_for_publish` passes. The producer is `ratatoskr-platform`, the correlation `operation:<operation_id>`, the tenant
  `user:<principal>` and the idempotency key `operation.<operation_id>`. The outbox message identifier is the command
  identifier.
- The idempotency key comes from the operation, so an HTTP retry and a redelivery become one inbox row in channel-digests.
- The window of a requested run is the 24 hours that end at acceptance, and `accepted_at` equals the window end.
- A scheduled occurrence uses the occurrence identifier as command identifier. `due_at` is the grid point of the schedule and not
  the current time. `previous_due_at` is the grid point before it, at most 7 days earlier.
- When a subscription or run command decodes far enough to give its `operation_id` and owner but fails validation, the worker enqueues a
  `failed` report with `channel_digest.command_invalid` (not retryable), marks the inbox row failed and acknowledges
  the message. Only a command that cannot be attributed is terminated without a report.

Tests: `ratatoskr-channel-digests/tests/intake.rs`, `ratatoskr-channel-digests/tests/worker_messages.rs`.

## The schedule

- At start the worker enqueues one `platform.schedule.registration_requested.v1` command with its service name, the
  schedule name `daily-digest`, the owner `RATATOSKR__SCHEDULE__OWNER_USER_ID`, the cron `RATATOSKR__SCHEDULE__CRON` (default
  `0 6 * * *`), the occurrence command type, the operation kind `channel_digest.schedule.occurrence`, an empty payload template
  and `RATATOSKR__SCHEDULE__ENABLED`. The envelope producer equals `payload.service_name`.
- An unchanged configuration is not sent again, and a changed one is. Platform upserts on service name and schedule name.
- Without an owner the worker registers nothing and logs a safe class.
- Platform has no system principal, so the owner must be an active user in `identity.users`. The handler checks that inside the registration
  transaction. Otherwise it rejects with an audit event and the log class `schedule_owner_unknown`, and writes no schedule row. The start
  log of the worker states this prerequisite.
- `ratatoskr-github` is also allowed as a registrar and has no producer wired.
- A scheduled run takes its language from `RATATOSKR__SCHEDULE__OUTPUT_LANGUAGE` (`ru` or `en`, default `ru`, worker only).

Tests: `ratatoskr-channel-digests/tests/registration.rs`,
`ratatoskr-contracts/crates/operation-contracts/tests/schedule_registration.rs`,
`ratatoskr-platform/crates/scheduling/tests/registration.rs`.

## Acquisition

- The worker pages a channel newest first and stops at the first page with a post that was published before the window starts. That page is
  processed in full, the checkpoint is `completed` and the channel is not partial. A post published exactly at the window
  start is inside.
- A page without such a post and with a next cursor continues the walk.
- A channel is partial only when the page limit is reached while every page still reached into the window, or when a provider error stops a
  walk that already has pages. A deep history behind a window that was read completely is not partial.
- `digest_runs.acquisition_incomplete` records whether a subscribed channel was unavailable or partial.
- A digest takes the newest `limits.source_count` posts of the window (100 by default), each in its latest revision. The order is
  `published_at` descending, channel ascending, then message identifier and revision identifier descending. The manifest lists the
  selected posts ascending. When more posts were eligible, the run also counts as
  incomplete, and a WARN without content gives both counts. Exactly `source_count` eligible posts are complete.

Tests: `ratatoskr-channel-digests/tests/acquisition.rs`,
`ratatoskr-channel-digests/tests/incomplete_acquisition.rs`, `ratatoskr-channel-digests/tests/executor.rs`.

## Reports

channel-digests reports with `platform.operation.reported.v1`, built from `OperationReported`. The producer is `ratatoskr-channel-digests`, aggregate and
correlation are `operation:<uuid>`, the tenant is `user:<owner>`, the message identifier is the outbox identifier, and the
semantic key is `operation:<operation_id>:<status>`.

| Point | Status | Stage, code or warning | Retryable |
|---|---|---|---|
| Subscription changed | `succeeded` | | |
| More than 20 active subscriptions | `failed` | `channel_digest.subscription_limit_reached`; the command is acknowledged | no |
| Requested run accepted | `queued` | stage `awaiting_acquisition` | |
| Acquisition starts, `accepted` to `acquiring`, same transaction | `running` | stage `acquiring` | |
| Complete acquisition, no posts | `succeeded` | no results | |
| No posts, and every channel without an answer does not exist at Telegram | `failed` | `channel_digest.channels_not_found` | no |
| Incomplete acquisition for another reason, no posts; or acquisition failed | `failed` | `channel_digest.provider_unavailable` | yes |
| Manifest cannot be built | `failed` | `channel_digest.manifest_invalid` | no |
| Recap completed | `succeeded` | result `channel-digest-result:<result_id>` of kind `channel_digest.result` | |
| Recap completed, sources omitted | `partially_succeeded` | the same result, warning `channel_digest.context_omitted` | |
| Recap completed, run incomplete | `partially_succeeded` | the same result, warning `channel_digest.acquisition_incomplete` | |
| Recap failed | `failed` | `channel_digest.recap.<safe_failure_class>` | only `provider_unavailable`, `provider_timeout`, `manifest_unavailable` |
| Run deadline passed | `failed` | `channel_digest.run_deadline_exceeded` | yes |
| Schedule occurrence fanned out | `succeeded` | stage `fanned_out`, on the occurrence operation | |

- A run without posts never completes as an empty success when its acquisition was incomplete. Its safe class is
  `channels_not_found` when the only channels without an answer are names that Telegram does not know, and
  `provider_unavailable` otherwise.
- An incomplete run with posts goes on, and its result outcome is `partial`. Both warnings can apply together. The text of
  `channel_digest.acquisition_incomplete` is "The digest does not cover every post of the window: some channels could not be read
  completely, or the window held more posts than one digest takes."
- A run and its terminal report change in one transaction. A scheduled run belongs to no Platform operation and sends no
  report.
- While the provider is down, an accepted run stays `queued` at `awaiting_acquisition`, never `acquiring`, until its
  deadline.

Tests: `ratatoskr-channel-digests/tests/operation_reports.rs`,
`ratatoskr-channel-digests/tests/incomplete_acquisition.rs`, and flow F4 of `integration/native/run.sh`.

## The run deadline

- Every 30 seconds, independent of the provider connection, a reaper fails each run in `accepted`, `acquiring` or
  `waiting_recap` whose `updated_at` is older than `RATATOSKR__LIMITS__RUN_DEADLINE_SECONDS` (default 1800, valid 60 to 86400). The
  safe class is `deadline_exceeded`.
- For a run with an operation the same transaction enqueues the one `failed` report. A report that is already queued is not
  duplicated.
- A recap that arrives later changes no state and sends no second report.

Tests: `ratatoskr-channel-digests/tests/run_deadline.rs`.

## The recap in Knowledge

- The model gives only a headline, an overview, topics, notable items and warnings. Knowledge adds the contract, prompt and
  context versions, the output language, the manifest digest, the coverage counts and, when sources were omitted, the
  warning `context_omitted_sources`. The result then passes the recap validator.
- A recap run makes at most two provider calls in total, also across a crash. A response that was received before a restart is validated without
  a new call.
- A transient failure of the recap inbox, the run lookup, the manifest attempt or the manifest load is redelivered with the delay
  `min(2 s * 2^(delivered-1), 60 s)`, and each redelivery raises `knowledge_channel_recap_redeliveries_total`. No failure code
  exists for a stuck run: the deadline in channel-digests ends it.
- The worker takes one message at a time and acknowledges progress every 10 seconds while it processes the message, so a message
  does not outlive the 30 second acknowledgement wait of the durable.
- `RATATOSKR__CHANNEL_RECAP__PROVIDER_MODE` defaults to `openrouter`, which requires the provider key when
  `RATATOSKR__CHANNEL_RECAP__ENABLED=true`. `scripted` answers with fixed text. It is accepted only when `RATATOSKR__CHANNEL_RECAP__BUS_ENDPOINT` is a loopback
  `nats://` URL and no credentials file is set, and the process logs a warning with the mode at start.
- The deletion of a tenant deletes, in its one transaction and in foreign-key order (outbox, results, attempts, manifests,
  runs, inbox), every `channel_recap_*` row of that tenant. It queues the raw-response digests in
  `knowledge.blob_erasure_queue`. `DeletionCounts` and the deletion record carry `channel_recap_rows`, and the check that a scope is
  empty includes it. The source and the archive scope do not touch these tables.

Tests: `ratatoskr-knowledge/crates/knowledge/tests/channel_recap_pipeline_resume.rs`,
`ratatoskr-knowledge/services/knowledge/tests/channel_recap_redelivery.rs`,
`ratatoskr-knowledge/crates/knowledge/tests/config.rs`,
`ratatoskr-knowledge/crates/knowledge/tests/deletion_isolation.rs`.

## Retention and withdrawal

The worker removes stored post text on a timer.

| Key | Default | Valid |
|---|---|---|
| `RATATOSKR__RETENTION__BODY_DAYS` | 30 | 8 to 3650, larger than the 7 day window bound |
| `RATATOSKR__RETENTION__SWEEP_INTERVAL_SECONDS` | 3600 | 60 to 86400 |

- A pass handles at most 5000 rows. It sets the bodies older than the retention to null and sets `minimized_at`. The
  provenance, the digests and younger bodies stay. It counts `channel_digests_bodies_minimized_total`.
- After the bodies it minimizes manifests, oldest first and in the same batch size: `canonical_text` becomes null and `minimized_at` is set when the
  run is terminal (`completed`, `partial` or `failed`) and its `window_start` is older than the same cutoff. It counts
  `channel_digests_manifests_minimized_total`. The log lines hold no content.
- Exactly one of `canonical_text` and `minimized_at` of `channel_digests.digest_manifests` is set. `sha256`, `source_count`, `channel_count`, `owner_id`,
  `run_id` and `created_at` never change.
- A post that was deleted upstream is withdrawn. After a page is stored, every stored revision counts as deleted when its message
  identifier lies in the range that the page proves and the page does not contain it. The range goes from the lowest identifier of the
  page up to, and excluding, the lowest identifier of the previous page. It has no upper bound for the first page, and a short last
  page proves down to the start of the channel. A walk that stopped at the page limit proves only the pages that it read.
- A provider error in the middle of a walk proves nothing. A post that the page marks as deleted is withdrawn the same way. A
  post without text counts as present.
- A withdrawal sets `deleted_at`, clears the body and sets `minimized_at` on all revisions of the message, and later digests exclude
  them.
- It also minimizes every manifest that holds the message, in any state of the run, because one post cannot be cut out of a text whose digest is
  stored. The table `digest_manifest_sources` links a manifest to its `(channel_id, provider_message_id)` pairs. It is
  written in the transaction that commits the manifest, and a replay does not write it.
- A recap whose manifest was withdrawn before Knowledge read it fails as `manifest_unavailable`, and a new run can be started. A
  recap that Knowledge already stored is not withdrawn.

Tests: `ratatoskr-channel-digests/tests/retention_worker.rs`,
`ratatoskr-channel-digests/tests/manifest_retention.rs`,
`ratatoskr-channel-digests/tests/deleted_posts.rs`, `ratatoskr-channel-digests/tests/revisions.rs`.

## Logs

The API and the worker install a log subscriber from `RATATOSKR__TELEMETRY__LOG_FORMAT` (`json`, the default, or `pretty`) and
`RATATOSKR__TELEMETRY__LOG_FILTER` (an `EnvFilter` directive), both validated at load. No event carries a post body, a channel name, a
token or a session byte. The worker logs the class `provider_unavailable` when the provider is down.
