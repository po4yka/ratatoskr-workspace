# Social capture lifecycle

What happens to an explicit capture of an X, Instagram or Threads post, from the command to the terminal operation
report and the published fact. It covers `ratatoskr-x`, `ratatoskr-instagram`, `ratatoskr-threads`, the capture
routing of Platform and the browser extension.

## Reports

| Report | Stage | Content |
|---|---|---|
| `queued` | `capture_queued` | no result, no error |
| `succeeded` | `capture_preserved` | one result `social.post` with the target `social_source:<uuid>`; no error, no warning |
| `failed` | `capture_unavailable` | no result, exactly one error |

- The service writes the `queued` report in the transaction that commits the capture and claims the broker message.
  Later it writes exactly one terminal report for the operation.
- The terminal report is an update that needs `reported_at is null` and inserts the outbox row. After a redelivery, or
  a stop between resolving and reporting, the service reports without a second fetch.
- A command with a valid operation and tenant, but with a permalink that the service cannot map, gets a terminal
  `failed` report with the inaccessible error. It is never acknowledged silently.
- The reports come from `ratatoskr_social_contracts::capture_report` (`queued_report`, `preserved_report`,
  `unavailable_report`, `report_envelope`). The envelope has the type `platform.operation.reported.v1`, the aggregate
  `capture:<capture_id>`, the correlation `operation:<operation_id>`, the causation `command:<command_id>` and the
  tenant `user:<owner>`.
- The contract test compares the bytes with the fixtures `social-capture-queued.json`,
  `social-capture-preserved.json`, `social-capture-deleted.json` and `social-capture-unavailable-retryable.json`.

Tests: `crates/social-contracts/tests/capture_report.rs` in `ratatoskr-contracts`,
`services/x/tests/explicit_capture_e2e.rs` in `ratatoskr-x`,
`services/instagram-archive/tests/browser_capture_e2e.rs` in `ratatoskr-instagram`,
`crates/threads-archive/tests/capture_resolution.rs` in `ratatoskr-threads`.

## Errors

| Code | Retryable | Message | Provider answer |
|---|---|---|---|
| `social.source.deleted` | no | "The post was deleted by the provider." | deleted or not found |
| `social.source.unavailable` | no | "The post cannot be retrieved publicly." | private, protected, unsupported, unparseable permalink, invalid payload |
| `social.source.unavailable` | yes | "The post could not be retrieved. Try again later." | throttle, server error, timeout or transport failure |

## Retries

- A service tries a capture at most five times (configurable). After the n-th transient failure it waits
  `min(30 s * 4^(n-1), 30 min)`: 30 seconds, 2 minutes, 8 minutes, 30 minutes.
- The fifth transient failure is the terminal retryable report. So a capture ends within one hour, far below the 24
  hour reaper of stale operations in Platform.
- A permanent class ends the capture on the first attempt.
- The resolver is its own task, not part of the consumer loop.
- A capture that ended has `next_attempt_at` at or before `reported_at`, so it never reads as a pending retry.

Tests: `crates/x-sync/tests/public_capture/retry.rs`, `crates/x-sync/tests/public_capture/outcomes.rs` in `ratatoskr-x`;
`crates/instagram-archive/tests/capture_resolution.rs` in `ratatoskr-instagram`;
`crates/threads-archive/tests/capture_resolution.rs` in `ratatoskr-threads`.

## Public lookup

A service with a capture consumer also needs its lookup. When the bus is configured and the lookup is not, the process
exits with code 78.

| Service | Needs | Rule |
|---|---|---|
| X | a bearer token file and an HTTPS API base | app-only bearer; a protected post is unavailable, never preserved |
| Instagram | an endpoint and an access token file | Meta's oEmbed on `graph.facebook.com` or `graph.instagram.com` only, HTTPS only, no redirects, 3 seconds to connect, 10 seconds in total, a body of at most 256 KiB |
| Threads | an oEmbed endpoint and an absolute raw-object root | the approved oEmbed client, without a credential |

- Credentials are never logged. Instagram redacts the URL in its errors.
- X also reads `RATATOSKR__PUBLIC_CAPTURE__EXTRA_CA_FILE`: an absolute, readable PEM file with at least one
  certificate, checked at start. Its certificates are added to the trust anchors of the public-capture client only.
  Without the key nothing changes. Instagram and Threads have no such key.

Tests: `crates/instagram-archive/tests/public_surface.rs` in `ratatoskr-instagram`,
`crates/threads-archive/tests/public_resolution.rs` in `ratatoskr-threads`.

## Ownership and repeated captures

- X takes the owner from the tenant of the command envelope. A command without a tenant is a poison command. The
  capture path never reads the shared post table of the provider, an account table or any account-keyed table. So when
  a second user captures a post, it is fetched again for that user, and nothing stored for the first user is shown.
- When the owner captures a post again, X fetches it again, reports success, and sends `social.source.updated.v1` only
  when the content digest changed.
- Instagram keeps one operation row for each command, because captures deduplicate on user and canonical URL. A new
  capture resets an unavailable record to accepted. On a resolved record it reports `preserved` without a fetch.
- Threads keeps the operation on the capture row and reports the real `social_source_id`, read after the write.

