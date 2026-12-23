# Telegram update recovery

What happens to a Telegram update between the webhook that accepts it and the worker that settles it. The rules
keep the update through a restart and remove its content afterwards. Both processes are in `ratatoskr-telegram`.

## Before the acknowledgement

- The webhook stores enough authenticated and parsed data to process the update before it answers Telegram with
  success. After a restart, a worker finishes the update without another delivery, and settles it exactly once.
- The key is the bot id and the update id. When Telegram delivers a stored update again, no second interaction
  starts and the pending work is not lost.

## States

| State | Payload |
|---|---|
| `accepted`, `processing` | kept |
| `recovery_required` (the automatic recovery attempts are used up) | kept for inspection |
| `processed`, `unsupported`, `failed`, `denied` | removed |

- After a terminal state, the row has no message text and no other processable payload. It keeps the minimized
  identity, classification, state and timestamps that deduplication and audit need.

Tests: `services/webhook/tests/intake.rs`, `services/webhook/tests/interaction_cleanup.rs` in
`ratatoskr-telegram`.
