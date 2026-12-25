# Web operational integration profile

This is one executable acceptance profile. It builds Platform
Edge and the Web production bundle from explicit local checkouts, then starts isolated PostgreSQL
and NATS dependencies with synthetic data.

## Prerequisites

- Docker with Compose and BuildKit
- `build-gate`, `curl`, `jq`, Node.js, and `rg`
- clean local checkouts at commits already contained by each repository's `origin/main`
- Web dependencies and Playwright Chromium installed in the Web checkout

## Validate the profile contract

```sh
bash integration/tests/web_operational_profile_test.sh
```

## Run the composed smoke

Set these inputs to absolute checkout paths and full commit IDs:

```sh
export RATATOSKR_TASK_NAMESPACE=web012
export RATATOSKR_CONTRACTS_CONTEXT=/absolute/path/to/ratatoskr-contracts
export RATATOSKR_CONTRACTS_REVISION=<full-contracts-sha>
export RATATOSKR_PLATFORM_CONTEXT=/absolute/path/to/ratatoskr-platform
export RATATOSKR_PLATFORM_REVISION=<full-platform-sha>
export RATATOSKR_WEB_CONTEXT=/absolute/path/to/ratatoskr-web
export RATATOSKR_WEB_REVISION=<full-web-sha>

build-gate -- integration/run-web-operational.sh
```

The runner refuses a context whose `HEAD` differs from the requested revision or whose revision is
not contained by `origin/main`. Host ports are assigned dynamically. Raw logs and JSON responses go
only to `evidence/<namespace>/`, which Git ignores; the fleet changeset records the reviewed result.

The smoke checks healthy status, member refusal, owner operational reads, real-page keyboard and axe
results, NATS degradation, recovery, and namespaced teardown. Fixture credentials are fixed,
non-secret values used only by the disposable database and are never printed.

## NATS authorization

Every profile that starts a broker renders its NATS file from Platform's deployed
`deploy/nats/ratatoskr.conf` with `integration/lib/nats-conf.sh` (`render_nats_conf`), at the Platform
revision under test, so a profile runs under the same ACL as production. The library needs `go` once
for the nkeys module. Check it with:

```sh
bash integration/tests/nats_conf_test.sh
```

The profile contract tests (`export_agent_product_profile_test.sh`, `telegram_library_profile_test.sh`,
`telegram_notification_profile_test.sh`) end with a step that starts a sentinel container, so they need
a reachable Docker daemon; without one only their static assertions can be exercised.

`web-operational` joined the other profiles in XR-021 round 3: its broker used to start from
command-line flags with no authorization, and it now runs the rendered file for the Edge identity.
`tests/no_unauthenticated_broker_test.sh` fails when any compose profile starts a NATS broker
without one.

## Telegram notification profile (TG-010)

Validate the port/deployment and Compose contracts against an exact Telegram checkout:

```sh
RATATOSKR_TELEGRAM_CONTEXT=/absolute/path/to/ratatoskr-telegram \
RATATOSKR_TELEGRAM_REVISION=<full-telegram-sha> \
  integration/tests/telegram_deployment_profile_test.sh
integration/tests/telegram_notification_profile_test.sh
```

Run the composed profile with clean child checkouts already contained by their `origin/main`:

```sh
export RATATOSKR_TASK_NAMESPACE=tg010-local
export RATATOSKR_CONTRACTS_CONTEXT=/absolute/path/to/ratatoskr-contracts
export RATATOSKR_CONTRACTS_REVISION=<full-contracts-sha>
export RATATOSKR_PLATFORM_CONTEXT=/absolute/path/to/ratatoskr-platform
export RATATOSKR_PLATFORM_REVISION=<full-platform-sha>
export RATATOSKR_TELEGRAM_CONTEXT=/absolute/path/to/ratatoskr-telegram
export RATATOSKR_TELEGRAM_REVISION=<full-telegram-sha>

build-gate -- integration/run-telegram-notification.sh
```

