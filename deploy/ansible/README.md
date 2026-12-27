# Single-host provisioning

This playbook takes the one Ratatoskr host from a clean Debian 13 arm64 install to a running
deployment. A second run changes nothing. It does what the deploy guides of `ratatoskr-platform`,
`ratatoskr-extractor` and `ratatoskr-telegram` describe, and it keeps their order. The order matters:
`01-database-and-roles.sql` runs first, then Edge starts and becomes ready (Edge applies
`schema.sql`), then `02-grants.sql` runs, and each other service's `role.sql` runs before that
service first starts. The decision is ADR-0009, and the behaviour is in
`docs/specs/host-provisioning.md` and `docs/specs/release-artifacts.md`.

> **The freeze.** While the top of `docs/DEPLOYMENT_TARGET.md` says that the host is frozen, the
> playbook refuses the real host before its first change. Only the Molecule stand-in below is exempt.
> The owner lifts the freeze by editing that document. No command-line flag lifts it.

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
| Telegram webhook secret | generated on the host | no |
| Secrets that two services share: channel-digests with Edge and Knowledge, its recap results with Knowledge, the README endpoint of GitHub with Knowledge, the feed reader of the extractor with Edge | generated on the host, `/etc/ratatoskr/secrets/`, readable by root only | no |
| Key of the Obsidian passwords that notes stores | 32 random bytes made on the host, `/etc/ratatoskr/notes-secrets.key` | no; [keep a copy](../../docs/FIRST_DEPLOYMENT.md#10-after-the-smoke-test) |
| Keys of the stored tokens of GitHub, X and Threads, and the signing seed of Vault | generated on the host, `/etc/ratatoskr/secrets/github-credentials-key`, `/etc/ratatoskr/secrets/x-token-encryption-key`, `/etc/ratatoskr/threads-token.key` and `/etc/ratatoskr/secrets/vault-manifest-signing-seed` | no; keep a copy of them too |
| Telegram bot token, owner user id | the operator's vault file | copied once, with `no_log` |
| OpenRouter API key and embeddings API key of Knowledge | the operator's vault file | copied once, with `no_log` |
| The secrets of the optional parts | the operator's vault file | copied once, with `no_log` |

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
  reasoning_effort: "<optional: none, minimal, low, medium, high, xhigh or max>"
ratatoskr_knowledge_embeddings:
  provider: "<openai, openrouter or gemini>"
  model: "<model id that supports 1536 dimensions>"
  input_micro_usd_per_mtoken: <whole number>
```

A price is in micro-US dollars for one million tokens: 0.10 USD is `100000`. It has two effects:

- Knowledge turns it into the cost of each call, so its daily and monthly cost ceilings are only as
  true as these prices.
- It is the most that a call at OpenRouter may cost. OpenRouter spreads the calls of one model over
  providers with different prices, and it uses only those within the price. With a price below the
  cheapest provider, no analysis runs.

So give a price that at least two or three providers of the list stay within:

```bash
curl -s https://openrouter.ai/api/v1/models/<model>/endpoints \
  | jq '[.data.endpoints[].pricing | {input: (.prompt | tonumber * 1e12 | round), output: (.completion | tonumber * 1e12 | round)}]'
```

`reasoning_effort` says how long the model reasons before it answers, and is `low` when the vault file
does not name it. The reasoning is paid as output and counts against the limit of the answer. Do not
set `none` for a model that always reasons: OpenRouter answers 400, and Knowledge rejects each text for
good. OpenRouter lists the values that a model takes:

```bash
curl -s https://openrouter.ai/api/v1/models | jq '.data[] | select(.id == "<model>") | .reasoning'
```

The playbook raises the token ceilings of Knowledge, and keeps its cost ceilings:

| Analysis | Tokens a day | Tokens a month | Cost a day | Cost a month |
|---|---|---|---|---|
| Archives | 20 million | 200 million | 2 USD | 20 USD |
| Everything else | 10 million | 100 million | 5 USD | 50 USD |

For archives the cost ceiling decides first at an input price of 0.10 USD or more.

Six more parts are off until the vault file has all their values. Preflight refuses only some of
them.

```yaml
ratatoskr_operator_secrets:
  # Channel digests: an application of https://my.telegram.org/apps
  telegram_api_id: "<number>"
  telegram_api_hash: "<hash>"
  # The database and the files of the services: encrypted copies in an S3 bucket each night, with
  # ratatoskr_backup_copy
  backup_s3_access_key: "<key id>"
  backup_s3_secret_access_key: "<secret key>"
  # Vault: a copy of the snapshots in an S3 bucket, with ratatoskr_vault_replica
  vault_s3_access_key: "<key id>"
  vault_s3_secret_access_key: "<secret key>"
  # Threads: the own posts of the owner, with ratatoskr_threads_app
  threads_app_secret: "<app secret>"
  # Alerts in Telegram: a bot of its own, and optionally an address that a service outside of the host watches
  alerts_bot_token: "<token from @BotFather>"
  alerts_watchdog_url: "<https address>"
  # X: the bookmarks of the owner and the posts of sent links, with ratatoskr_x_app
  x_client_secret: "<OAuth 2.0 client secret>"
  x_bearer_token: "<bearer token of the same app>"
  # Vault: a token that reads the private repositories to mirror. It belongs to no part.
  vault_github_token: "<fine-grained token with the repository permission Contents: read>"
ratatoskr_backup_copy: {endpoint: "https://<endpoint>", bucket: "<bucket>", region: "<region>", age_recipient: "<public key, age1...>"}
ratatoskr_vault_replica: {endpoint: "https://<endpoint>", bucket: "<bucket>", region: "<region>", key_prefix: "<optional>"}
ratatoskr_threads_app: {app_id: "<number>", redirect_uri: "<https address of the app at Meta>"}
ratatoskr_x_app:
  client_id: "<OAuth 2.0 client id>"
  daily_posts: 500
  daily_cost_micro_usd: 2000000
  link_post_micro_usd: 5000
  link_user_micro_usd: 10000
  bookmark_post_micro_usd: 1000
  bookmark_user_micro_usd: 10000
```

X bills every read, and its service counts the money of a day with these prices. They are what X
documented on 24 December 2026, so compare them with the X console first. One limit of a day covers
the bookmarks and the sent links together. A daily cost below 220000 lets no bookmark run start with
these prices, because a run reserves 20 posts and 20 authors before it asks. The app is a confidential
client ("Web App") with the redirect address `http://127.0.0.1:8917/callback`. Set a spending limit in
the X console too: it is the only one that X enforces itself.

The two buckets are private, and each has keys of its own that reach only it. The keys for the database and the files read and
write, and need not delete: a rule of the bucket deletes an object after 90 days. Where a key that writes also
deletes, as at Cloudflare R2, a bucket lock of 80 days keeps the copies from a stolen key. `age-keygen` makes the key
pair on the computer of the owner. Only the public key goes into the vault file; without the private one no
copy can be read. The keys for Vault read, write and delete. Vault has 3 hours for the
upload and the read-back of one snapshot, which is 10 GiB at about 2 MB/s; a slower line needs a
higher `RATATOSKR__REPLICAS__TARGETS__OFFSITE__REQUEST_TIMEOUT_SECONDS`. A crash can leave the parts
of an unfinished upload, so give its bucket a rule that removes them after one day.

`ratatoskr_render_pages: true` lets the extractor ask the browser worker for pages that are empty without
JavaScript. Leave it out until [Chromium is checked on the host](../../docs/FIRST_DEPLOYMENT.md#13-rendered-pages).

After a change of the embeddings provider or model, run
`ratatoskr-knowledge-service reindex-embeddings` once on the host.

Choose `ratatoskr_web_hostname` once: a passkey belongs to it, so another hostname later makes every
registered passkey useless. The owner adds its route in the Cloudflare dashboard; the playbook prints it at
its end, with the one of the bot.

## Running it

The controller needs Python 3.11 or later, `ansible-core`, `oras` and `gh` (logged in) on `PATH`,
and the workspace checked out with `git submodule update --init`.

```bash
cd deploy/ansible
RATATOSKR_HOST=<host> ansible-playbook site.yml --ask-vault-pass
```

[The first deployment](../../docs/FIRST_DEPLOYMENT.md) has the steps around the playbook: the look at
the host, the backup, the bot, the smoke test and the way back.

PostgreSQL and the bus are containers that the playbook makes. Before the first change it checks that
the data will not be on an SD card, and that the host has no part of an installation that it did not
make. It installs the nightly dump of the database, and starts the copy off the host when the vault file has a bucket.
With `alerts_bot_token` it also makes the monitoring stack: `ratatoskr-readiness`, VictoriaMetrics, vmalert and
Alertmanager, which writes to the owner in Telegram. `ratatoskr_monitoring: false` leaves the stack out in spite of the
token. The rules are in the [spec](../../docs/specs/host-provisioning.md#monitoring), and the first steps and the test alert
in [the first deployment](../../docs/FIRST_DEPLOYMENT.md#15-alerts-in-telegram).

## Services that wait for the owner

Three services need something that the owner makes only after the first run: ChatGPT and Claude the
user that Edge makes at the first message to the bot, and the worker of channel-digests also the
Telegram session.
The playbook installs them, does not start them, and names what is missing in its last task. A later
run starts them. [The first deployment](../../docs/FIRST_DEPLOYMENT.md#7-the-second-run) has the steps.

## Enrolling a service

A service is deployed once its repository ships `deploy/systemd/ratatoskr-<role>.service` that
joins `ratatoskr.target`, and once that repository publishes its artifact through the reusable
workflow. Then:

- Add one entry to `ratatoskr_services` in `group_vars/all/services.json`. `settings` has the values
  of its config example that this host decides. A setting whose value is empty is left out.
  `waits_for` names what the owner has to make first.
- Set the group of its nkey seed in `ratatoskr_nats_identities` of the same file.
- Add its user to `ratatoskr_users` in `group_vars/all/host.yml`, and each directory that its unit
  names to `ratatoskr_directories`.
- Name each other file that the unit reads in `files`. A service without an operator listener has
  `ready_consumer` in the place of `operator_port`: the durable from which it takes its work.
- Add a secret that the host makes to `ratatoskr_generated_secrets`, and one that the owner supplies
  to `ratatoskr_operator_files`.

Its database role is already provisioned. `deploy_inventory.rs` fails while a pinned unit has no
entry, and while an entry names a unit, binary or example that the pinned repository lacks.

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
gates.

## Testing it

```bash
cd deploy/ansible
molecule test
```

On Ubuntu, first run `sudo sysctl -w kernel.apparmor_restrict_unprivileged_userns=0`. The container has the kernel of
the computer that runs it, and the sandbox of Chromium needs user namespaces, which Ubuntu 24.04 denies to a user without
privileges. The check for the host itself is in `docs/FIRST_DEPLOYMENT.md`, section 13.

The scenario builds a Debian 13 arm64 container with systemd as PID 1 and its own Docker daemon.
It starts a loopback Bot API stand-in. Then it converges, runs the playbook again, which must change nothing,
and runs the verify cases in `molecule/default/verify.yml`:

- the host facts;
- units byte-identical to their pinned sources;
- the broker with one public key per identity and correct seed modes;
- every started service ready, and the key of notes as that service reads it;
- the three services that wait for the owner: installed and not started, and ChatGPT and Claude
  started by the run that finds the owner's user;
- the browser worker: Chromium runs in its sandbox, the worker waits for work, and its user reaches
  only the bus. No page is rendered, and the kernel of the runner has pages of 4 KiB;
- the reader of feeds, which refuses a request without the secret, and Edge, which offers feeds and
  questions to a signed-in user;
- one scrape of `ratatoskr-readiness`, and the monitoring stack: its listeners and limits, the series that the alerts
  read, and exactly one message for a stopped service, for its return, for an old dump and after an outage of Telegram;
- the provisioning order;
- a role file that fails;
- the web client: its pages and headers, `/v1/` through nginx, the listener, the kept and the removed
  release;
- the nightly dump of the database, and its copy up to the bucket, which does not exist there;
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

- It does not start the bookmark run of X. It installs `ratatoskr-x-bookmarks.timer`, and the owner
  enables it, because each run costs money.
- It connects no account of the owner: GitHub, X, Threads and Telegram channels each have a command of
  their service, in [the first deployment](../../docs/FIRST_DEPLOYMENT.md#8-connect-the-accounts).
- It makes no bucket, no rule of a bucket and no restore. The drill of Platform (`deploy/backup/`) needs another machine.
- It does not touch the tunnel: no route, no credential, no DNS record.
- It does not register the webhook of the Telegram bot.
