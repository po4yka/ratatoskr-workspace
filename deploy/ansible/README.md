# Single-host provisioning

This playbook takes the one Ratatoskr host from a clean Debian 12 arm64 install to a running
deployment. A second run changes nothing. It does what the deploy guides of `ratatoskr-platform`,
`ratatoskr-extractor` and `ratatoskr-telegram` describe, and it keeps their order. The order matters:
`01-database-and-roles.sql` runs first, then Edge starts and becomes ready (Edge applies
`schema.sql`), then `02-grants.sql` runs, and each other service's `role.sql` runs before that
service first starts. The decision is ADR-0009, and the behaviour is in
`docs/specs/host-provisioning.md` and `docs/specs/release-artifacts.md`.

> **The host is frozen.** While `docs/DEPLOYMENT_TARGET.md` says so, the playbook refuses the real
> host before its first change. Only the Molecule stand-in below is exempt. The owner lifts the
> freeze by editing that document. No command-line flag lifts it.

## What it installs, and from where

- **Child files.** Every unit, `ratatoskr.target`, SQL file, config example, logrotate and tmpfiles
  file, and the NATS configuration is read from the submodule under `repos/`, at the commit that
  `workspace.lock` pins. Preflight refuses a submodule at another commit, or one with local edits
  under `deploy/`. Nothing is copied into this directory. The harness test `deploy_inventory.rs`
  fails if a child file is copied here.
- **Binaries.** Binaries come only from the artifact that each repository publishes for its pinned
  commit, `ghcr.io/po4yka/<repository>:sha-<commit>`. The controller pulls it with `oras` and checks
  its attestation with `gh attestation verify --signer-workflow
  po4yka/ratatoskr-workspace/.github/workflows/reusable-release-artifact.yml`. It also checks every
  binary against `SHA256SUMS` on every run. Nothing is compiled on the host. The host needs no
  network access to ghcr.io.
- **The web client.** Its bundle comes the same way. The client repository signs it with its own
  workflow, `po4yka/ratatoskr-web/.github/workflows/ci.yml`. nginx serves it
  (`docs/specs/web-client-hosting.md`).
- **Configuration.** Each config example is rendered on the host. The values are the settings in
  `group_vars/all/services.json` and the database password, which is read from the host file it was
  generated into. The render refuses a file that still holds `CHANGE-ME` or `REPLACE_ME`.

## Secrets

| Secret | Where it comes from | Leaves the host? |
|---|---|---|
| PostgreSQL role passwords | generated on the host, `/etc/ratatoskr/secrets/postgres/<role>.password` | no; set through psql's standard input |
| nkey seeds (all fifteen identities) | `nk -gen user -pubout` on the host, `/etc/ratatoskr/<identity>.nkey` | no; only the public keys go into `ratatoskr.conf` |
| Telegram signing key | `ratatoskr-telegram-webhook assertion-key generate` on the host | no; only its public key goes into `edge.conf` |
| Telegram webhook secret, channel-digests service secret | generated on the host | no |
| Key of the Obsidian passwords that notes stores | 32 random bytes made on the host, `/etc/ratatoskr/notes-secrets.key` | no; keep a copy, because without this key the owner has to connect each vault again |
| Knowledge's secrets shared with GitHub (README endpoint) and channel-digests (manifest source, recap result reader) | generated on the host, readable by `ratatoskr-knowledge` | no |
| Telegram bot token, owner user id | the operator's vault file | copied once, with `no_log` |
| OpenRouter API key and embeddings API key of Knowledge | the operator's vault file | copied once, with `no_log` |

The vault file is outside the repository, at `~/.config/ratatoskr/secrets.vault.yml` by default
(`ratatoskr_secrets_file`):

```yaml
# ansible-vault create ~/.config/ratatoskr/secrets.vault.yml
ratatoskr_operator_secrets:
  telegram_bot_token: "<token from @BotFather>"
  openrouter_api_key: "<OpenRouter API key for Knowledge>"
  embeddings_api_key: "<API key of the embeddings provider; with openrouter it can be the same key>"
ratatoskr_telegram_owner_user_id: "<numeric Telegram user id>"
ratatoskr_web_hostname: "<hostname of the web client, for example read.example.org>"
ratatoskr_knowledge_analysis:
  model: "<model id at OpenRouter>"
  input_micro_usd_per_mtoken: <whole number>
  output_micro_usd_per_mtoken: <whole number>
ratatoskr_knowledge_embeddings:
  provider: "<openai, openrouter or gemini>"
  model: "<model id that supports 1536 dimensions>"
  input_micro_usd_per_mtoken: <whole number>
```

A price is in micro-US dollars for one million tokens: 0.10 USD is `100000`. Knowledge turns it into
the cost of each call, so its daily and monthly cost ceilings are only as true as these prices.
OpenRouter spreads the calls of one model over providers with different prices, so give the highest
price of the list:

```bash
curl -s https://openrouter.ai/api/v1/models/<model>/endpoints \
  | jq '[.data.endpoints[].pricing | {input: (.prompt | tonumber * 1e12 | round), output: (.completion | tonumber * 1e12 | round)}]'
```

