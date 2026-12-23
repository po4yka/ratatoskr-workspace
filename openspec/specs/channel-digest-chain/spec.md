# channel-digest-chain Specification

## Purpose
The chain that turns a scheduled or on-demand channel digest into a stored recap: the commands from
Platform, the manifest that Knowledge reads from channel-digests, and the reports, bounds and
deletion rules of each step.

## Requirements

### Requirement: Knowledge reads a digest manifest from channel-digests through one contract

Knowledge SHALL read the manifest of a digest run with `GET /v1/manifests/{manifest_id}` on the channel-digests API (`127.0.0.1:8098`), where the identifier is the bare lowercase UUID of the manifest reference. The request SHALL carry `Authorization: Bearer <RATATOSKR__AUTH__SERVICE_SECRET>`, `x-ratatoskr-owner-id` (the bare lowercase UUID of the user, never `user:<uuid>`), `x-ratatoskr-digest-run-id` (a bare UUID) and `x-ratatoskr-manifest-digest` (64 lowercase hexadecimal characters, the sha256 of the response body). The path template, the readiness path and the three header names are constants of `ratatoskr_channel_digest_contracts::manifest`, and both repositories SHALL import them. The response SHALL be `200`, `application/json`, `cache-control: no-store`, with a body that is exactly the stored canonical manifest bytes and never a re-serialization. A missing or wrong bearer, or an owner header that does not parse, SHALL be `401`. An absent manifest, a manifest of another owner, a run identifier that differs from the manifest's run, and a digest that differs from the stored one SHALL all be `404` with an empty body, indistinguishable from one another.

#### Scenario: A claim does not match the stored manifest

- **WHEN** Knowledge sends a digest header that differs from the stored sha256
- **THEN** channel-digests answers `404` with an empty body, the same as for an absent manifest, verified by `services/api/tests/api.rs` in `ratatoskr-channel-digests`

#### Scenario: Knowledge verifies what it read

- **WHEN** Knowledge receives the body
- **THEN** it hashes the bytes, compares them with the digest it asked for, and parses them with `ChannelDigestManifest::from_canonical_bytes`, which fails with an integrity error when re-canonicalizing the parsed value does not reproduce the input, verified by `crates/channel-digest-contracts/tests/manifest.rs` in `ratatoskr-contracts` and `crates/knowledge/tests/channel_digest_recap_manifest.rs` in `ratatoskr-knowledge`

#### Scenario: Readiness of the API listener

- **WHEN** a caller sends `GET /ready` with the bearer and no owner header
- **THEN** the API answers `200` when the database answers `select 1` and `503` otherwise, with `cache-control: no-store`, and `/live` is `404` on that listener

### Requirement: The manifest is a closed, verified artifact

`ChannelDigestManifest` SHALL carry the schema tag `channel_digest_manifest.v1`, the manifest reference, the owner, the digest run, the window and from 1 to 100 sources, SHALL reject unknown fields, and SHALL validate that: there are at most 20 distinct channels; every `published_at` lies within `[window.start_at, window.end_at)`; revision references are unique; the triple of channel, message identifier and revision is unique; and the sources are ordered ascending by publication time, channel, message identifier compared as a decimal integer, and revision. Canonical bytes SHALL be compact UTF-8 JSON with object keys in lexicographic order and no trailing newline, produced without depending on a map-ordering feature of any consumer.

#### Scenario: Sources are out of order

- **WHEN** a manifest lists sources in an order other than the one stated
- **THEN** `validate` fails and names the ordering rule

### Requirement: The read API exposes typed views to Platform