## Facts

- `social.source.captured.v1`, `social.source.updated.v1` and `social.source.removed.v1` are stored in the outbox of the
  producer as complete envelopes: producer `ratatoskr-x`, `ratatoskr-instagram` or `ratatoskr-threads`, aggregate
  `social_source:<id>`, tenant `user:<owner>`.
- Each service has one relay with a closed map from type to subject, the removal included, and sends the rows in
  order.
- Instagram without a configured bus starts no publisher, and its rows wait unpublished. A log line never marks a row
  as published.

Tests: `crates/threads-archive/tests/nats_browser_capture.rs` in `ratatoskr-threads`,
`services/instagram-archive/tests/nats_transport.rs` in `ratatoskr-instagram`.

## Instagram digest and time

- The content digest is the SHA-256 of the canonical JSON of the domain `instagram.snapshot-content`, the canonical
  permalink, the shortcode, the caption or null, the upstream state (`available`, `deleted` or `unavailable`) and the
  media of the snapshot. One function builds it.
- `captured_at` of a captured fact is the capture time. In an updated fact it is the time when the current revision was
  resolved, never earlier than the capture.
- So a changed caption, or a post that was deleted upstream, gives another digest and a later time, and Knowledge
  analyses it again.
- A completion links to a capture only when its digest is the digest of the current snapshot.

Tests: `crates/instagram-archive/tests/snapshot_digest.rs` in `ratatoskr-instagram`.

## Deleted at the provider

- When X finds a post deleted and `(owner, provider_post_id)` has a stored source, one transaction deletes the source
  row and enqueues one `social.source.removed.v1`. The report is still `failed` with `social.source.deleted`.
- The payload is `{social_source_id, owner, reason, removed_at}`. The reason is `retention_policy`, because the closed
  list has no value for a deletion by the provider.
- An inaccessible or transient outcome removes nothing: the app-only token cannot tell a protected post from a
  restricted one.
- A later capture of a restored post is a new source, admitted because its capture time is after the removal.
- The compliance lane of X is dormant and does not follow this rule.

Tests: `crates/x-sync/tests/public_capture/removal.rs` in `ratatoskr-x`.

## Bookmarks of X

- A bookmark is not an explicit capture: it has no operation and no report. The program `ratatoskr-x-bookmarks` reads
  the bookmarks of a connected account through the paid API and stores them as sources. The service does not run it.
- Exit status 75 means that the same command can go on later, 77 that the owner has to act, and 78 that the
  configuration is not usable.
- X lists the 800 newest bookmarks at most and does not say that a list is complete. The program therefore never
  concludes that a bookmark was removed.

Specs: `docs/specs/live-bookmark-source.md` and `docs/specs/bookmark-incremental-scan.md` in `ratatoskr-x`.

## Permalinks

| Provider | Hosts | Path in the extension |
|---|---|---|
| X | `x.com`, `www.x.com`, `mobile.x.com`, `twitter.com`, `www.twitter.com`, `mobile.twitter.com` | `^/[A-Za-z0-9_]{1,15}/status/[0-9]{1,19}/?$` |
| Instagram | `instagram.com`, `www.instagram.com` | `^/(?:[^/]+/)?(?:p\|reel\|reels\|tv)/[A-Za-z0-9_-]{1,64}/?$` |
| Threads | `threads.net`, `www.threads.net`, `threads.com`, `www.threads.com` | `^/@[A-Za-z0-9._]{1,30}/post/[A-Za-z0-9_-]{1,128}/?$` |

- The extension uses exactly these expressions, so it never promises a lane that then refuses the link. A status id of
  20 digits, a Threads handle of 31 characters or a code of 129 characters gets no social lane.
- Platform checks only the host. A capture without a `social` member goes to the generic extractor.
- The services are looser on purpose. X accepts any handle, and `statuses` as well as `status`. Instagram accepts more
  hosts and any username segment.
- Threads canonicalizes to `www.threads.net`. It checks for ASCII and percent escapes only in the authority and the
  path, and refuses a handle or a path with a `%` or a non-ASCII byte with typed errors. It drops the query and the
  fragment without a check, limits the whole raw input to 2048 characters, and keeps the original input byte for byte.

Tests: `crates/public-api/tests/capture.rs` in `ratatoskr-platform`, `tests/social-capture-routing.test.ts` in
`ratatoskr-browser-extension`, `crates/threads-archive/tests/permalink.rs` in `ratatoskr-threads`, and flow F5 of the
native smoke (`integration/native/flows/f5-social-captures.sh`) when it is run.

## Time from the browser extension

- `captured_at` is RFC 3339 UTC with a literal `Z`: seconds precision when the fraction is zero, otherwise the fraction
  without trailing zeros. The pattern is `^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d{0,8}[1-9])?Z$`.
- The contract accepts `2026-08-27T09:30:00.12Z` and refuses `2026-08-27T09:30:00.120Z`.
- The extension puts the time into this form in one place, when it sends. A queued draft with a trailing zero is
  repaired and not dropped.

Tests: `tests/wire-timestamp.test.ts` in `ratatoskr-browser-extension`,
`crates/social-contracts/tests/browser_capture_command.rs` in `ratatoskr-contracts`.
