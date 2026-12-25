# Wave 3: deployment

The main path runs on the Raspberry Pi. Its code is written now, by a decision of the owner on
2026-12-25. Nothing reaches the host before the check of wave 2 passes and the owner unfreezes the host.
[Program](close-product-gaps.md).

| # | Repository | Work |
|---|---|---|
| 1 | notes | The missing unit `ratatoskr-notes.service`. The four present units are templates for sync, login and cleanup. Move to the runtime crate. Check a rename in the sync channel, which may publish a deletion and a creation (verify) |
| 2 | web | A release artifact of the static bundle, with an attestation, in the form that Ansible installs for the services |
| 3 | workspace | An Ansible role for nginx: it serves the bundle, proxies Edge, and sends the two frame headers and a Content Security Policy. A row in the port table, and an entry for Notes in `services.json`. ADR for the web hosting. Molecule covers both |
| 4 | workspace | The runbook of the first deployment: backup, order, smoke, rollback. It is [FIRST_DEPLOYMENT.md](../FIRST_DEPLOYMENT.md), and the playbook refuses a cluster that it cannot use |

## Decisions

- nginx is one more process on the host, and it is worth it: the cookie and the passkey need one origin, and Edge stays free of
  files.
- A passkey is bound to its domain. The owner chooses the domain before the first registration, because a later change of domain
  makes every passkey useless. The code from the bot stays as the way back in.
- Nothing on the host restarts a service because `/health/ready` answers `503`. A service without its broker is not ready but it
  still works and connects again by itself. Only `/health/live` may lead to a restart.
- The first deployment holds only the services of the main path: Platform, Extractor, Knowledge, Telegram, Notes, Sites and web.
  The others join in wave 4, each with its own unit.

## Order

1. Rows 1 to 3 merge, and Molecule passes on arm64.
2. The coordinator shows the exact commands and the pins. The owner approves them, and they run from the machine of the owner,
   because no cloud session reaches the host.
3. The smoke test of the runbook runs on the host. A failure starts the rollback.

## Check

- A second run of the playbook ends with `changed=0`.
- On the host, a link sent to the bot comes back as a summary, and the browser opens it after sign-in with a passkey.
- After a reboot, every service is ready again, and an interrupted operation ends in a terminal state.
- One real vault syncs through a real Obsidian Sync account. No run has tested that yet:
  `changesets/OBS-031-local-obsidian-acceptance.yaml` left Sync out.
- `docs/DEPLOYMENT_TARGET.md` and each `## Deployment target` section agree with the host.
