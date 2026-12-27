# Bus observability

What the operator can see about lag on the bus, and the alert rules that ship with it. Edge samples, and `ratatoskr-platform`
ships the rules.

## Series

Every 15 seconds Edge samples every fixed durable of its tables, its own consumers and both streams through the JetStream API.
It exports them on the operator listener, `127.0.0.1:9464`.

| Series | Labels |
|---|---|
| `platform_bus_consumer_pending`, `platform_bus_consumer_ack_pending`, `platform_bus_consumer_redelivered`, `platform_bus_consumer_oldest_unacked_age_seconds` | `stream`, `durable` |
| `platform_bus_stream_messages`, `platform_bus_stream_bytes`, `platform_bus_stream_max_bytes`, `platform_bus_stream_oldest_message_age_seconds` | `stream` |

- The oldest unacknowledged age is the age of the first message after the acknowledgement floor that matches the durable's filter. It is `0`
  for a consumer that caught up.
- The durables of [fleet-bus-topology.md](fleet-bus-topology.md) bound the labels: one series per durable and name, 41 today.
- A failed sample logs a warning and keeps the last value. A consumer that does not exist yet is skipped without an error,
  and the others are still sampled.
- The names are constants of Platform's telemetry module.
- When Knowledge stops, `platform_bus_consumer_pending{durable="ratatoskr_knowledge_ai_archive"}` shows the waiting facts within 30
  seconds and the age rises. Both fall to zero after it starts.

Tests: `ratatoskr-platform/crates/eventing/tests/consumer_lag.rs`, and flow F0 of `integration/native/run.sh`.

## Alerts

`ratatoskr-platform` ships `deploy/monitoring/ratatoskr-bus-alerts.rules.yml` in the Prometheus rule format:

| Alert | Condition | For | Severity |
|---|---|---|---|
| `RatatoskrKnowledgeConsumerLag` | oldest unacknowledged age above 3600 s | 15 minutes | warning |
| `RatatoskrKnowledgeConsumerNearRetention` | the same age above 172800 s | 5 minutes | critical |
| `RatatoskrKnowledgeConsumerBacklog` | more than 1000 messages pending | 30 minutes | warning |
| `RatatoskrEventsStreamNearCapacity` | the events stream above 80 percent of its byte cap | 10 minutes | warning |
| `RatatoskrConsumerRedeliveryStorm` | more than 100 redeliveries in 15 minutes | 0 minutes | warning |
| `RatatoskrUnacknowledgedTombstones` | a producer's oldest unacknowledged deletion fact above 86400 s | 15 minutes | critical |

- Every alert states `for`, `labels.severity` and `annotations.summary`.
- Every series that an expression names is a constant of the telemetry module, or matches the producer-side names that the file lists,
  `*_oldest_unacknowledged_tombstone_age_seconds`. `alert_rules.rs` fails otherwise and names the alert and the series.
- The file states that the operator chooses the engine that evaluates it, and that the thresholds are measured against
  a retention of seven days or 1 GiB, with the oldest message dropped first.
- The monitoring stack of the host evaluates the file unchanged, and reads the operator listener of each producer in a job of its
  own, because `RatatoskrUnacknowledgedTombstones` names the producer by its job
  ([host-provisioning](host-provisioning.md#monitoring)).

Tests: `harness/crates/workspace-core/tests/alert_rules.rs`,
`ratatoskr-platform/crates/eventing/tests/bus_alert_rules.rs`.
