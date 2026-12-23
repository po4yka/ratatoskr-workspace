# Operational inspection API

The read-only Platform routes through which an owner inspects operations, schedules and audit history of the whole
deployment. Web uses them for its `/ops` pages.

## Authorization

- Each request needs a live `platform.owner` grant. Platform checks it on every request. There is no role claim,
  and a hidden link in a client is not enforcement.
- A principal without the grant gets the stable forbidden error (403) and sees no row.
- A revoked grant forbids the next request, although the session is still live.
- When Platform cannot read the grant, it reports a dependency failure (504). It never answers as if the request
  was allowed or forbidden.

## Capabilities

- `platform.operations.inspect`, `platform.schedules.inspect` and `platform.audit.inspect` appear in the
  capability document, in deterministic order, only for a caller with the live grant.
- When the latest readiness observation finds the operational database unavailable, the names are absent, also
  for an owner.
- The document tells the client what to show. The check on each route is the authority.

## Lists

All lists are paged by an opaque cursor, and the page size is 1 to 100 (default 20). An invalid filter, cursor or
limit gets 400.

| Route | Order | Filters (exact, on the server) |
|---|---|---|
| `GET /v1/admin/operations` | newest accepted first | lifecycle `state`, `kind`, `owner_user_id` |
| `GET /v1/admin/schedules` | deterministic | none |
| `GET /v1/admin/audit-events` | newest first, then by event id | none |

### Operations

- The list covers all users. A row has the operation id, owner, kind, lifecycle state, the accepted and
  status-change times, and bounded user-safe failure codes.
- It never has a request payload, a provider diagnostic, a credential, a private URL or user content.

### Schedules

- A row has the schedule id, a stable service label, the schedule name, the owner user id, `enabled`, the next
  due time, and the last operation outcome when there is one.
- A schedule without an occurrence has no last outcome; success is not invented. A disabled schedule stays in
  the list with its last outcome.
- A row never has a command payload, a credential, an internal listener address or provider configuration.

### Audit events

- A row has the event id, the time, the actor user and session ids when present, a stable action, the target
  kind and id when present, the outcome (`allowed`, `denied` or `failed`) and the correlation id.
- Events with the same time are ordered by event id, so a page never repeats or skips one.
- An event without an actor has no actor fields, and a client does not invent one.
- A row never has a request body, bearer material, a provider response, a private URL, user content or an
  internal diagnostic.

## One operation

- `GET /v1/admin/operations/{operation_id}` gives an owner the existing snapshot shape of any user's operation,
  with its terminal failure and retryability.
- `GET /v1/operations/{operation_id}` still answers only the owner of that operation. A member cannot read
  another user's operation through either route.

Tests: `crates/public-api/tests/admin_authorization_matrix.rs`, `crates/public-api/tests/admin_operations.rs`,
`crates/public-api/tests/admin_schedules.rs`, `crates/public-api/tests/admin_audit.rs` in `ratatoskr-platform`.
