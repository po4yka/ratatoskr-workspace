# Repository analysis intake

How GitHub Catalog (`ratatoskr-github`) asks Knowledge to analyse one revision of a repository, and how it links the
result. The contracts are in `ratatoskr-contracts`, crate `github-contracts`.

## The request

- `knowledge.repository_analysis.requested.v1` names the owner, the Catalog repository id, GitHub's stable numeric
  repository id, the request id, the requested analysis contract, one immutable source revision, and the idempotency
  key.
- The source revision is the digest of the bounded metadata snapshot plus the README state: `present` with a
  `BlobRef` of the preserved bytes, or `absent` with a reason from a closed list (`not_found`, `not_authorized`,
  `not_preserved`). An absent README never gets an invented reference.
- The metadata has only the declared analysis inputs, with bounded text and list fields. The digest and the README
  state alone tell a consumer whether two requests mean the same revision.
- A request never carries provider credentials, a URL that grants access, a file path, raw README bytes, a prompt
  or model configuration.

## One request per input

- A request is new when the repository changed since the last request, also when it changed back. Each request has its own id,
  a UUIDv7 of the moment when Catalog saw the change, and its own idempotency key. Catalog stores both.
- A repeated delivery with the same key means one request, and Knowledge creates or resumes at most one run for it. It answers a
  revision that it has analysed before with the stored analysis.
- The request with the latest id is the current state of the repository.
- Another metadata digest, README state, README digest or contract is another request. It never overwrites the
  terminal evidence of an earlier one.
- When a newer revision is requested while an older request is pending, both stay auditable and Catalog shows the
  newer one as pending. A late completion for the older revision is kept as evidence of that revision, and the
  newer request stays pending.

## The answer

- Knowledge sends exactly one terminal fact for each outcome: `knowledge.repository_analysis.completed.v1` or
  `knowledge.repository_analysis.failed.v1`. Both repeat the request id and the source revision.
- A completion has an opaque result reference that Knowledge owns. A failure has only a stable, user-safe code and
  whether it is retryable, never provider output or credentials.
- Catalog accepts a terminal fact only when the owner, both repository ids, the request id and the source revision
  match a stored outstanding request. Any mismatch changes no pending state and no link.
- A completion resolves only that request and links the result to that revision. A failure gives a visible failed
  state with the code and the retryability, and no result reference.

## Who decides what

- Catalog limits only how many requests it sends. A request stays visibly pending until its terminal fact arrives.
  Delivery, a timeout or silence never counts as completion, and silence never causes a second request with the
  same key.
- Knowledge alone decides about admission, requeueing, daily and monthly budgets, models, retries and retention of
  results. A request does not mean that Knowledge accepted the work.

Tests: `crates/catalog/tests/watch_analysis_flow.rs`, `crates/catalog/tests/watch_pending_open_ended.rs` in
`ratatoskr-github`.

## When Catalog sends a request

- A `track` action registers a metadata-delta watch for the owner `user:<principal>`. Its first evaluation queues a
  request, so tracking a repository publishes exactly one `evt.knowledge.repository_analysis.requested.v1`.
  `metadata` and `star` actions register no watch.
- The action route applies fresh metadata and keeps the README. After every fresh body it evaluates the enabled
  watches, with the same code as the periodic observer.
- The observer looks at the repositories that have an enabled watch, oldest observation first.

| Setting | Default | Range |
|---|---|---|
| `RATATOSKR__WATCH__OBSERVE_INTERVAL_SECONDS` | 3600 | 0 (off) to 604800 |
| `RATATOSKR__WATCH__BATCH` (repositories in one pass) | 10 | 1 to 100 |
| `RATATOSKR__PROVIDER__TIMEOUT_MS` (total for one provider call) | 30 seconds | 1000 to 120000 |

- A provider call has a connect timeout of 5 seconds. A timeout is a transport error, so an action answers with a
  bounded error and an account erasure does not hang.
- When the grant revocation answers 404, Catalog probes `GET {base}/user` with the same token. Only a 401 there
  means that the grant was already revoked. Any other outcome is an error, and the account erasure reports itself
  as incomplete.

Tests: `services/catalog/tests/watch_observer.rs`, `services/catalog/tests/track_origination.rs`,
`crates/catalog/tests/provider_http.rs`, `crates/catalog/tests/account_erasure_revocation.rs` in `ratatoskr-github`.
