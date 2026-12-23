# Operation progress

How a service reports work to Platform, and how Platform owns the complete operation snapshot that clients read.
Who may report on which operation is in [operation-report-authority](operation-report-authority.md).

## What a producer reports

- A service that works for a Platform operation publishes `platform.operation.reported.v1`.
- The payload has the operation id and the status reached. It can also have a stage, a progress percentage,
  result references, one error and any number of warnings.
- It never has the operation's kind, acceptance time, correlation id or tenant, because the producer does not
  hold them.
- A report without a status fails contract validation, and Platform applies nothing.

## What Platform applies

- Platform reads a report by the field names of the published `OperationReported` type. A valid report from the
  allowed producer advances the operation.
- The snapshot keeps every reported result reference, error and warning, with all typed fields and all additive
  v1 fields. A result that holds a `BlobRef` comes back with the complete `BlobRef`, a failed operation with its
  typed error and its retryability, and a warning with its field paths.
- A status outside the operation status vocabulary changes nothing. Platform records that it could not act on
  the message.

Tests: `crates/operations/tests/projection.rs` and `crates/operations/tests/lifecycle.rs` in
`ratatoskr-platform`.

## The snapshot event

- `platform.operation.progressed.v1` carries the full operation snapshot, and only Platform publishes it.
- A change that makes another repository declare or emit that event is refused.