The runner uses fresh PostgreSQL 17 and JetStream state, runtime-generated credentials, a fake Bot
API, dynamic loopback host ports, and the exact `ratatoskr-<namespace>` Compose project. It proves
the article flow reaches its final Telegram projection, enabled/suppressed/duplicate notification
decisions are enforced, and dispatcher readiness fails closed for absent or mismatched Platform
durables. `evidence/<namespace>/` is ignored raw evidence; `TG-010` records the reviewed bounded
summary. This is synthetic integration evidence, not hosted-CI, live-provider, or deployment proof.

## Telegram library profile (TG-011)

Validate the task namespace, service topology, dynamic ports, fixture boundary, runner assertions,
reviewed evidence shape, and exact teardown plan:

```sh
integration/tests/telegram_library_profile_test.sh
```

Run the composed profile with clean child checkouts already contained by their `origin/main`:

```sh
export RATATOSKR_TASK_NAMESPACE=tg011-local
export RATATOSKR_KNOWLEDGE_CONTEXT=/absolute/path/to/ratatoskr-knowledge
export RATATOSKR_KNOWLEDGE_REVISION=<full-knowledge-sha>
export RATATOSKR_PLATFORM_CONTEXT=/absolute/path/to/ratatoskr-platform
export RATATOSKR_PLATFORM_REVISION=<full-platform-sha>
export RATATOSKR_TELEGRAM_CONTEXT=/absolute/path/to/ratatoskr-telegram
export RATATOSKR_TELEGRAM_REVISION=<full-telegram-sha>

build-gate -- integration/run-telegram-library.sh
```

The runner builds real Knowledge, Platform, webhook, and dispatcher processes, creates disposable
Platform/Knowledge/Telegram databases from their current schemas, and uses a recording synthetic
Bot API. It proves owner-scoped `/search`, filtered `/unread`, token-bound `/read`, replay and
foreign-scope refusal, favorite preservation, and health-backed capability disappearance/recovery.
Raw output remains under ignored `evidence/<namespace>/`; the reviewed boundary is
[`evidence/TG-011.md`](evidence/TG-011.md).

This profile does not read `workspace.lock`. TG-011 pins its inputs through required full revision
variables, and refuses dirty, mismatched, or unpublished revisions. `RATATOSKR_ALLOW_DIRTY_SOURCES=1` and `RATATOSKR_ALLOW_UNPUBLISHED=1` exist only for a
clearly labelled pre-publication smoke; their output cannot satisfy the exact-revision evidence row.

## Native smoke (no Docker)

`integration/native/` drives the cross-repository flows through Edge on one machine without Docker,
with the deployed NATS ACL and the checked-in PostgreSQL provisioning, on the production loopback
ports. It is a manual run and not a CI gate. Read [`native/README.md`](native/README.md) before
running it: it states what each flow does, what is faked or seeded, what it cannot show, and what the
last run of each flow through `run.sh` gave. `tests/native_smoke_contract_test.sh`
checks the scripts without starting a service.

## Site owner editing and notes write-back

`run-site-owner-editing.sh` builds and composes the real Platform, Sites, Notes and Knowledge
services with PostgreSQL/pgvector and NATS. Domain listeners keep their loopback-only peer rules:
all containers share one task network namespace. Only Edge's public and operator ports are exposed,
on dynamically assigned loopback ports. NATS uses Platform's deployed ACL with new task-only nkeys.
The PostgreSQL trust setting is confined to that private network; PostgreSQL has no host port.

Set a unique `RATATOSKR_TASK_NAMESPACE`, plus `RATATOSKR_<REPO>_CONTEXT` and
`RATATOSKR_<REPO>_REVISION` for `PLATFORM`, `SITES`, `NOTES` and `KNOWLEDGE`. Each revision must be
the context's clean HEAD and belong to its `origin/main`. The runner refuses an existing Compose
project of that name. `--validate` renders the profile and does not start services. A normal run
builds one service at a time and removes only its own project and volumes on exit.
The profile prepares gh 2.102.0 and oras 1.3.0 from the reviewed runtime manifest, verifies both
archive and binary SHA-256 values, and installs them with the reviewed trust root at fixed
root-owned paths inside the disposable Sites container. It uses public GHCR without a token.
Sites and its tool children share a 512 MiB limit, no swap, one CPU and 128 tasks.

