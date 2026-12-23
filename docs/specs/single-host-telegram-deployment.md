# Single-host deployment of Telegram

The ports and the supervision that the webhook and the dispatcher of `ratatoskr-telegram` have on the one host, next
to the other services. `docs/DEPLOYMENT_TARGET.md` lists the allocations.

## Ports and exposure

| Port | Owner | Reachable from |
|---|---|---|
| `8182` | webhook, public listener on `127.0.0.1` | the trusted `cloudflared` route only |
| `9467` | webhook, operator listener | the host, the monitoring bridge and the operator network |
| `9468` | dispatcher, operator listener | the host, the monitoring bridge and the operator network |

- Each port has one owner, and no Telegram deploy file claims another allocated or occupied port.
- The operator listeners are never public.
- The dispatcher has no public listener.

## Units

- There is one systemd unit for each role: `Type=exec`, `TimeoutStopSec=130s`, a restart 10 seconds after every exit
  with no limit on the number of starts, and explicit memory, CPU and task limits.
- The dispatcher requires the webhook unit and starts after it, because the webhook owns the schema.
- Both units have the hardened file-system and process settings of the fleet, and log to
  `/mnt/nvme/ratatoskr/logs/`.
- No unit file and no repository file holds a secret value.

## What the files do not do

An allocated port or a shipped deploy file authorizes no change on the host. It registers no webhook, opens no
firewall port, installs no unit, rotates no credential and starts no process while the host is frozen
([host-provisioning](host-provisioning.md)).

Tests: `integration/tests/telegram_deployment_profile_test.sh`,
`harness/crates/workspace-core/tests/port_allocation.rs`, `services/webhook/tests/deployment_profile.rs` in
`ratatoskr-telegram`.
