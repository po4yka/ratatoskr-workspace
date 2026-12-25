# Social capture lifecycle

What happens to an explicit capture of an X, Instagram or Threads post, from the command to the terminal operation
report and the published fact. It covers `ratatoskr-x`, `ratatoskr-instagram`, `ratatoskr-threads`, the capture
routing of Platform and the browser extension.

## Who reads the post

| Provider | The service knows the post from | Request to the provider |
|---|---|---|
| Instagram, Threads | the text that the browser extension read on the open page, or only the link | none, for no capture |
| X | the text of the extension, or the paid API of X for a link without a text | none for a capture with a text or a post whose text is known; otherwise one, within the daily limit, with the retries below |

- A capture with `acquisition` `browser_extension` may carry `text`: at most 65,536 bytes of UTF-8. A capture of
  another acquisition carries none, and a text of white space only counts as none. X ignores a text in another
  acquisition.
- A text belongs to the user who sent it. No other user of the archive sees it, and no log line holds it.
- A capture without a text never removes a text that the archive knows. Another text for the same post is a new
  revision. The current text is the one of the command that Platform accepted last, by the `issued_at` of its envelope.
  For X, a text of the API wins over a text of the extension, whichever comes first.
- A link that the user sent (`sent_link`: the bot, a phone, the web client) is a complete capture without a text. The
  text can come later, when the user captures the post with the extension.

## Reports

| Report | Stage | Content |
|---|---|---|
| `queued` | `capture_queued` | no result, no error |
| `running` | `analysis` | one result `social.post` with the target `social_source:<uuid>`; the operation waits for Knowledge |
| `succeeded` | `capture_preserved` | the same result; no error, no warning |
| `failed` | `capture_unavailable` | no result, exactly one error |

- Instagram and Threads answer a command in the transaction that claims the broker message. X and Threads write the
  `queued` report first, and Instagram does not.
- When the archive knows a text of the post for this user, the report is `running` with the stage `analysis`, and the
  fact carries `operation_id`. Knowledge then writes the terminal report
  ([social-analysis-intake.md](social-analysis-intake.md)). When no text is known, nobody can analyse the post, so the
  service itself writes `succeeded` with the stage `capture_preserved`. Instagram and Threads then publish a fact without
  an operation, and X publishes none.
- X writes the `queued` report in the transaction that commits the capture and claims the broker message. For a capture
  whose text is known, that transaction also holds the fact and the `running` report. For another link a worker writes
  the last report of X later, exactly once: the update needs `reported_at is null` and inserts the outbox row.
- A command with a valid operation and tenant, but with a permalink that the service cannot map, gets a terminal
  `failed` report with the inaccessible error. It is never acknowledged silently.
- The reports come from `ratatoskr_social_contracts::capture_report` (`queued_report`, `handed_over_report`,
  `preserved_report`, `unavailable_report`, `report_envelope`). The envelope has the type
  `platform.operation.reported.v1`, the aggregate `capture:<capture_id>`, the correlation `operation:<operation_id>`,
  the causation `command:<command_id>` and the tenant `user:<owner>`.
- The contract test compares the bytes with the fixtures `social-capture-queued.json`,
  `social-capture-handed-over.json`, `social-capture-preserved.json`, `social-capture-deleted.json` and
  `social-capture-unavailable-retryable.json`.

Tests: `crates/social-contracts/tests/capture_report.rs` in `ratatoskr-contracts`,
`crates/x-capture/tests/text_capture.rs` and `services/x/tests/explicit_capture_e2e.rs` in `ratatoskr-x`,
`crates/instagram-archive/tests/capture_text.rs` and `services/instagram-archive/tests/browser_capture_e2e.rs` in
`ratatoskr-instagram`, `crates/threads-archive/tests/browser_capture_command.rs` and
`crates/threads-archive/tests/capture_text.rs` in `ratatoskr-threads`, and flow F5 of the native smoke
(`integration/native/flows/f5-social-captures.sh`) when it is run.

## Errors

| Code | Retryable | Message | Provider answer |
|---|---|---|---|
| `social.source.deleted` | no | "The post was deleted by the provider." | deleted or not found |
| `social.source.unavailable` | no | "The post cannot be retrieved publicly." | private, protected, unsupported, unparseable permalink, invalid payload |
| `social.source.unavailable` | yes | "The post could not be retrieved. Try again later." | none: the contract has this report, and no service sends it |

Instagram and Threads use only `social.source.unavailable` with `retryable` false: for a permalink that they cannot map,
and for a command that Platform issued before the user removed the post.

X uses the second row also for a command that Platform issued at or before the time when X said that the post is deleted.
Only an answer of X about the post, or an invalid command, ends as `failed`. When X gives no text for another reason, the
user keeps the link.

## Retries of X

- X tries a link without a known text at most five times (configurable). A throttle, a server error, a timeout, a
  transport failure and a refused token are transient. After the n-th transient failure it waits
  `min(30 s * 4^(n-1), 30 min)`: 30 seconds, 2 minutes, 8 minutes, 30 minutes.
- The fifth transient failure ends the attempts. The link is preserved without a text, and the operation ends as
  `succeeded` with the stage `capture_preserved`. So a capture ends within one hour, far below the 24 hour reaper of
  stale operations in Platform.