The HTTP scenario signs in through the consent protocol, checks a stale edit conflict, then checks
that a current edit becomes one revision and one event only after the fake device acknowledges it.
A repeated acknowledgement must add nothing. The publication is manual: anonymous content must
stay on the old release until an explicit release request, whose new release id must arrive on a
real anonymous SSE stream. A seeded owner document and a second user's document share one search
term; both site search routes must return only the owner's document. Separate write-back legs use
a fake Sync working tree for rename/link rewrite and property writes, and a fake device for refusal
and a partially applied rename group with one conflict.

Only principals, the device/Sync peer and Knowledge input rows are fixtures. The services, HTTP
routes, blob transfers, command outboxes, deployed NATS permissions and event consumers are real.
The scenario does not test a browser UI, a real Obsidian Sync server, an LLM provider, TLS termination
or production host permissions. Containers use a disposable root identity to read private generated
keys and their own volumes; the Molecule checks cover service users and host group permissions.

`RATATOSKR_SITE027_APT_HTTPS=1` is an explicit build workaround for networks that refuse Debian's
HTTP mirror. It makes private copies of the pinned child Dockerfiles, changes the mirror scheme to
HTTPS, copies the builder's verified CA bundle before runtime package installation, and selects the
already installed Rust 1.100.1 toolchain without downloading optional components. Release builds
use two Cargo jobs. The Notes fixture uses the same job bound. It changes no child
source or lockfile and weakens no TLS or package verification. Evidence records this deviation in
`build-deviations.txt`. `result.json` records the exact revisions, assertions and fixture boundaries.

The same run checks a genuine SDK bundle signed by the pinned reusable workflow. It refuses
unsigned proof, a changed artifact digest, a foreign immutable repository ID and stale approval,
then stores, retries and activates the exact valid artifact through Edge. It records the combined
Sites/tool cgroup peak and limits in `verifier-memory.json`. This run uses a disposable root user;
Molecule checks the service users, installed tool ownership and host permissions separately.
The fixture is public source `c88dd4fd1bd291fe38909d31d6c1681a460bddc4`, with signed evidence committed
under `integration/fixtures/site028-real-proof/`. The registry artifact remains an external input.

The same run includes [the SITE-025 privacy scenario](sites-privacy/README.md). It uploads the
committed privacy vault through Notes and requests the first release through Edge. Anonymous
requests read every release page and asset and search all private canaries. The workspace
`sites-integration` job runs this profile on arm64 against the exact committed child pins.
`result.json` is published only after source validation and successful teardown.

## Reading path

`run-reading-path.sh` follows one page from its address to the reader. It builds and composes the real
Platform, Knowledge, Extractor, Telegram and web client with PostgreSQL/pgvector and NATS.

### What it checks

- A page in `windows-1251` with Cyrillic text, a nested list, code, a table and a quote is captured
  through Edge, fetched by the Extractor and analysed by Knowledge. The operation ends with the analysis
  as its result. Edge returns every block with its exact text, the summary, the address of the page, and
  citations that lead to the cited blocks.
- A Russian query finds the Russian text by another word form, with the form of the text marked. The same
  query ranks an English text on the same subject above an English text on another subject, and stops
  finding it when the embeddings fail.
- A link that is sent to the bot becomes one message, which ends as the title, the summary and the key
  points. Chromium opens the exact address of its "Open" button, gets the sign-in page, signs in with the
  code that the bot sent on `/login`, and shows the same analysis and every block.
- A cancel while the model works ends the operation as `cancelled`. The answer that comes after it breaks
  the contract. Knowledge asks once more in such a case, which a second page without a cancel shows, so a
  call after the cancel would be seen.
- Another signed-in user gets `404` for the analysis and for the document, the same as for an unknown id.
- nginx runs the site file that the playbook installs on the host
  (`deploy/ansible/roles/web_client/files/ratatoskr-web.conf`), and a second server in front of it plays
  `cloudflared`. A page has the security headers and an answer of the API has not. The refusal of a chunk
  of 16 MiB without a session arrives through both proxies every time.

Each check is recorded with what it saw, also after an earlier one failed. The run fails when one check
fails.

### How to run it

The runner needs Docker with Compose, `go`, `openssl`, `python3` 3.11 or later, and Node.js with
Playwright and its Chromium where `require("playwright")` finds them, for example with `NODE_PATH`. The
contract test needs `rg`.