channel-digests SHALL answer, with the bearer and `x-ratatoskr-owner-id`, `GET /v1/subscriptions?page_size=1..100` (default 50), `GET /v1/results?page_size=1..100` (the owner's results, newest first, summaries only, no recap content) and `GET /v1/results/{result_id}`, with bodies defined by `ChannelDigestSubscriptionPage`, `ChannelDigestResultPage` and `ChannelDigestResultView` in the contracts. The query parameter SHALL be `page_size`. Platform SHALL expose `PUT /v1/channel-digests/subscriptions/{channel_username}`, `POST /v1/channel-digests/runs`, `GET /v1/channel-digests/subscriptions`, `GET /v1/channel-digests/results` and `GET /v1/channel-digests/results/{result_id}` to a signed-in user. The two writes SHALL require `Idempotency-Key`, answer `202` with `{operation_id, status:"accepted"}`, and create operations of kind `channel_digest.subscription.set` and `channel_digest.run`. The three reads SHALL call the channel-digests API through a typed loopback client with the shared secret and the caller's user identifier, and SHALL NOT use the generic reverse proxy, which strips `Authorization`. The channel username SHALL already match `^[a-z][a-z0-9_]{4,31}$` and SHALL NOT be case-normalized by the route. An upstream `404` SHALL be `404`; a transport failure or timeout SHALL be an upstream-unavailable or upstream-timeout error; any other non-success or unparsable body SHALL be an upstream-invalid-response error. Responses SHALL carry `cache-control: no-store`.

#### Scenario: A user subscribes and requests a run

- **WHEN** a signed-in user sends `PUT /v1/channel-digests/subscriptions/{name}` and then `POST /v1/channel-digests/runs` with idempotency keys
- **THEN** each answers `202`, and repeating a request with the same key replays the stored answer without a second operation, verified by `crates/public-api/tests/channel_digests.rs` in `ratatoskr-platform`

#### Scenario: A username is mixed case

- **WHEN** the path parameter has an uppercase letter
- **THEN** the route answers `400` instead of normalizing it

#### Scenario: Reads without a configured channel-digests API

- **WHEN** Platform has no channel-digests listener configured
- **THEN** the three read routes answer upstream-unavailable while the two command routes still work, verified by `crates/public-api/tests/channel_digests_reads.rs`

### Requirement: Platform commands the chain through typed envelopes

For a subscription or a run, Platform SHALL, in the transaction that reserves the idempotency key and creates the operation, enqueue one `CommandEnvelope` with producer `ratatoskr-platform`, correlation `operation:<operation_id>`, tenant `user:<principal>`, and an idempotency key derived from the operation (`operation.<operation_id>`), after `validate_for_publish` passes. The outbox message identifier SHALL be the command identifier. A run's window SHALL be the 24 hours ending at acceptance, with `accepted_at` equal to the window end. A scheduled occurrence SHALL use the occurrence identifier as the command identifier, `due_at` as the schedule grid point and not the current time, and `previous_due_at` as the grid point before it, no more than 7 days earlier.

#### Scenario: An HTTP retry and a redelivery collapse

- **WHEN** the same request is replayed by Platform's ledger and the outbox then redelivers the command
- **THEN** channel-digests records one inbox row, because the idempotency key derives from the operation identifier

### Requirement: Channel-digests registers its own schedule

At worker start, channel-digests SHALL enqueue one `platform.schedule.registration_requested.v1` command with its service name, the schedule name `daily-digest`, the owner `RATATOSKR__SCHEDULE__OWNER_USER_ID`, the cron `RATATOSKR__SCHEDULE__CRON` (default `0 6 * * *`), the occurrence command type, the operation kind `channel_digest.schedule.occurrence`, an empty payload template and `RATATOSKR__SCHEDULE__ENABLED`. The envelope producer SHALL equal `payload.service_name`. An unchanged configuration SHALL NOT be sent again and a changed one SHALL register again; Platform upserts on service name and schedule name. With no owner configured, channel-digests SHALL register nothing and log a safe class. `ratatoskr-github` stays allowlisted as a registrar and has no producer wired. The owner user SHALL exist in `identity.users`, because Platform has no system principal.

#### Scenario: Configuration changes

- **WHEN** the cron expression changes between two starts
- **THEN** one new registration command is enqueued, and an unchanged restart enqueues none, verified by `tests/registration.rs` in `ratatoskr-channel-digests` and `crates/operation-contracts/tests/schedule_registration.rs` in `ratatoskr-contracts`

### Requirement: Every step of a digest run is reported with the same vocabulary

channel-digests SHALL report through `platform.operation.reported.v1`, built from `OperationReported` and wrapped in an event envelope with producer `ratatoskr-channel-digests`, aggregate `operation:<uuid>`, correlation `operation:<uuid>` and tenant `user:<owner>`, published with the outbox identifier as message identifier. The semantic key SHALL be `operation:<operation_id>:<status>`. The report points are: a subscription change applied is `succeeded`; one rejected by the limit of 20 active subscriptions is `failed` with code `channel_digest.subscription_limit_reached`, not retryable, and its command is acknowledged; an accepted on-demand run is `queued` at stage `awaiting_acquisition`, and the transition from `accepted` to `acquiring` enqueues, in the same transaction, the report `running` at stage `acquiring`; a run whose acquisition was complete and selected no sources is `succeeded` with no results, atomically with the run's completion; a run whose sources are empty and whose acquisition was incomplete is `failed` with `channel_digest.provider_unavailable`, retryable, and safe class `provider_unavailable`, and never completes empty; a run with sources and an incomplete acquisition proceeds, its result outcome is `partial`, and its terminal report is `partially_succeeded` with the warning `channel_digest.acquisition_incomplete` ("Some channels could not be read completely in this window.") in addition to `channel_digest.context_omitted` when that also applies; a Knowledge completion is `succeeded` or, when sources were omitted, `partially_succeeded` with one warning `channel_digest.context_omitted`, in both cases with the result `channel-digest-result:<result_id>` of kind `channel_digest.result`; a Knowledge failure is `failed` with code `channel_digest.recap.<safe_failure_class>`, retryable only for `provider_unavailable`, `provider_timeout` and `manifest_unavailable`; an acquisition failure is `failed` with `channel_digest.provider_unavailable`, retryable, atomically with the run's failure; a manifest that cannot be built is `failed` with `channel_digest.manifest_invalid`, not retryable; a schedule occurrence fanned out is `succeeded` at stage `fanned_out` on the occurrence operation. A scheduled digest run belongs to no Platform operation and SHALL emit no report. Acquisition SHALL page a channel newest first and stop at the first page that contains a post published before the digest window starts: that post proves every later one older, the checkpoint is `completed` and the channel is not partial, and a post published exactly at the window start is inside the window. A page with no such post and a next cursor SHALL continue, a page that straddles the window start SHALL be processed in full before the walk stops, and a channel SHALL be partial only when the page limit is reached while every page so far still reached into the window, or when a provider error stops a walk that already has pages. Acquisition SHALL record per run, in `digest_runs.acquisition_incomplete`, whether any subscribed channel ended unavailable or reported itself partial; a deep history behind a window that was read completely is not partial.

#### Scenario: Knowledge reports a failed recap

- **WHEN** Knowledge publishes a recap failure with a safe failure class
- **THEN** the digest run's operation reaches `failed` with that class in the error code and the retryable flag from the list above, verified by `tests/operation_reports.rs` in `ratatoskr-channel-digests`

#### Scenario: The provider is down when a run is accepted

- **WHEN** an on-demand run is accepted while the provider connection is down
- **THEN** the operation reads `queued` at `awaiting_acquisition`, never `acquiring`, and fails at its deadline with `channel_digest.run_deadline_exceeded`, verified by `tests/incomplete_acquisition.rs` and the deadline tests of `ratatoskr-channel-digests` and flow F4 of the native smoke when it is run

#### Scenario: One channel errors and the other returns nothing

- **WHEN** acquisition ends with one channel unavailable and the other without posts
- **THEN** the run fails with `channel_digest.provider_unavailable` instead of completing as an empty success, verified by `tests/incomplete_acquisition.rs`; the same behaviour for a truncated window is not reachable in the native smoke, which has no MTProto credentials

#### Scenario: A deep history behind a window read on the first page

- **WHEN** a channel's history is deeper than the page limit times the page size and the window is satisfied on the first page
- **THEN** acquisition makes one provider page call, the report is not partial, the run is `succeeded` and the checkpoint is `completed`, verified by the acquisition tests of `ratatoskr-channel-digests` with PostgreSQL and a scripted provider

#### Scenario: A quiet channel with a deep history

- **WHEN** no post of a channel falls in the window although its history is deep
- **THEN** the run completes as an empty success with no sources instead of failing with `channel_digest.provider_unavailable`

#### Scenario: A window longer than the page limit

- **WHEN** the window spans more full pages than the page limit
- **THEN** the report is partial and the terminal report carries `channel_digest.acquisition_incomplete`; this path is covered by repository tests only, because the native smoke has no MTProto credentials

### Requirement: Knowledge composes the stored recap itself

The model SHALL be asked for a headline, an overview, topics, notable items and warnings only. Knowledge SHALL compose the stored recap, filling the contract, prompt and context versions, the output language, the manifest digest and the coverage counts from its own state, and SHALL add the `context_omitted_sources` warning itself when sources were omitted. The result SHALL then pass the existing recap validator. A recap run SHALL resume after a crash from its durable state with at most two provider calls in total.

#### Scenario: A run is interrupted after a response arrived

- **WHEN** the worker restarts when a response was received but not yet validated
- **THEN** the stored response is validated without a new provider call, verified by `crates/knowledge/tests/channel_recap_pipeline_resume.rs` in `ratatoskr-knowledge`

### Requirement: An on-demand digest run always reaches a terminal state

The channel-digests worker SHALL run a reaper every 30 seconds, independent of the provider connection. A run in `accepted`, `acquiring` or `waiting_recap` whose `updated_at` is older than `RATATOSKR__LIMITS__RUN_DEADLINE_SECONDS` (default 1800, validated 60..=86400) SHALL become `failed` with the safe class `deadline_exceeded`, and for a run that owns a Platform operation the same transaction SHALL enqueue one `failed` operation report with error code `channel_digest.run_deadline_exceeded` and `retryable = true`, keyed so that a report already queued for the operation is not duplicated. A scheduled run has no operation and is failed the same way without a report. A late completion or failure fact from Knowledge for a run the reaper already failed SHALL change no state and enqueue no second report.

#### Scenario: Knowledge never answers

- **WHEN** a run waits for a recap that never arrives
- **THEN** after the deadline the run is `failed`, Platform shows the operation `failed` with `channel_digest.run_deadline_exceeded`, and exactly one report was published, verified by `tests/run_deadline.rs` in `ratatoskr-channel-digests`

#### Scenario: The recap arrives after the reaper

- **WHEN** Knowledge's completion fact arrives for a run that is already `failed`
- **THEN** the state and the single report are unchanged

### Requirement: A command that can be attributed is rejected with a report

When a subscription or run command decodes far enough to know its `operation_id` and owner but fails validation in the worker, the worker SHALL enqueue a `failed` report with error code `channel_digest.command_invalid` and `retryable = false`, mark the inbox row failed and acknowledge the message. Only a command that cannot be attributed SHALL be terminated without a report.

#### Scenario: A run command names an invalid window

- **WHEN** the worker receives a run command with a known operation and an invalid request
- **THEN** the operation ends `failed` with `channel_digest.command_invalid` instead of staying `running`

### Requirement: Knowledge's recap intake redelivers with growing delay

A transient failure of the recap inbox, the run lookup, the manifest attempt or the manifest load SHALL be negatively acknowledged with the delay `min(2 s * 2^(delivered-1), 60 s)` computed from the message's delivery count, so the loop never runs hotter than once per minute after the sixth delivery. Each redelivery SHALL increment `knowledge_channel_recap_redeliveries_total`. No new failure code is introduced: terminal failure of a stuck run is the channel-digests deadline.

#### Scenario: The run store fails persistently

- **WHEN** the run store fails on every delivery
- **THEN** the delays grow to 60 seconds and stay there, verified by `services/knowledge/tests/channel_recap_redelivery.rs` in `ratatoskr-knowledge`

### Requirement: The worker's intake and the read API stay within their bounds

The worker's `RATATOSKR__CHANNEL_RECAP__FETCH_BATCH` SHALL default to 1 and the worker SHALL send an in-progress acknowledgement every 10 seconds while a message is being processed, so a prefetched batch cannot outlive the 30 second ack wait of Knowledge's recap durable. The read API SHALL clamp `page_size` to its configured `RATATOSKR__LIMITS__PAGE_SIZE` instead of answering `400` for a larger valid request, because Platform sends up to 100.

#### Scenario: Platform asks for a page larger than the configured limit

- **WHEN** Platform requests `page_size=100` and the API limit is lower
- **THEN** the API answers `200` with at most the limit, verified by `services/api/tests/api.rs` in `ratatoskr-channel-digests`

### Requirement: Scheduled runs take their language from the worker's configuration

A scheduled run SHALL take its `output_language` from `RATATOSKR__SCHEDULE__OUTPUT_LANGUAGE` (`ru` or `en`, default `ru`, strict, worker only) instead of a schema default. The schedule registration payload and the contracts are unchanged.

#### Scenario: The operator chooses English

- **WHEN** the worker is configured with `en` and a scheduled occurrence runs
- **THEN** the run's output language is `en`

### Requirement: Platform refuses a schedule whose owner is not an active user

The schedule registration handler SHALL check `identity.users` for the owner inside the registration transaction and SHALL answer a rejection, with an audit event and the safe log class `schedule_owner_unknown`, when the user does not exist or is not active. The channel-digests worker's startup log SHALL state the same prerequisite.

#### Scenario: The configured owner is a random UUID

- **WHEN** the worker registers its schedule with an owner that is not a user
- **THEN** no schedule row is written and the rejection is audited, verified by `crates/scheduling/tests/registration.rs` in `ratatoskr-platform`

### Requirement: Knowledge's tenant deletion covers the channel recap tables

Tenant-scope deletion SHALL delete, inside the same transaction as the existing deletions and in foreign-key order (outbox, results, attempts, manifests, runs, inbox), every `channel_recap_*` row whose owner is the tenant, and SHALL queue the raw-response digests of the deleted attempts in `knowledge.blob_erasure_queue`. `DeletionCounts` and the deletion record SHALL carry `channel_recap_rows`, and the scope-empty check SHALL include it. Source and archive scope SHALL NOT touch these tables.

#### Scenario: A tenant is deleted after a recap

- **WHEN** a tenant with recap rows is deleted
- **THEN** every recap table is empty for that tenant, another tenant's rows are untouched, and the raw responses are queued for erasure, verified by `crates/knowledge/tests/deletion_isolation.rs` in `ratatoskr-knowledge`

### Requirement: The recap provider is never scripted by default

Knowledge's `RATATOSKR__CHANNEL_RECAP__PROVIDER_MODE` SHALL default to `openrouter`, which requires the provider API key when the recap is enabled. `scripted` SHALL be accepted only when `RATATOSKR__CHANNEL_RECAP__BUS_ENDPOINT` is a loopback `nats://` URL without a credentials file, and the process SHALL log a warning naming the mode at startup.

#### Scenario: An operator enables the recap and nothing else

- **WHEN** only `RATATOSKR__CHANNEL_RECAP__ENABLED=true` is set
- **THEN** the service demands the OpenRouter key instead of serving fixed text, verified by `crates/knowledge/tests/config.rs` in `ratatoskr-knowledge`

### Requirement: Both channel-digests binaries log through a configured subscriber

The API and the worker SHALL install a tracing subscriber from `RATATOSKR__TELEMETRY__LOG_FORMAT` (`json`, the default, or `pretty`) and `RATATOSKR__TELEMETRY__LOG_FILTER` (an `EnvFilter` directive string), both accepted by both roles and validated at load. No event SHALL carry a post body, a channel name, a token or a session byte.

#### Scenario: Library code warns

- **WHEN** library code of either binary emits a `tracing::warn!`
- **THEN** the line reaches the process output in the configured format, verified by one test per binary in `ratatoskr-channel-digests`, and the worker's log holds the closed class `provider_unavailable` when the provider is down
