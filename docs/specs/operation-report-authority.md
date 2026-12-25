# Operation report authority

Which operation reports Platform applies. Every producer except the two AI-archive importers publishes on one
shared subject, `evt.platform.operation.reported.v1`, so Platform checks the tenant and the producer of each
report before it changes an operation.

## Tenant check

- Platform loads the operation and rejects the report unless the envelope `tenant_id` is present and equals
  `user:<operations.owner_user_id>`.
- The one exception is an AI-archive import. Its report can come without a tenant, because Platform's acceptance
  record binds the owner. A tenant that is present must still match. The provider and producer check of the
  acceptance record always applies.

## Producer check

- `operations.operations` has a nullable column `reporter`: the service that the operation was dispatched to, as
  a producer name (`^ratatoskr-[a-z0-9-]{1,56}$`). Each mint site passes this lane to
  `platform_operations::accept`.
- The authority table is the closed list of producers that a kind may name. `accept` refuses a lane that is not
  in the list of the kind.
- Platform applies a report only when the tenant matches and `reporter` is present and equals the producer of
  the report. A report for a kind without a row is rejected.
- One second producer is allowed: `ratatoskr-knowledge`, only for a `content.capture.submit`, whichever lane took it,
  because Knowledge ends the analysis of that capture ([content-capture-lifetime.md](content-capture-lifetime.md),
  [social-analysis-intake.md](social-analysis-intake.md)). It is never the `reporter` of an operation.

| Mint site | Lane |
|---|---|
| `POST /v1/captures` without `social`, `POST /v1/captures/blobs`, the capture target of the webhook adapter | `ratatoskr-extractor` |
| a capture with `social.provider` `x`, `instagram` or `threads`, and a sent link that Platform routes to one of them | `ratatoskr-x`, `ratatoskr-instagram` or `ratatoskr-threads` |
| a social Data Export | `ratatoskr-instagram` or `ratatoskr-threads` |
| the channel-digest routes, and the occurrences of a channel-digests schedule | `ratatoskr-channel-digests` |
| the notes routes (connect, write, write mode) | `ratatoskr-notes` |
| a site release build | `ratatoskr-sites` |
| the occurrences of a GitHub sync schedule | `ratatoskr-github` |
| an AI-archive import | none: the acceptance record is the binding |

## Stages under one status

- A service may report several stages under one status, such as `running` with `stars` and then with `star_lists`.
  Platform records each of them, and the event stream of the operation shows them. No notification is raised.
- `occurred_at` of the envelope must be the time of the report. Platform ignores a stage from a report that is not
  newer than the newest one it took.
- A stage or a percentage that the report leaves out keeps its value. After a terminal status nothing changes.
- A report that repeats the stage and the percentage does not keep an operation alive.

Tests: `crates/operations/tests/stages.rs` in `ratatoskr-platform`, and flow F7 of the native smoke for a GitHub
synchronization.

## A rejected report

- The inbox records it as rejected, and the status of the operation does not change.
- The log has only the operation id and a safe class.

Tests: `crates/operations/tests/report_authority.rs` in `ratatoskr-platform`. It lists every kind that Platform
mints, and it fails when a kind has no authority row or a mint site passes no lane. Flow F5 of the native smoke
(`integration/native/flows/f5-social-captures.sh`) sends a report from the wrong lane when it is run.

## What this does not prevent

- The subject is trusted by the envelope producer. A compromised producer can forge a report, but only for an
  operation of its own lane and tenant boundary. For Knowledge that is every capture.
- X reads the subject through `ratatoskr_x_extractor_reports`, so it can read the operation-report metadata of
  every tenant. Only one subject for each producer would close that, and it needs a contract change.
- `docs/ARCHITECTURE.md` section 11.2 and the module comment of `crates/operations/src/authority.rs`, both in
  `ratatoskr-platform`, state exactly these two limits.