Set a unique `RATATOSKR_TASK_NAMESPACE`, and `RATATOSKR_<REPO>_CONTEXT` and `RATATOSKR_<REPO>_REVISION`
for `PLATFORM`, `KNOWLEDGE`, `EXTRACTOR`, `TELEGRAM` and `WEB`. Each revision must be the clean HEAD of
its checkout and belong to its `origin/main`.

```sh
bash integration/tests/reading_path_profile_test.sh   # the contract of the profile, starts no service
integration/run-reading-path.sh --validate            # renders the composition
integration/run-reading-path.sh
```

- `RATATOSKR_ALLOW_UNPUBLISHED=1` accepts a revision that is not on `main`. `inputs.txt` records it, and
  such a run is no evidence for a pin.
- `RATATOSKR_READING_PATH_<REPO>_DOCKERFILE` names another Dockerfile, for a network that cannot build the
  committed one. `inputs.txt` records it as a build deviation.
- `RATATOSKR_READING_PATH_SUBNET` replaces the address range of the page server, `11.94.17.0/24`.

The evidence goes to `evidence/<namespace>/`: `checks.json` after a failed run, `result.json` after a
passed one, the logs, and a picture of the reader. The runner removes its containers, volumes and private
directory in both cases. The images stay, so that the next run builds faster.

### What is fake or seeded

- The web site, the model provider and the Bot API are `fixtures/reading-path/fakes.py`. All text is
  invented.
- The answers of the model are scripted for each page. They say nothing about the quality of an analysis.
- The embeddings come from a table of concepts: words of one subject share one direction, in both
  languages. The table replaces a multilingual model, so the check proves the way of a vector through
  storage and ranking, not that a real model connects the two languages.
- The second user gets one row in `telegram.identities` by SQL, because only the owner is admitted by
  configuration. Platform learns both users from the real sign-in.
- The keys, the certificate, the bot token and the webhook secret are made for each run.

The Extractor refuses loopback and private addresses, and nothing here changes that. The page server is a
container of its own with an address in a range that is public for the Extractor. Inside the composition
this hides the real owner of the range. The other containers share one network namespace, because the
domain listeners accept loopback peers only. TLS ends in the web container with a certificate that the
scenario trusts and that Chromium accepts by its key alone.

### What it does not show

- A site and another user. The Sites service would add a fifth Rust build and its verifier tools.
  `run-site-owner-editing.sh` runs Sites with a second user's document and checks that a site search does
  not return it. It has no request of a second user for the site itself. The Platform test
  `crates/public-api/tests/site_ownership.rs` checks the `404` for two routes, the withdrawal of the
  approval and the sign-in to the site, with a stub of Sites.
- A document of more than one page. The scenario follows `next_offset` and reads once from the middle, but
  the pages here fit into one answer.
- A real model, a real embedding model, Telegram itself, the rendering of a page in a browser worker, PDF
  files, notifications, and the permissions of the host. The containers read their private keys as a
  disposable root user.

## Public OCI proof capability probe (SITE-028)

`integration/tests/site_bundle_real_proof.sh` verifies the real public Sites service-release OCI
manifest and its Sigstore proof with `gh` 2.102.0 and `oras` 1.3.0. It uses private empty tool
configuration and no token, checks the raw manifest/proof digests and signed identity, then adds
one byte to the manifest and requires verification to fail. It writes evidence under
`evidence/site028-real-proof/`, or the explicit `RATATOSKR_EVIDENCE_DIR`.

Run it manually with the approved tools on PATH, or absolute `RATATOSKR_GH_BIN` and
`RATATOSKR_ORAS_BIN` paths. It needs public GHCR and Sigstore network access. It downloads only
metadata and proof, and publishes nothing. This is a capability probe on a service artifact,
not acceptance of the site-bundle workflow, production verifier, ARM64 ABI or memory budget.

The scenario HTTP client retries only unexpected 429 responses, at most four attempts. It keeps
the same request body and idempotency key, waits for numeric `Retry-After` (at least one second
when missing or invalid), and checks its remaining retry budget. The same opener handles SSE
handshakes. Expected 429 and other refusals are returned to the assertions without retry. The
loopback HTTP tests run with the profile contract check; they do not replace the real profile.