- A permanent class ends the capture on the first attempt.
- The resolver is its own task, not part of the consumer loop.
- A capture that ended has `next_attempt_at` at or before `reported_at`, so it never reads as a pending retry.

Tests: `crates/x-sync/tests/public_capture/retry.rs`, `crates/x-sync/tests/public_capture/outcomes.rs` in `ratatoskr-x`.

## Paid lookup of X

- Nothing is required: the service starts without a key of X. With a bearer token file, X reads a link without a text
  through the paid app-only API. The two prices of a captured post and the two daily limits are then required, and without
  them the process exits with code 78.
- The daily limit counts posts and money for the whole X app, bookmark pages and captured links together. The highest
  cost of a read is charged before the request and corrected by the answer.
- Without the token, when the day has no room, or when X answers 402, nothing more is sent. The link is preserved without
  a text, and the operation ends as `succeeded` with the stage `capture_preserved`. X does not read it on the next day by
  itself. A later capture of the link asks again, and the extension can add the text for free.
- The token is app-only, so a protected post is inaccessible for this lookup. Its text can come only from the extension.
  The token is never logged.
- `RATATOSKR__PUBLIC_CAPTURE__EXTRA_CA_FILE` is optional: an absolute, readable PEM file with at least one certificate,
  checked at start. Its certificates are added to the trust anchors of this client only.

## Ownership and repeated captures

- X takes the owner from the tenant of the command envelope. A command without a tenant is a poison command. The
  capture path never reads the shared post table of the provider, an account table or any account-keyed table. So when
  a second user sends a link, it is fetched again for that user, and nothing stored for the first user is shown.
- X never pays twice for a text that this user has through a capture. So it does not notice an edit of that post.
- Instagram keeps one capture for each user and canonical URL, and one operation row for each command. Threads keeps one
  capture for each user and idempotency key, so the same permalink under another key is another capture of the same post.
- The place of a captured post in the list of a service is the time when Platform issued the first command for it
  (`collected_at` of the read routes), unless an export or a sync of the account brought the post before. A later capture
  or a later text does not move it.
- When a text is known, each new capture of the post publishes `social.source.updated.v1` with its operation, also when
  nothing changed. Knowledge ends that operation with the analysis that exists, without a new provider call. Without a
  known text a repeated capture publishes nothing.

## Facts

- `social.source.captured.v1`, `social.source.updated.v1` and `social.source.removed.v1` are stored in the outbox of the
  producer as complete envelopes: producer `ratatoskr-x`, `ratatoskr-instagram` or `ratatoskr-threads`, aggregate
  `social_source:<id>`, tenant `user:<owner>`.
- Each service has one relay with a closed map from type to subject, the removal included, and sends the rows in
  order.
- Each fact has a new `event_id`, a UUIDv7 made when the fact is recorded, never from `captured_at`. Knowledge orders a
  removal against a later capture by the time in it.
- A fact of Instagram and Threads without a text gives Knowledge a saved link and nothing to analyse. X sends no fact for
  a link without a text. The first text makes the `captured` fact, with the same `social_source_id`.
- A text of the extension for X has no `author` in the fact, because the contract needs the provider id of the author. The
  `permalink` holds the handle.
- A log line never marks a row as published.

Tests: `crates/threads-archive/tests/nats_browser_capture.rs` in `ratatoskr-threads`,
`services/instagram-archive/tests/nats_transport.rs` in `ratatoskr-instagram`.

## Digest and time

- The content digest depends on the post and its text, not on the time, the operation or the way it came. So the same
  text gives no second analysis, and another text gives a new one.
- `captured_at` is the time that the device of the user stated. It is evidence, and no service orders by it. Knowledge takes the
  fact with the greatest `event_id` as the current one ([rule](knowledge-ingest-limits.md#which-delivery-is-current)).
- A completion links to a capture only when its digest is the digest of the current snapshot.

Specs: `docs/specs/social-source-publishing.md` in `ratatoskr-instagram` and in `ratatoskr-threads`.

## Deleted at the provider

- When X finds a post deleted, one transaction keeps the time, deletes the stored source of `(owner, provider_post_id)`,
  and enqueues one `social.source.removed.v1` when a fact about the source was published. The report is `failed` with
  `social.source.deleted`. X asks only for a post without a known text, so it does not notice the deletion of a post whose
  text it has.
- The payload is `{social_source_id, owner, reason, removed_at}`. The reason is `retention_policy`, because the closed
  list has no value for a deletion by the provider.
- An inaccessible or transient outcome removes nothing: the app-only token cannot tell a protected post from a
  restricted one.
- A command that Platform issued at or before that time is refused. A later capture of a restored post is a new source.
- The compliance lane of X is dormant and does not follow this rule.

Tests: `crates/x-sync/tests/public_capture/removal.rs` in `ratatoskr-x`.

## Bookmarks of X

- A bookmark is not an explicit capture: it has no operation and no report. The program `ratatoskr-x-bookmarks` reads
  the bookmarks of each connected account through the paid API and stores them as sources. The service does not run it:
  `ratatoskr-x-bookmarks.timer` starts it once a day at 21:17 UTC or up to 20 minutes later. Each run costs money, so the
  owner enables the timer after the connection.
- Knowledge analyses a bookmark like a captured post, and the text comes with the page that lists it.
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