After a change of the embeddings provider or model, run
`ratatoskr-knowledge-service reindex-embeddings` once on the host.

Choose `ratatoskr_web_hostname` once: a passkey belongs to it, so another hostname later makes every
registered passkey useless. The playbook adds the rule of the hostname to
`/etc/cloudflared/config.yml`, which must exist and end with `service: http_status:404`. The DNS
record is one command of the operator:

```bash
cloudflared tunnel route dns <tunnel> <hostname>
```

## Running it

The controller needs Python 3.11 or later, `ansible-core`, `oras` and `gh` (logged in) on `PATH`,
and the workspace checked out with `git submodule update --init`.

```bash
cd deploy/ansible
RATATOSKR_HOST=<host> ansible-playbook site.yml --ask-vault-pass
```

[The first deployment](../../docs/FIRST_DEPLOYMENT.md) has the steps around the playbook: the look at
the host, the backup, the bot, the smoke test and the way back.

PostgreSQL is the `shared-postgres` container that already runs on the host. The playbook does not
create it. Before the first change it checks that the container runs PostgreSQL 17 with pgvector, and
that it holds no database `ratatoskr` of an earlier installation. The monitoring role edits three things in the stack
at `ratatoskr_monitoring_dir`: Platform's scrape job, Platform's bus alert rule file, and
`extra_hosts` on the `victoriametrics` service. It skips them when that stack is absent.

## Enrolling a service

A service is deployed once its repository ships `deploy/systemd/ratatoskr-<role>.service` that
joins `ratatoskr.target`, and once that repository publishes its artifact through the reusable
workflow. Then add one entry to `ratatoskr_services` in `group_vars/all/services.json`, and add its
user to `ratatoskr_users` in `group_vars/all/host.yml`. Its database role and its nkey are already
provisioned. `deploy_inventory.rs` fails while a pinned unit has no entry, and while an entry names a
unit, binary or example that the pinned repository lacks.

## Sites bundle verifier

The `sites_verifier` role installs `gh` 2.102.0 and `oras` 1.3.0 for Linux ARM64 at fixed paths
under `/usr/lib/ratatoskr-sites/verifier`. Root owns the binaries, the public trust-root snapshot
and their parent directories. The release licenses are under
`/usr/share/licenses/ratatoskr-sites-verifier`. `group_vars/all/sites-verifier.json` pins archive
and extracted-binary hashes, licenses, the trust-root digest and the exact reviewed SDK workflow
revision. The role refuses an altered extracted binary, also on a replay.

Tool and trust-root updates require a reviewed pin change and the full Molecule gate. The
`sites_verifier` verify case uses genuine public SDK evidence under a 512 MiB memory bound with
swap disabled. It fetches the immutable archive without credentials, then verifies its local
proof with network traffic and network address families disabled. The changed-manifest case
must fail. `integration/fixtures/site028-real-proof/README.md` records the source of the evidence.

SITE-028 server enforcement and service configuration are published with the coordinated child
commits. Its changeset records exact snapshot pins, local acceptance and hosted CI as separate
gates. The frozen production host remains excluded by preflight.

## Testing it

```bash
cd deploy/ansible
molecule test
```

The scenario builds a Debian 12 arm64 container with systemd as PID 1 and its own Docker daemon.
It starts `shared-postgres` (pgvector, because Knowledge's `role.sql` creates the extension) and a
loopback Bot API stand-in. Then it converges, runs the playbook again, which must change nothing,
and runs the verify cases in `molecule/default/verify.yml`:

- the host facts;
- units byte-identical to their pinned sources;
- the broker with one public key per identity and correct seed modes;
- every service ready, and the key of notes as that service reads it;
- the monitoring lines;
- the provisioning order;
- a role file that fails;
- the web client: its pages and headers, `/v1/` through nginx, the listener, the kept and the removed
  release, and its rule in the tunnel;
- no restart on a rerun;
- the freeze guard;
- a cluster without pgvector, and a database that the playbook did not make;
- a pin that disagrees with the lock;
- a tampered artifact cache;
- no secret in a verbose run's output;
- `systemctl stop ratatoskr.target` stopping every service while PostgreSQL and NATS stay up.

The workspace CI job `molecule` runs the same scenario on a native arm64 runner. A run needs about
8 GB of free disk for the image, the inner Docker images and the artifacts.

## What it does not do

- It does not deploy the services that ship no unit yet (github, vault, channel-digests, chatgpt,
  claude, x, instagram, threads). It provisions their database roles and nkeys, so that enrolling
  them later is one entry. Knowledge is enrolled (OBS-023): its operator listener answers `/ready`,
  not `/health/ready`, so its entry sets `ready_path`, and the secrets it shares with GitHub and
  channel-digests are readable by its group only until those peers are enrolled.
- It does not install Platform's backup units (`deploy/backup/`). Their own README covers them.
- It does not create the tunnel, its credentials or a DNS record.
- It does not register the webhook of the Telegram bot and adds no tunnel rule for it.
