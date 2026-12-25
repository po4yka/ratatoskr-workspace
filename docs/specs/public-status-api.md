# Public status API

The anonymous status document of a deployment. It tells any visitor what works, and it hides the private topology
and data of the host. Platform serves it, and Web shows it at `/status`.

## Access

- `GET /v1/status` needs no session and creates none. A missing, an invalid and a valid `Authorization` header all
  give the same fields and facts.
- While Edge can answer, the status is 200, also when components are degraded or unavailable.
- Platform answers from its last observations. A request starts no probe.

## Document

- It has the generation time, the overall state, and four component groups, always in this order: `api`,
  `storage`, `command_delivery`, `connected_services`.
- A component has its stable public id, its state, the time of the last successful observation when there is one,
  and a `stale` flag. Unknown and stale facts are never shown as `operational`.

| Component state | When |
|---|---|
| `operational` | the current observation succeeded; `stale` is false |
| `degraded` | the last refresh of `connected_services` failed after an earlier success; `stale` is true and the last success time stays |
| `unavailable` | the latest fact says that `storage` or `command_delivery` cannot serve work; after an earlier success, `stale` is true and the last success time stays |
| `unknown` | `storage` or `command_delivery` was not observed yet, or a service of `connected_services` never answered; the observation time is absent |

A service of `connected_services` is observed when it gives a complete HTTP response below `500` within 5 seconds, also a `404`. It
does not need a capability document.

| Overall state | When |
|---|---|
| `operational` | every component is `operational` and not stale |
| `unavailable` | `api` or `storage` is unavailable, so no usable public operation is left |
| `degraded` | everything else, for example when only `command_delivery` is unavailable |

- When the facts do not change, two reads differ only in the generation time.

## What it never shows

- Internal service names, hostnames, listener addresses, database or stream identifiers, and versions.
- Raw capability documents, raw readiness reasons and provider diagnostics.
- User identifiers, user content, operation data, credentials and secret-bearing configuration.

The contract closes the component set and closes or bounds every text field.

## Freshness

- The response has `cache-control: no-store`, so an intermediary cannot show an old document as the current one.
- A client that loses the endpoint keeps the connection failure visible. It may show its previous document only
  with an explicit stale label.

Tests: `crates/public-api/tests/status.rs` in `ratatoskr-platform`, `e2e/public-status.spec.ts` in
`ratatoskr-web`.
