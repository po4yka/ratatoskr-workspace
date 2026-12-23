# Quality gates

> Status: Implemented  
> Owner: `ratatoskr-workspace`  
> Last reviewed: 2026-10-14
> Related: `DEVELOPMENT.md`, `TESTING.md`, `THREAT_MODEL.md`, `docs/ARCHITECTURE.md` section 11

## Scope

This document records the static analysis, the linters, the continuous integration and the Git hooks
that the 22 Ratatoskr repositories have today. It also records the checks that were measured and
then rejected, and it gives the reason for each rejection.

Workspace CI does not replace repository CI. Each repository owns its own gate. This document
describes the fleet, because the controls are identical in each repository and a reader must be able
to find the policy in one place.

Every number in this document comes from a command that was run. If you change a control, run the
command again and correct the number.

The fleet is 22 repositories, and that number is measured rather than asserted. On 2026-10-15
`users/po4yka/repos` lists exactly 22 non-archived, non-fork repositories whose name begins
`ratatoskr-`, all public and all with `main` as the default branch. The nineteenth is
`ratatoskr-notes` and the twentieth is `ratatoskr-obsidian-plugin`, both pinned by the workspace with
OBS-023. The twenty-first is `ratatoskr-sites` and the twenty-second is `ratatoskr-site-sdk`, both
created for SITE-025, and the workspace pins both. So `repos/` holds 21 gitlinks, and the fleet is
21 product repositories and the workspace.

This paragraph was first written twice on 2026-08-19, and the reason is worth keeping. `ratatoskr-web`
was created that afternoon, and a count taken between the two events read 16 and concluded the
repository did not exist. Both readings were correct when they were taken. What made the second one
wrong an hour later is that it was a count: the drift check below discovers the list instead, which
is why it needed no edit when the seventeenth repository appeared, and why this document is the only
thing here that did.

The retired first-generation client of the same name is a separate thing entirely. It had no Git
remote, shared no history with the repository counted above, and its local archive has been deleted.

## Workspace snapshot gate

`.github/workflows/ci.yml` is the workspace-specific gate added with WS-013. It recursively checks
out the twenty-one public submodules and runs the pinned Rust formatter, Clippy, complete test suite,
`cargo-deny` license/source/advisory policy, `./ws lock check`, and strict `./ws doctor`.

The same local boundary is:

```bash
build-gate -- sh -lc 'cd harness && cargo fmt --all -- --check && cargo clippy --workspace --all-targets --all-features --locked -- -D warnings && cargo test --workspace --all-features --locked'
cd harness && cargo deny check
cd ..
./ws manifest check
./ws lock check
./ws status
./ws doctor
```

Fixture tests prove diagnostics and non-mutation; the committed-snapshot test proves the exact 21
IDs, paths, audited gitlink SHAs, nonempty pinned-object evidence, clean baselines, and lock freshness.
Further tests in `harness/crates/workspace-core/tests/` read the pinned submodules, so they
stay red between a child merge and the pin advance, by design. `port_allocation.rs` fails when the
`## Ports` table of `docs/DEPLOYMENT_TARGET.md` lists a port twice or omits a documented listener, and
when a repository's `deploy/**/*.example` or `.env.example` binds a port that is not in the table or
that another listener already holds. `bus_acl.rs` fails when `ratatoskr-platform`'s
`deploy/nats/ratatoskr.conf` does not hold exactly the fifteen identities (SITES since SITE-025), when a service-carried
copy of its stanza differs from the reviewed one (comments, whitespace and the nkey token ignored),
when a non-Edge identity can create topology or read the bus wholesale, and, since XR-021 round 3,
when any non-Edge stanza subscribes to anything but its own `_INBOX_<name>.>` prefix (Edge keeps
`_INBOX.>`), when a non-Edge identity has no vendored copy (fourteen are listed), or when the owning
repository's non-test `.rs` files do not hand the prefix to `custom_inbox_prefix(` (the literal itself,
or a `const` of that value used by a call in the same crate; a mutation test changes the literal and
drops the call). That last check is a text scan: it proves the literal and the call exist together,
not that the call sits on the connection the service really opens, which each service's real-broker
test proves. Both fail loudly for a repository that is not checked out instead of skipping it. Neither
contacts a broker: the real-broker permission matrix lives in `ratatoskr-platform`.
`bus_acl.rs::sites_stanza_allows_its_durables_and_events` (SITE-025) fails when the SITES stanza
lacks the info, next or ack permission of one of its four durables or one of its two event subjects,
allows a `cmd.` subject, or when any stanza names `cmd.sites.release.build_requested.v1`, which only
EDGE publishes, through `cmd.>`.
`edge_upstreams.rs` fails when an address in `ratatoskr-platform`'s `edge.conf.example` for a route
whose service exists (Knowledge 8091, GitHub 8092, ChatGPT 8096, Claude 8097) is not bound, outside
the operator listener, by a deploy example of the owning repository, and when a route appears that is
in neither the implemented group nor the allow-list of routes without a service (vault 8093, social
8094, ai-archive 8095). It cannot see that the service really serves the route on that listener; the
service's own tests do. `bus_durables.rs` fails when a fixed durable of `ratatoskr-platform`'s
`crates/eventing/src/stream.rs` table (the thirty service-owned ones: twenty-three after round 5, the
two Knowledge durables of the notes events from OBS-023, the notes write durable from OBS-024 and the
four sites durables from SITE-025; the three social capture durables, the Telegram notification durable and the two AI-archive projections) lacks its name and
filter as a row there, or when the owning repository's tracked `.rs` files do not hold the name and
the filter as string literals; a mutation test proves the scan reports a renamed durable. It is a
text scan: it cannot see a literal assembled at run time, and says nothing about `max_deliver` or the
stream. Its ack-wait test, `service_ack_wait_constants_agree_with_edges_durable_table` (XR-021 round
4), reads the wait Edge's row gives each durable (a `.with_ack_wait_seconds(N)` call, else the standard
30) and fails when it differs from the constant the service states (`INGEST_ACK_WAIT_SECONDS` and
`CHANNEL_RECAP_ACK_WAIT_SECONDS` in Knowledge, `NOTIFICATION_ACK_WAIT_SECONDS` in Telegram, and
`WRITE_ACK_WAIT` in notes, which may be a `u64` or a `Duration::from_secs(N)`) or from the value
CONTRACTS S04 fixes (120 for the four Knowledge ingest durables, 30 for the recap and the
notification durable). `edge_provisions_the_sites_durables_with_their_contract_ack_waits` compares
Edge's rows of the four sites durables with the waits that SITE-025 fixes (300, 120, 30 and 30
seconds), and `sites_service_ack_waits_agree_with_edges_durable_table` compares Edge's rows with the
last argument of each `DurableSpec::of(` call in `Durables::production()` of the sites
`services/sites/src/consumer.rs`, because the sites service states its waits there and not as one
constant for each durable; a unit test changes that argument. The owner test finds the four names
and filters in the sites consumer. It cannot see a constant that is computed, a wait set through a differently
named builder, or a service that ignores its own constant; a mutation test changes one literal on each
side. It failed first for Telegram, which stated no constant before round 4.
`schema_in_place.rs` (round 4) fails when a tracked `schema.sql` of any repository holds an
`ALTER TABLE` that adds a column, with the file and the line, because while the development status
holds a schema change edits the one current definition in place. A constraint addition, the way a
foreign key that closes a cycle between two tables is written in X, Instagram and Vault, is allowed.
It is a text scan: a semicolon inside a string literal or a dollar-quoted body would cut a statement
short, and it cannot see a column that application code adds at start-up. It failed first against the
round 3 ChatGPT pin with the seven statements that the pin carried.

XR-021 round 5 added four checks and changed two. Every one of them is a text scan of pinned files and
says what it cannot see.

- `bus_durables.rs` lists the twenty-three service durables, the five new ones being
  `ratatoskr_{chatgpt,claude,x,instagram,threads}_deletion_acks`. Platform names their shared filter
  once, as the constant `DELETION_ACKNOWLEDGED_SUBJECT`, so the row matcher now resolves a bare
  upper-case identifier through a `const NAME: &str = "value";` in the same text, and a separate test
  fails when the length that `DOMAIN_CONSUMERS` declares differs from the list. It still cannot see the
  ack wait of the five new durables: the services state theirs as a `Duration`, not as the `u64`
  constant the ack-wait test reads, and Edge gives them the standard 30.
- `bus_acl.rs` lists the same durables with their owners, checks that KNOWLEDGE alone may publish
  `evt.knowledge.deletion.acknowledged.v1` and that CHATGPT and CLAUDE alone may publish
  `cmd.platform.stream_erasure.requested.v1`, and adds invariant 7: no stanza but EDGE may publish a
  subject that starts with `$JS.API.STREAM.`. The literal rule of the contract also catches
  `$JS.API.STREAM.INFO.KV_browser_worker_completions` in the browser worker's stanza, which opens its
  own completion bucket and changes nothing, so the check allows the stream info of a `KV_` bucket and
  nothing else under that prefix. It does not read what Edge's `$JS.API.>` permits; the real-broker
  matrix in `ratatoskr-platform` and flow F0 do.
- `tombstone_acks.rs` fails when the set of stanzas allowed to publish
  `evt.ai_archive.subject.tombstoned.v1` or `evt.social.source.removed.v1` differs from the set of
  services that have a `*_deletion_acks` durable in Edge's table, in either direction. It cannot see
  that a service consumes its durable or records the acknowledgement; the producers' broker tests and
  flow F6 do. A mutation test renames one durable in a copy of the table.
- `alert_rules.rs` fails when a series in an `expr:` of `ratatoskr-bus-alerts.rules.yml` is neither a
  constant of Platform's `crates/telemetry/src/metrics.rs` nor covered by the file's own documented list
  of producer-side suffixes, and when an alert lacks `for`, `labels.severity` or `annotations.summary`.
  It is a line scan, not a YAML or PromQL parser (the harness takes no parser dependency, and
  `deny.toml` allows three licences and denies duplicate versions), so a PromQL function outside its
  word list shows up as an unknown series and fails, the safe direction. It does not prove that the
  file parses (flow F0 parses it with the selected interpreter's YAML library or Ruby), that a threshold
  is sensible, or that the producers export the series the last alert names.
- `base_urls.rs` fails when a key that points one fleet service at another (twenty are listed: the
  Knowledge README and digest-source origins, the channel-digests Knowledge origin, the Telegram Platform
  origin, Platform's channel-digests and route listeners, and the receivers' listeners) names a port other
  than the one `docs/DEPLOYMENT_TARGET.md` gives that service. The list is written down, not discovered:
  a new key that points at another service has to be added by hand. It passed from the first run (it
  closes a coverage gap, R4 verdict 2) and carries a mutation test as its red.

Four of them were run red against the round 4 pins before the pins advanced, each for the reason it
states: `bus_durables.rs` failed four tests (Platform's rows and `platform_stream_erasure`, the five owner
literals, the declared length of 18, and the unmodified-table precondition of the mutation test),
`bus_acl.rs` two (no consumer-info permission for the five durables, no holder of the two new publish
rights), `tombstone_acks.rs` two and `alert_rules.rs` three (the rule file did not exist). `base_urls.rs`
and the invariant 7 test passed against the round 4 pins and rely on their mutation tests.

`contracts_pin.rs` fails when the `Cargo.lock` of any Rust repository resolves a `ratatoskr-*` git
package of the contracts repository to a commit other than the `contracts_sha` the XR-021 changeset
names, or to more than one commit, because Cargo treats two revisions of one git repository as
different crates. It reads lock files; it cannot see a stale lock (`cargo build --locked` in the
repository's own CI does), a vendored contracts crate, or a mirror URL. `postgres_roles.rs` fails when
a `deploy/systemd/*.conf.example` holds a database URL whose host, port or database is not
`127.0.0.1:5432/ratatoskr`, or whose role no checked-in `deploy/postgres/role.sql` (or Platform's
`01-database-and-roles.sql`) creates, and when Knowledge's role file does not create the `vector`
extension. It is a text scan: it cannot run the SQL, cannot see a password, and cannot see a URL
assembled from separate keys. `shared_secrets.rs` fails when one of the four key pairs that must carry
one secret (Edge and the channel-digests API, Knowledge and the channel-digests API in both
directions, Knowledge and GitHub) is missing on either side, so a renamed key fails the gate. It
cannot compare values, because every example holds `CHANGE-ME`; a mismatch of values surfaces only as
a 401 between the services at run time, and the native smoke renders one random value into both
sides. At the round 3 pins it passed from the first run, because the four pairs were already spelled
consistently: it guards against a rename and did not fail first.

The tests that need Docker, the composed profiles under `integration/`, are not part of this gate and
were not run for XR-021 round 2 or 3; their static contract tests ran with a stubbed `docker`, and
`integration/tests/no_unauthenticated_broker_test.sh` fails when any compose profile starts a NATS
broker without a rendered configuration. The `sites-integration` job runs the task-specific
`site-owner-editing` composed profile on arm64: consent, conflict, acknowledged edits, explicit
release and SSE, owner-scoped Knowledge search, Notes write-back, and the privacy vault. Its
principals, device/Sync peers and Knowledge input are synthetic; its domain services, HTTP, SQL and
bus are real. This gate does not prove browser or Obsidian acceptance or host permissions.

The older multi-service run is `integration/native/`: a manual,
machine-dependent harness that builds the services natively, runs them under the deployed ACL with
the checked-in PostgreSQL provisioning on the production loopback ports, and drives eight flows
through Edge. It is not a CI gate and nothing in CI runs it;
`integration/tests/native_smoke_contract_test.sh` checks only the scripts. The results recorded for
XR-021 rounds 3 and 4 came from by-hand scripts, not from `run.sh`. In round 5 every flow F0 to F7 was
run through `run.sh` as committed (workspace commit `4d95fa7`), one at a time, against the `origin/main`
of each child, which are the commits the round 5 pins record, and each ended `PASS`; the README gives
the assertion counts. That is the first evidence the committed flows work, with the limits the README
and the changeset state: the new legs were not run against the round 4 heads, so none of them is shown
to fail without its fix; the contract test starts no service, so it shows the scripts agree with their
fixtures and not that a flow passes. What
it cannot show is
stated in `integration/native/README.md` and in the changeset: real MTProto acquisition, live X,
Meta, Threads, OpenRouter and Telegram responses, the Export Agent's keychain and Swift client, TLS
through `cloudflared`, systemd sandboxing, the Raspberry Pi's glibc and page-size behaviour, and
anything beyond single-machine loopback. The changeset records which flows ran, which hops were faked
and which were not run.

The composed profile `site-owner-editing` of SITE-027 (tasks 12.2 and 12.3) is planned and does not
exist yet. It is to compose Platform, sites, notes, Knowledge, NATS and PostgreSQL with namespaced
resources, sign in through the consent flow, edit a published note with a stale and then a current
`base_hash` (`edit.conflicted`, then `edit.completed`), check that a `manual` publication still
serves the old text until a release, check `release.published` on an anonymous stream, and check
that the site library and knowledge search hold no item of a second user. Like the other composed
profiles it needs Docker and is not part of this gate. Until it runs, the evidence for SITE-027 is
the tests of each child repository and, from the step that pins Platform and sites together, the
two harness checks of tasks 12.4 and 12.5: the SITES stanza allows `evt.sites.draft.changed.v1`, and Platform's table names `platform_site_events`
with both filters, owned by EDGE.

This gate does not rerun child CI, deploy the fleet, contact a provider, or establish runtime
end-to-end health.

## The release-artifact gate

`.github/workflows/reusable-release-artifact.yml` is the one definition of what a repository that
ships a systemd unit publishes for a commit on `main` (openspec `release-artifacts`, ADR-0009). On a
native `ubuntu-24.04-arm` runner it builds the repository's Dockerfile `export` stage, and refuses
to publish when a unit's `ExecStart=` binary is missing from the export, when the export holds a file
that no unit starts, when a binary is not an `aarch64` ELF, or when it requires a `GLIBC_` version
newer than 2.36. It then writes `SHA256SUMS` and an SPDX SBOM, pushes
`ghcr.io/po4yka/<repository>:sha-<commit>` with `oras`, refuses to move a tag that already exists, and
attests the digest with GitHub build provenance.

Two checks in this repository keep it honest:

- `release_artifact_check.rs` lifts the check block between `# BEGIN artifact-check` and
  `# END artifact-check` out of the workflow and runs it against generated ELF fixtures: a missing
  binary, an extra file, an `x86-64` binary and a `GLIBC_2.38` requirement are refused, and a
  complete export is accepted with a `sha256sum -c` file. A reusable workflow cannot be called in a
  way that is expected to fail, so this is where the refusals are proven.
- The `release-artifact-selftest` job in `ci.yml` calls the workflow with `publish: false` against
  `harness/fixtures/release-artifact/`, which exports one real Debian 12 `aarch64` binary. It proves
  that the build, the check and the SBOM steps work together on the runner the callers get.

What it cannot see: the attestation proves which workflow built a digest from which commit, not that
the binary is correct. The repository's own arm64 smoke test, which runs before the call, is the
evidence that the binary starts, answers readiness and stops cleanly. The GLIBC check reads the
version strings in the binary, so a requirement loaded at run time through `dlopen` is outside it.

## The provisioning gate

`deploy/ansible/` is checked in two places (openspec `host-provisioning`):

- `deploy_inventory.rs` in the harness fails when a pinned repository ships a
  `deploy/systemd/ratatoskr-*.service` that `group_vars/all/services.json` does not enroll. A
  template unit (`ratatoskr-*@.service`) is enrolled in `ratatoskr_template_units` and never in
  `ratatoskr_services`, a plain unit never in `ratatoskr_template_units`, and every listed template
  unit must ship at its pin. The playbook installs a template unit and never starts it. It also
  fails when an enrolled service names a unit, binary or config example that its pinned repository
  lacks, when an enrolled unit does not carry `PartOf=` and `WantedBy=ratatoskr.target`, when a pinned
  `deploy/postgres/role.sql` is not provisioned under the role it creates, and when the Ansible tree
  holds a copy of a child deploy file, an unencrypted vault file, an nkey seed or a private key.
  `release_artifact_callers.rs` fails when a repository that ships a unit other than a template
  unit does not call the reusable release-artifact workflow exactly once, pinned to a commit.
- The `molecule` job in `ci.yml` converges the playbook on a Debian 12 arm64 stand-in with systemd
  and its own Docker daemon, on a native arm64 runner. It requires a second run to report zero
  changes, and then runs the verify cases in `deploy/ansible/molecule/default/verify.yml`: host facts,
  byte-identical units, the notes template units with their client and polkit rule, the notes blob
  read group, the broker's keys and seed modes, readiness of every service, the monitoring
  lines, the provisioning order, a failing role file, no restart on a rerun, the freeze guard, a pin
  that disagrees with the lock, a tampered artifact cache, no secret in a verbose run, and
  `ratatoskr.target` stopping every service.

What it cannot see: the stand-in is a container and not the Pi. It has no NVMe, no log2ram, no 16 KiB
pages, no real Bot API (a loopback stand-in answers `getMe`) and no host monitoring stack (a fixture
replaces it). Its `shared-postgres` is the pgvector image, not the host's `imresamu/postgis`, so
whether the host's cluster can create the `vector` extension is outside this gate. The ufw case reads
the recorded rule, not live netfilter. The freeze means none of it has run on the host.

## What each repository has

All 22 repositories are public. The default branch of each repository is `main`. The table was measured on 2026-10-14 with read-only `GET` calls to the endpoints that [Platform state](#platform-state) writes, to `rules/branches/main`, and to the tree of `main` in each repository. `ratatoskr-obsidian-plugin` was measured the same way on the day it was pinned, and `ratatoskr-sites` and `ratatoskr-site-sdk` on 2026-10-15.

| Control | Repositories | Notes |
|---|---|---|
| `.gitattributes` | 22 of 22 | One line: `* text=auto eol=lf` |
| `.editorconfig` | 22 of 22 | Editor defaults. No check enforces the file |
| `.githooks/pre-commit` | 22 of 22 | Identical file. See [Git hooks](#git-hooks) |
| The assistant guard files: `.claude/settings.json`, `.codex/rules/git-safety.rules`, `opencode.json` | 22 of 22 | Identical files, added on 2026-12-23. They refuse irreversible commands. See [Agent harness](AGENT_HARNESS.md#the-guard-files) |
| Branch ruleset on `main` | 22 of 22 | `deletion`, `required_signatures` and `required_status_checks`, which lists the three shared checks and the repository's own CI jobs. See [What the ruleset requires](#what-the-ruleset-requires-and-what-it-cannot) |
| Dependabot alerts | 22 of 22 | GitHub reports a vulnerable dependency |
| Dependabot security updates | 22 of 22 | GitHub opens a pull request for an advisory against a locked dependency. See [Dependabot](#dependabot) |
| `.github/dependabot.yml` | 22 of 22 | Version updates for the `github-actions` ecosystem, grouped, monthly, with a seven-day cooldown |
| `allow_auto_merge`, and `.github/workflows/dependabot-automerge.yml` | 22 of 22 | Identical wrapper. A Dependabot pull request merges itself once every required check passes. See [Dependabot](#dependabot) |
| Secret scanning and push protection | 22 of 22 | GitHub gives these to a public repository |
| `sha_pinning_required` for Actions | 22 of 22 | A workflow must pin each action to a commit SHA |
| The fleet gate, `.github/workflows/fleet.yml` | 22 of 22 | Identical wrapper around the workspace's `reusable-fleet.yml`. See [The fleet gate](#the-fleet-gate) |
| The workflow gate, `.github/workflows/zizmor.yml` | 22 of 22 | Identical wrapper around the workspace's `reusable-zizmor.yml`. See [The workflow gate](#the-workflow-gate) |
| `openspec / specs` in `required_status_checks` | 22 of 22 | Added after the name had been published by a real run, and read back on each repository |
| `delete_branch_on_merge` | 22 of 22 | A merged branch is deleted by GitHub at the merge. See [A merged branch is deleted](#a-merged-branch-is-deleted) |
| The spec gate, `.github/workflows/openspec.yml` | 22 of 22 | Identical wrapper around the workspace's `reusable-openspec.yml`. See [The spec gate](#the-spec-gate) |
| `openspec/config.yaml` | 22 of 22 | Present everywhere and deliberately NOT identical: its `context:` names one repository. See [The spec gate](#the-spec-gate) |
| `skills-lock.json` | 17 of 22 | The `skills` CLI lockfile. Its `po4yka/rust-skills` entries are identical in the 16 whose stack is Rust; the workspace also locks `plannotator/effective-html`, and `ratatoskr-web` has its own, for design skills |
| The Rust skill catalogue, `.agents/skills/` | 16 of 22 | 18 skills vendored from `po4yka/rust-skills`, identical in every repository whose stack is Rust. See [The Rust skill catalogue](#the-rust-skill-catalogue) |
| Size limits in a linter configuration | 20 of 22 | `clippy.toml` in the fifteen with a root `Cargo.toml` and in the workspace `harness/`, `eslint.config.js` in `ratatoskr-web`, `ratatoskr-browser-extension`, `ratatoskr-obsidian-plugin` and `ratatoskr-site-sdk`. See [Size limits](#size-limits) |
| A repository gate, `.github/workflows/ci.yml` | 22 of 22 | Every repository, on `push`, `pull_request` and a weekly schedule. See [A `main` nobody pushes to](#a-main-nobody-pushes-to) |
| The advisory check, `.github/workflows/advisories.yml` | 16 of 22 | Every repository with Rust, as a wrapper around the workspace's `reusable-advisories.yml`. The workspace wrapper passes `manifest-dir: harness`, so it differs from the other fifteen, and the drift check requires only its presence. `ratatoskr-web`, `ratatoskr-obsidian-plugin` and `ratatoskr-site-sdk` audit their own tree in `ci.yml` because `npm audit` needs the lockfile and not a schedule. See [The advisory check](#the-advisory-check-that-runs-when-nothing-has-changed) |
| The drift check, `.github/workflows/drift.yml` | 1 of 22 | In `ratatoskr-workspace`, and it reads all 22. See [The drift check](#the-drift-check) |
| The release, `.github/workflows/release.yml` | 2 of 22 | In `ratatoskr-platform` and `ratatoskr-browser-extension`. See [Deployment](#deployment) |

### What the ruleset requires, and what it cannot

The ruleset does not include the `non_fast_forward` rule. The account has one administrator, and
agents push with the same token. A bypass for that administrator makes the rule apply to nobody, and
a rule that applies to nobody is a control that protects nothing.

`required_status_checks` was added anyway, with a bypass for that same administrator, and the
difference from the paragraph above is worth stating exactly rather than leaving it to look like an
inconsistency.

A force-push is something only the administrator does here, so an administrator bypass empties that
rule completely. A required check is not like that. Three classes of actor are bound by it and none
of them holds the administrator role: a pull request from Dependabot, which this fleet now receives
every month; the `GITHUB_TOKEN` a workflow runs with; and any pull request from outside. For all of
those the rule is absolute — a red check blocks the merge and no bypass exists.

For the administrator's own direct push to `main` the check is advisory, and that is a real
limitation, not a solved problem. What makes it different from a silent hole is that GitHub prints
the bypass on the push itself:

```
remote: Bypassed rule violations for refs/heads/main:
remote: - 2 of 2 required status checks are expected.
```

So every push that skipped the gate says so, in the terminal, at the moment it happens. A
`non_fast_forward` bypass produces no such line, which is the other half of why that rule was left
out and this one was not.

Measured on `ratatoskr-vault` before the fleet-wide change, in this order:

| Configuration | A signed direct push to `main` |
|---|---|
| `deletion` only | accepted |
| `+ required_status_checks`, no bypass | rejected: `GH013 ... 2 of 2 required status checks are expected` |
| `+ bypass for the administrator role` | accepted, with the bypass printed |

The required check names are the names GitHub publishes for the jobs, not the workflow names. A
job that calls a reusable workflow publishes `<calling job> / <called job>`, so the three shared
checks are `fleet / invariants`, `zizmor / audit` and `openspec / specs`. Until the shared checks
moved into the workspace's reusable workflows they were the bare `invariants`, `audit` and `specs`,
and every ruleset was rewritten with the rename.

The ruleset also requires every job of the repository's own `ci.yml`, by the name that job
publishes: `gate` and `deny` in a Rust repository, `gate`, `deny` and `linux/arm64 artifact` in
Platform, `gate`, `deny` and `fuzz` in Extractor, the Android and iOS jobs in Mobile, and `deny`,
`snapshot`, `release-artifact-selftest / artifact` and `molecule` in this workspace. That is what
makes Dependabot's auto-merge safe: GitHub merges when every REQUIRED check passes, so a CI job left
out of the list is a job auto-merge does not wait for.

There is one known gap. DPL-022 gave Extractor and Telegram a `linux/arm64 artifact` job that runs
on every pull request, and neither ruleset requires it yet. `release-artifact / artifact` is
deliberately not required in the three service repositories: it runs only on a push to `main`, so a
pull request never produces it.

Each configured required check is pinned to integration 15368,
the GitHub Actions application, so a check of the same name from another application cannot satisfy
it. A wrong name here does not fail open — it blocks every pull request forever, which is why a
control pull request was opened on `ratatoskr-vault` to confirm that GitHub reported
`mergeStateStatus: CLEAN` against the names as written.

`specs` was added to the rule in all 17 after `openspec.yml` had run once and published the name, and
each ruleset was read back afterwards rather than trusted to the write. It is safe to require for the
reason the three below are not: `openspec.yml` triggers on `push` and `pull_request`, so every pull
request produces it. The pull request that added this paragraph was the control — GitHub reported
`mergeStateStatus: CLEAN` against the four names as written.

`advisories`, `drift` and `release` are deliberately NOT required. None of them runs on `push` or
`pull_request`, so requiring one would block every merge and never be satisfied. The Dependabot
auto-merge job is not required either: it is skipped on every pull request not authored by
Dependabot, and it decides nothing about the tree.

`required_signatures` costs nothing here: every commit in the recent history of these repositories
already verifies, and GitHub signs the commits it makes itself, so Dependabot is unaffected.

The `deletion` rule works. A test confirmed this on a temporary branch: with the rule, the API
refuses the deletion and answers `422 Cannot delete this branch`. Without the rule, the same request
deletes the branch.

## The Rust gate

Fourteen repositories contain Rust code: the thirteen with a root `Cargo.toml`, and this workspace,
whose Rust is under `harness/`. Each runs its own gate in `.github/workflows/ci.yml`; its `DEVELOPMENT.md` is the source of
truth for the exact command list.

`ratatoskr-contracts` runs five commands in its `gate` job:

```bash
cargo fetch --locked
cargo fmt --all -- --check
cargo clippy --workspace --all-targets --locked -- -D warnings
cargo contracts check
cargo test --workspace --locked
```

`ratatoskr-platform` runs six:

```bash
cargo fetch --locked
cargo fmt --all -- --check
cargo clippy --workspace --all-targets --locked -- -D warnings
cargo build --workspace --locked
cargo test --workspace --locked
cargo build --workspace --locked --release
```

The debug build in `ratatoskr-platform` is necessary. `services/edge/tests/boot.rs` starts
`ratatoskr-ingest` and `ratatoskr-scheduler` as child processes. `cargo test` builds the binary of
the package under test only. It does not build the binary of a sibling package. Without the debug
build, three of the four boot tests fail on each clean checkout.

Each Rust workflow has a final step that compares its own `- run:` lines with the command list in the
repository's `DEVELOPMENT.md`. The step fails if the two lists are different. `AGENTS.md` and
`DEVELOPMENT.md` both state that the two lists are one list.

`cargo deny check` is not in either list, because it is not in the `gate` job. Each repository with
Rust runs it in a separate `deny` job — the workspace in `harness/` — and the ruleset requires both. It used to be
the gate's second step, which meant a new RustSec advisory — published with no commit here — stopped
the job before `fmt`, `clippy` or a test ran, so a pull request that also broke a test showed only
the advisory.
RUSTSEC-2026-0285 in `rustls` did exactly that to twelve repositories in September 2026. In its own
job the advisory and the test failure are reported side by side.

### `cargo deny`

`deny.toml` is in each of the thirteen repositories with a root `Cargo.toml`, and in the workspace
`harness/`. Its policy is repository-owned; the files are not required to be byte-identical.

`cargo deny` earns its place. It is the only tool in this project that found real defects. On its
first run against `ratatoskr-platform` it reported five advisories:

| Advisory | Defect |
|---|---|
| RUSTSEC-2026-0049 | A certificate revocation list is not authoritative for its distribution point |
| RUSTSEC-2026-0098 | A name constraint for a URI name is accepted incorrectly |
| RUSTSEC-2026-0099 | A name constraint is accepted for a certificate with a wildcard name |
| RUSTSEC-2026-0104 | A panic is reachable when the code parses a revocation list |
| RUSTSEC-2025-0134 | `rustls-pemfile` is unmaintained, and no safe upgrade exists |

Four advisories were in `rustls-webpki` 0.102.8. `async-nats` 0.42 supplied that version.
`ratatoskr-edge` binds the public listener, and the panic was in its TLS path. The crates deny
`panic`, `unwrap_used` and `expect_used` in their own code for this reason.

The remedy in each advisory does not work here. `cargo update -p rustls-webpki` cannot go from 0.102
to 0.103, because the minor version of a `0.x` crate is the incompatible part. `async-nats` 0.48 and
later need `rustls-webpki` 0.103.10 or later. `async-nats` 0.50 gives `rustls-webpki` 0.103.14, and
it removes `rustls-pemfile` from the graph. No source file needed a change.

`[sources] required-git-spec = "rev"` gives an exit code to a rule that `Cargo.toml` states in
prose: a branch moves, and a tag can be moved, so neither one pins. In `ratatoskr-contracts`,
`[sources] unknown-git = "deny"` is a publication requirement. Cargo refuses to publish a crate that
has a git dependency. Without the rule, that failure first appears at milestone 10.

### The lockfile pins, the manifest states compatibility

A `Cargo.toml` requirement is written without `=`. `Cargo.lock` plus `--locked` on every command is
what pins a version; the manifest says which versions are compatible. An exact `=x.y.z` requirement
duplicates the pin in the one place `cargo update` cannot move it, and that cost was paid:
`ratatoskr-vault` carried `rustls = "=0.23.43"`, so `cargo update -p rustls` could not reach the
release that fixes RUSTSEC-2026-0285 until the manifest was edited by hand. Exact requirements were
removed across the fleet, and every `Cargo.lock` stayed byte-identical, which is the proof that the
edit moved no version. An exact requirement is kept only where a comment on the same or the
preceding line states why exactness is required.

### The advisory check that runs when nothing has changed

`cargo deny check` runs in the `deny` job of `ci.yml`, on `push` and `pull_request`. That trigger
can only answer one question: does this change introduce a problem. It cannot answer the other one,
because the thing that changes is not the tree. RustSec publishes continuously, and a crate is
yanked with no commit here.

The five advisories in the table above are the measurement. They were in the graph for six
milestones. No commit in those six milestones would have turned the gate red, because the gate was
correct about every tree it was shown.

`.github/workflows/advisories.yml` asks the second question on a daily schedule. It is present in
all fourteen repositories with Rust, as a wrapper that carries the schedule and calls
`reusable-advisories.yml` in this workspace. The thirteen with a root `Cargo.toml` carry one
identical wrapper; the workspace's passes `manifest-dir: harness`. The 2026-08-23 gap in GitHub,
Telegram, Knowledge and Vault is closed.

| Choice | Why |
|---|---|
| `advisories` only, not a full `cargo deny check` | `bans`, `licenses` and `sources` are functions of the tree alone. Running them on a timer can only repeat what the gate already said about the commit that produced that tree. `advisories` is the one section whose answer changes with no commit at all |
| Daily | RustSec publishes on no schedule of its own, and a run costs about one minute of a runner that is free on a public repository |
| `cron: "17 6 * * *"`, not on the hour | GitHub queues every `0 * * * *` in the world together and delays them |
| No cache | The job never invokes `rustc`. It reads `Cargo.lock` and the manifests behind it, and nothing else |
| `cancel-in-progress: false` | A scheduled run has nothing newer to yield to. `true` would let a manual dispatch cancel the nightly answer |
| It files an issue as well as failing | A workflow log is deleted after 90 days, and an advisory can outlive that |
| One open issue, commented on | Not one issue per night. The open issues are listed and filtered exactly rather than searched: GitHub's search index is eventually consistent, so a search is how a duplicate check files a duplicate |

Both halves were tested when this control first landed. The passing half ran on `main` in Contracts
and Platform and reported
`advisories ok`, with the reporting step skipped. The failing half ran on a temporary branch whose
check command was replaced by one that fails: the job ended red, the issue was created with the log
in it, and a second run of the same branch added a comment instead of a second issue. The branch and
the issue were then deleted.

GitHub disables a scheduled workflow after 60 days with no commit to the repository, and reports
that by email only. `workflow_dispatch` is on the file so the check can be run by hand, and the drift
check below is what notices that the file has been deleted.

### Clippy lints

Each workspace denies `unsafe_code`, `missing_docs`, `panic`, `unwrap_used` and `expect_used`. These
lints close each explicit panic path. They do not close the most common implicit path, so each
workspace also denies two lints from `clippy::restriction`:

- `indexing_slicing` — `v[i]` and `&s[a..b]` panic when the index is out of bounds.
- `string_slice` — `&s[..n]` panics when `n` is not a UTF-8 character boundary.

`pedantic` does not enable either lint. Both lints are `allow` by default.

Production code in the original Contracts and Platform measurement violated neither lint. Test code
violated both. `clippy.toml`
in `ratatoskr-platform` sets `allow-indexing-slicing-in-tests = true`, beside the
`allow-unwrap-in-tests` and `allow-expect-in-tests` settings that were already there. Clippy has no
equivalent setting for `string_slice`, so three test files have a file-level `#![allow]` with a
reason.

Two sites were changed instead of suppressed. `windows(2)` with two indexes became `is_sorted_by`.
`rfind` with a slice became `rsplit_once`. Both changes were confirmed to be equivalent, and not
only quieter.

### Dependabot

`.github/dependabot.yml` is in all 22 repositories, and each one watches the `github-actions`
ecosystem only. The configuration groups the updates into one pull request each month.

The file was in the first Rust repositories first. It is now in all 22 because each repository pins two
actions across two workflows, and a pin without a maintainer is the thing this file exists to prevent.
An action pin rots, and it rots silently: a reader cannot find a pin whose `# vX.Y.Z` comment no longer
agrees with its SHA. Dependabot corrects the SHA and the comment together.

The `cargo` ecosystem is deliberately absent from version updates in every Rust repository. Each
commits its `Cargo.lock` and runs each command with `--locked`, so a dependency bump is a deliberate
act, and a monthly pull request rewriting the lockfile would be reviewing our own noise. In the
repositories without Rust no language ecosystem is named at all: the commit that brings the first
code brings its own gate and its own lockfile policy, and that commit is where the question belongs.

A security fix is the exception, and it needs no entry in the file. Dependabot security updates are
enabled in the settings of all 22 repositories, and both forms of `dependabot.yml` say so in their
header, so an advisory against a locked dependency opens its own pull request once GitHub's advisory
database carries it. They were disabled until September 2026, and on `ratatoskr-notes` until 2026-10-14. `cargo deny check` finds the same
advisory, but only as a red job that somebody then fixes by hand in every repository:
RUSTSEC-2026-0285 in `rustls` turned twelve repositories red that way.

Each file sets `cooldown: default-days: 7`. A SHA pin defends against a tag being moved under us. It
does nothing about a release that is malicious on the day it is published, because Dependabot would
then offer the attacker's commit with a version comment that looks correct. The cooldown puts a week
between a release and the pull request that proposes it. `zizmor` reports the absence of one as
`dependabot-cooldown`, and that is how the two original files were found to be missing it.

The cost is visible and worth stating: up to 18 grouped pull requests a month, one per repository,
each of them one or two SHA bumps with a green gate behind it, plus a security pull request whenever
an advisory lands.

### A Dependabot pull request merges itself

`allow_auto_merge` is enabled on all 22 repositories, and each carries the identical wrapper
`.github/workflows/dependabot-automerge.yml`, which calls `reusable-dependabot-automerge.yml` in this
workspace. The job runs `gh pr merge --auto --squash` and nothing else, and only on a pull request
whose author is `dependabot[bot]` and whose head is in the same repository — the author, not
`github.actor`, so a person re-running a job on a Dependabot pull request is not read as the bot.
GitHub then merges when every required check passes, which is why the ruleset lists each
repository's CI jobs and not only the three shared checks.

What it removes is the part no reviewer added anything to: a person clicking merge on a green pull
request. In September 2026 that took four rounds, because Dependabot superseded its own pull
requests while they waited.

The limit is stated rather than discovered. A merge made with the workflow's `GITHUB_TOKEN` does not
trigger the `push` workflows on `main` — GitHub suppresses them to prevent recursive runs — so the
merged commit gets no `push` verdict of its own. What was tested is the pull request's head, squashed
onto `main`, and the weekly scheduled run of each `ci.yml` is what re-verifies `main` itself. See
[A `main` nobody pushes to](#a-main-nobody-pushes-to).

## Size limits

How long a function may be, how many arguments it may take, how deep a block may nest, and how long a
file may be. Sixteen repositories carry these in their own linter configuration. The other two,
`ratatoskr-export-agent` in Swift and `ratatoskr-mobile` in Kotlin Multiplatform, have none yet,
because the fleet step below covers only a Rust or Node.js manifest.

Every number below is the worst case the tree already had when it was written, plus zero or a stated
margin. That is the same choice as `shadscan --fail-under` in `ratatoskr-web`: a limit set at the
score a tree already has fails on a regression, and a limit set at an aspiration fails on work that
has not been done yet. Nothing was refactored to make a number fit, and no number was raised to make
a build pass.

### The seven repositories with Rust

`clippy.toml` in each carries the same three thresholds. Only one of the three changes behaviour, and saying
which is the reason the other two are worth writing down at all.

| Limit | Value | Worst case measured | Lint | Already enforced before this? |
|---|---|---|---|---|
| Lines in a function | 100 | 98 — `accept`, `crates/public-api/src/captures.rs` (platform). 83 — `lint_type`, `tools/contractsc/src/lint.rs` (contracts) | `clippy::too_many_lines` | Yes. `pedantic` enables it and `-D warnings` makes it fatal. 100 is clippy's own default, written down so that a toolchain bump raising the default cannot loosen these trees silently |
| Arguments in a signature | 7 | 7 — three functions in platform: `crates/operations/src/lib.rs:258` and `:456`, and `crates/identity/src/relay.rs:48`. 6 in contracts | `clippy::too_many_arguments` | Yes, warn-by-default in `clippy::complexity`. 7 is clippy's default, pinned for the same reason |
| Block nesting depth | 5 | 5 — nine blocks in platform, two in contracts | `clippy::excessive_nesting` | **No.** The lint is warn-by-default, but its threshold defaults to 0 and 0 disables it. The `clippy.toml` line is what turns the lint on |
| Lines in a tracked `.rs` file | 850 | 821 — `crates/safe-fetch/src/lib.rs` (extractor). 817 — `tools/contractsc/src/compat.rs` (contracts) | none; a step in the `gate` job | **No.** Clippy has no file-length lint |

Two properties of `too_many_lines` were measured rather than assumed, because both change what a
number means. It does not count blank lines or comment-only lines: a function of five statements,
five blank lines and five comments is silent at a threshold of 10. And clippy fires only when the
count EXCEEDS the threshold: a ten-line body is silent at 10 and an eleven-line body reports
`(11/10)`. So a seven-argument function at a threshold of 7 is silent, and the eighth argument is the
failure.

The worst cases were read out of the diagnostics themselves, which print the count as `(98/10)`,
after lowering each threshold in `clippy.toml`:

```bash
cargo clippy --workspace --all-targets --locked --message-format short \
  -- -W clippy::too_many_lines -W clippy::excessive_nesting
```

The extra `-W` on the command line is not decoration. It changes the invocation hash, which is what
forces clippy to re-run after a `clippy.toml` edit. Without it a run can print `Finished` and no
diagnostics, and the reading is of nothing.

The file-length limit is one line in each `gate` job rather than a script:

```bash
git ls-files -z "*.rs" | xargs -0 -r wc -l | awk '$2 != "total" && $1 > 850 { print; bad = 1 } END { exit bad }'
```

`*.rs` only, which is why it needs no exclusion list. `Cargo.lock` at 3920 lines,
`openapi/openapi.json` at 1261 and `schema.sql` at 1250 are not source, and an exclusion list would
be a second source of truth that goes stale in silence. The limit exists because the per-function
thresholds do not imply it, and this is not theoretical here: `crates/operations/src/lib.rs` is 716
lines across fourteen top-level functions with a longest of 77, so it passes every clippy threshold
in the repository and is still the largest module in the fleet.

The escape is `#[expect(clippy::too_many_lines, reason = "...")]` at the site, and never a raised
number — a raised number applies to code nobody has written yet. `expect` and not `allow`: `expect`
reports `unfulfilled_lint_expectations` once the item drops back under the limit, so the exemption
deletes itself instead of outliving its reason. The `allow-unwrap-in-tests` family covers none of
these three lints and `--all-targets` measures test bodies, so a table-driven test that outgrows a
limit takes the same attribute at the same site.

`ratatoskr-contracts` carries platform's numbers and not its own tighter ones; 83 lines and 6
arguments would both fit it today. One number per limit across the fleet is cheaper to read than two
numbers and a footnote explaining the difference, and `clippy.toml` records the tighter values it
could take.

One function was left alone deliberately, and it is the one with two lines of headroom. `accept` in
`crates/public-api/src/captures.rs` is 98 lines because it runs six sequential fallible steps in one
transaction, each with an explicit early-return arm, because that workspace denies `unwrap`, `expect`
and `panic!`. Splitting it would spread one transaction across several functions. When the limit
eventually fires there, read the function before shortening it.

### `ratatoskr-web`

`eslint.config.js` carries four rules, all at severity `error`.

| Limit | Value | Worst case measured | Rule |
|---|---|---|---|
| Lines in a file | 200 | 184 — `src/components/theme-provider.tsx` | `max-lines` |
| Lines in a function | 120 | 115 — `ThemeProvider`, in the same file | `max-lines-per-function` |
| Cyclomatic complexity | 8 | 7 — the keydown handler, in the same file | `complexity` |
| Parameters | 2 | 2 — `componentDidCatch`, `src/app/error-boundary.tsx`, a signature React defines and this repository cannot change | `max-params` |

`skipBlankLines` and `skipComments` are set for the two line counts. The configuration and the
components here explain why a value is what it is, and a limit that counted prose would tax the
practice that makes the tree readable.

`error` and not `warn`, and that is the difference between a gate and the appearance of one. CI runs
`npm run lint`, which is a bare `eslint .` with no `--max-warnings`. Measured:
`npx eslint . --rule '{"max-lines-per-function":["warn",1]}'` prints 85 warnings and exits 0, and the
same rule at `error` exits 1. A size rule at `warn` would report every finding and never fail a
build, which is worse than no rule.

ESLint's own defaults were not used, and neither one would have worked. `max-lines` defaults to 300,
which nothing in this tree could reach. `max-lines-per-function` defaults to 50, which fails the tree
today on `ThemeProvider`.

The three generator-owned directories — `src/components/ui`, `src/components/canvasui` and
`src/components/aicss` — are exempt from all four, in the same block that already exempts them from
`react-refresh/only-export-components` and `no-empty`. Canvas UI's `Ripple.tsx` is 550 code lines and
its `createRipple` is 317, so leaving the rules on would fail the build on five findings in files
that the next `npm run ui:add:aicss` rewrites. A size finding there also cannot be answered with a
one-line edit the way `no-empty` can: the answer is a refactor, and the generator undoes it. The
alternative is setting the standard for hand-written code at the shape of a generated WebGL harness.

### A repository with no Rust or Node.js manifest

Such a repository has nothing for this configuration to govern. What keeps that from being a hole is one
step of [the fleet gate](#the-fleet-gate), which runs the same in all 22 repositories and sits beside
the step that already asserts a manifest arrives with its `ci.yml`:

- a tracked `Cargo.toml` requires a tracked `clippy.toml`
- a tracked `package.json` requires a tracked `eslint.config.*`

The step asserts that the file exists. It cannot read the numbers inside it and does not try — the
pull request that adds the file is where the numbers are read. That is the ceiling of this control,
and it is stated in the step itself.

Six of the nine expect Rust and one expects TypeScript, so the assertion covers seven of them. The gap
is `ratatoskr-export-agent`, whose first code is Swift, and `ratatoskr-mobile`, whose first code is
Kotlin and Swift. The fleet has chosen no linter for either language, and choosing `swiftlint` or
`detekt` for a repository that has not started is the configuration-for-an-unstarted-milestone that
`ratatoskr-platform`'s own rules refuse. The `DEVELOPMENT.md` in both of those repositories records
the gap, and the scaffold pull request there names the tool and adds the assertion.

Measured: the step exits 0 in all 18 repositories as they stand. A scratch repository holding a
`Cargo.toml` and a `package.json` and neither lint file exits 1 and prints both errors. Adding an
untracked `clippy.toml` to it still exits 1, which is the case the word "tracked" is there for.

## The fleet gate

Each repository runs `.github/workflows/fleet.yml`, and the file is identical in all 22. It is a
wrapper: it holds the triggers, the concurrency group and the permissions, and its one job calls
`.github/workflows/reusable-fleet.yml` in this workspace at a pinned 40-hex commit. The steps below
live in that reusable file and nowhere else. The job installs nothing and uses one action, so it has
no supply-chain surface beyond the checkout and it cannot fail for a reason that has nothing to do
with the tree.

### Why the checks live in the workspace

The first design put the whole file in every repository, self-contained, so that no repository's CI
depended on another. The owner chose the reusable form instead, explicitly, and the trade is worth
stating in both directions.

What it buys: a change to a check lands once, in this workspace, and not as the same edit in 18
repositories — five shared workflows, `fleet`, `zizmor`, `openspec`, `advisories` and the Dependabot
auto-merge, each with one copy. What it costs: GitHub resolves the pinned reference at run time, so a
repository's shared checks now depend on `po4yka/ratatoskr-workspace` being reachable on GitHub. The
product build still does not depend on the workspace, which is what invariant 5 is about, and the
job itself still installs nothing.

The pin is a full commit SHA, like every action pin in the fleet. `sha_pinning_required` does not
apply to a reusable workflow reference, so the drift check is what holds the wrappers to it.
Dependabot does not raise these SHAs either: it proposes a new release tag, and the workspace commits
carry none. A rolled-out change to a check is therefore two steps — the change merges in the
workspace, then every wrapper's SHA is raised with `ws fleet repin` (`DEVELOPMENT.md`, "Rolling out
a change to a reusable workflow"), one commit per repository — and the drift check fails for as long
as the second step is outstanding.

Eight steps, and each one fails only when something is really wrong:

| Step | The failure it catches |
|---|---|
| The files every repository in the fleet must have | A required document is no longer tracked. `SECURITY.md` and `AGENTS.md` would go unnoticed longest, because nothing builds from them |
| The pre-commit hook is present and executable | A hook that lost its executable bit is silently inert, and git records the mode |
| No CRLF in a tracked text file | A blob written past the `.gitattributes` filter, which is what a commit through the web editor or the contents API does |
| No credential in a tracked file | A password in a URL, or a private key, anywhere in the tree |
| Every workflow pins each third-party action to a commit SHA | A moving ref in a workflow that `push` and `pull_request` never trigger, or a nested `uses:` in a composite action |
| Code cannot land without a gate | A manifest arrives and no `ci.yml` arrives with it, or a `ci.yml` that never runs a test |
| Code cannot land without its size limits | A `Cargo.toml` with no `clippy.toml`, or a `package.json` with no `eslint.config.*` |
| Tests read an injected clock, never the wall clock | A test that combines the real "now" with a fixed date, and passes until a calendar day. See below |

The gate step deserves its name. It is not a second gate: it asserts that a gate exists. An earlier
draft tried to BE the gate, by running the Rust commands itself. That draft knew only `Cargo.toml`, so
it was permanently green in the three repositories whose first code is Kotlin, TypeScript and Swift —
green on exactly the commit it existed to catch. The version that shipped fails closed for every
language in the fleet.

There is one thing this job cannot do by construction. It runs inside one repository and can see
only that repository, so it can assert that a file EXISTS and never that it is the same file as the
one in the other 17. [The drift check](#the-drift-check) is the answer to that, and it is the
only job in the project that reads more than one repository.

### Tests never read the wall clock

A fixture date plus the real "now" is a test that is green until a calendar day and red on every run
after it. That happened: `ratatoskr-mobile` fixed a checkpoint expiry at 2026-09-01 in
`ResumableUploadCoordinatorTest` and let the coordinator default to `Clock.System`, and four tests
went red on that date on Android and iOS with no commit. The fix injected the clock and removed the
production default, so every production call site passes one explicitly.

The step reads every tracked test file, found by path, for the wall-clock reads of the fleet's
languages: `Clock.System`, `SystemTime::now`, `Utc::now` and `Local::now`, the `time` and `jiff`
equivalents, `Date.now(`, `new Date()`, `System.currentTimeMillis`, the `java.time` `.now(` family,
and Swift's `Date()`. Monotonic time is not a calendar and is allowed: Rust `Instant::now()` is
written with `::` and does not match. A line that genuinely needs real time, such as a deadline on a
child process, carries a same-line `wall-clock:` comment giving the reason, and the pull request is
where that reason is read. Every hit across the fleet was either given an injected clock or that
comment before the step was turned on.

The ceiling is stated in the step itself. Test files are found by path, so a Rust `#[cfg(test)]`
module inside `src/` is not read.

### Why the credential and key checks are not redundant

GitHub secret scanning is enabled on all twenty-two repositories, and it has a pattern for a PostgreSQL
connection string that carries credentials and a pattern for an RSA private key. Both are classified as
GENERIC rather than provider patterns, and generic-pattern scanning is a separate setting.

On these repositories that setting reads `disabled`, and a `PATCH` that tries to enable it answers 200
and leaves it disabled. Neither shape is scanned here, so these two steps are the only thing that looks
for them. The pre-commit hook applies the same rule to staged lines; the workflow applies it to the
whole tree, which is the version that matters, because `git commit --no-verify` skips the hook.

### What the gate does not do, and why

It does not lint prose. Every candidate was measured across all sixteen repositories before this file
was written, and the next section records each result. Two of those measurements were made for this
gate and are the clearest of the set:

| Candidate | Findings | Real defects |
|---|---|---|
| A check on backticked paths that look like files | 156 | 0 |
| A check that each `> Status:` uses the vocabulary `docs/README.md` defines | 16 | 0 |

The documents legitimately name files that were planned and absent when that measurement was made (`workspace.toml`), files
that live in another repository (`ratatoskr-workspace/docs/DEPLOYMENT_TARGET.md`), a file deleted on
purpose with a note saying when to restore it (`.cargo/config.toml`), and a template placeholder
(`NNNN-short-title.md`). Each of the 156 is one of those. The `Status:` result has the same shape: all
sixteen are the `ARCHITECTURE.md` header, which is a deliberate prose sentence rather than a vocabulary
word, in every repository.

A repository still gains its own `ci.yml` when it gains code. The fleet gate does not replace it, and
the step named above fails until it arrives.

## The workflow gate

Each repository runs `.github/workflows/zizmor.yml`, an identical wrapper that calls
`reusable-zizmor.yml` in this workspace at a pinned commit, the same shape as the fleet gate. It runs
[`zizmor`](https://github.com/zizmorcore/zizmor) over that repository's own workflow and Dependabot
files, through `zizmorcore/zizmor-action` pinned to a commit SHA, with the `zizmor` version pinned to
`1.29.0`.

A workflow is the one file in these repositories that runs with a token, and until this gate arrived
nothing read one as code. The fleet gate greps for an unpinned `uses:`, which tests one condition
rather than reading the file.

### Why it is a separate file from the fleet gate

The fleet gate installs nothing and uses one action, so it cannot fail for a reason that has nothing
to do with the tree. That property is the reason it exists in the form it does, and a `zizmor` step
inside it would end it: `zizmor` pulls a container image and queries the GitHub API. Two files means
the check name says which of the two failed, and a network fault never masks a missing document.

### The configuration, and the measurement behind each choice

| Input | Value | Why |
|---|---|---|
| `persona` | `pedantic` | Not the default. Against a fixture carrying ten known-bad patterns, the `regular` persona reported five and `pedantic` reported ten |
| `min-severity` | `low` | Drops the informational tier. Across these 16 repositories that tier is one audit, `anonymous-definition`: 34 findings, 0 defects. The trade is that a future finding arriving at informational severity is dropped unseen |
| `advanced-security` | `false` | This is what makes it a gate. See below |
| `annotations` | `true` | Findings appear on the diff. The action refuses this together with `advanced-security: true` |
| `version` | `1.33.1` | Pinned, like `rust-toolchain.toml` and `Cargo.lock`. Dependabot moves the action's SHA and does not move this input, so a `zizmor` release cannot turn 18 repositories red overnight |

Release 1.33 reports two audits on each call of a reusable workflow of this workspace:
`stale-action-refs`, because the pinned commit has no tag, and `ref-version-mismatch`, because `main`
moves past the pin. Both are true of every pin the fleet can have, since this repository publishes no
tags, and `drift.yml` is the check that says when such a pin is old. Those lines carry an ignore for
the two audits. Every third-party action stays under both.

The two audits that `pedantic` adds and `regular` does not report at all are the two that matter
here. `excessive-permissions` is the `permissions: write-all` that `SECURITY.md` forbids.
`unpinned-images` is this fleet's SHA-pinning rule applied to a container image instead of an action.

`advanced-security: false` deserves its own line, because the default is `true` and the default is not
a gate. With `advanced-security: true` the action uploads SARIF to the security tab and **does not fail
on findings** — GitHub's model is that a code-scanning workflow fails only on internal errors, and
blocking a merge is then a ruleset to configure and keep configured. With it off, `zizmor`'s own exit
status is the answer, which is the shape every other check in this fleet already has.

Online audits are on, which is the action's default. They are what makes `impostor-commit` work: it
asks GitHub whether the forty hex characters in a `uses:` line are a commit in the repository they
name. A grep cannot tell a real object name from a plausible one, and this fleet's first
`ratatoskr-contracts` run failed on a SHA that did not exist.

### What it catches

A fixture carrying ten known-bad workflow patterns was written and audited under both personas.

| Pattern in the fixture | `regular` | `pedantic`, `min-severity: low` |
|---|---|---|
| `pull_request_target` trigger | reported | reported |
| `uses:` on a moving tag | reported | reported |
| A `uses:` SHA that is not a commit in that repository | reported | reported |
| `${{ github.event.issue.title }}` in a `run:` block | reported | reported |
| A checkout that keeps its credential | reported | reported |
| `permissions: write-all` | **not reported** | reported |
| An unpinned service container image | **not reported** | reported |
| A `uses:` SHA that is not a released tag | not reported | reported |
| `${{ secrets.GITHUB_TOKEN }}` in a `run:` block | not reported | reported |
| A job with no concurrency limit | not reported | reported |

Each of the ten findings maps to one distinct planted pattern; the mapping was checked line by line.

### What the workflow gate does not see

`unpinned-images` reads a `services.<id>.image` key, a `jobs.<id>.container.image` key and a
`uses: docker://` step. It does not read a shell command, and it does not read a `Dockerfile`. Two
images in `ratatoskr-platform` are therefore outside it and stay on a tag:

- `nats:2-alpine`, started with `docker run` inside a `run:` block, because a service container cannot
  be given the `--jetstream` argument the tests need;
- `rust:1.97.0-slim-bookworm` and `debian:12-slim` in the committed `Dockerfile`, where the second is
  pinned to the target's glibc by tag on purpose.

This is recorded rather than fixed. A pin that no gate reads is a pin that rots, which is the failure
this fleet already documents for action pins, so adding one here would buy less than it looks.

## The spec gate

Each repository runs `.github/workflows/openspec.yml`, an identical wrapper that calls
`reusable-openspec.yml` in this workspace at a pinned commit, the same shape as the fleet gate. It
checks the OpenSpec artifacts: the specs that say what the system does, and the changes in motion
against them. `docs/adr/0008-openspec-and-test-first.md` records why the fleet plans this way.

Where the artifacts live: `ratatoskr-workspace` is the store, under the id `ratatoskr-workspace`, and
holds behaviour more than one repository can see. Each of the other twenty-one has its own `openspec/`
root and references the store by name. `openspec/specs/` started empty in the first seventeen and grows
one change at a time. `ratatoskr-channel-digests` joined with one spec already in it; the nine documents each repository already had were deliberately NOT converted, for
the reason the ADR gives.

Two commands, and the second is the one that earns the file:

| Command | The failure it catches |
|---|---|
| `openspec validate --all --strict --json`, filtered | A malformed proposal, spec or task list. `--strict` makes a warning fatal except the one for a requirement over 500 characters, and a change carrying no spec delta fails unless its `.openspec.yaml` declares `skip_specs: true` |
| `openspec validate --archived` | A change archived with a task still unticked. Archiving is what folds a delta into the specs, so this is a spec claiming behaviour that nothing proved |

Both halves of the second one were measured, on a change whose task list is the pair this fleet
requires — `1.1 Add a failing test ...`, `1.2 Make it pass`. With `1.2` unticked the command reports
`1 incomplete task (1/2 completed)` and exits 1. With it ticked the same change passes and the
command exits 0. That is the whole of what CI can say about test-first, and it is worth more than it
looks: the pair shape means an unticked second task is an implementation that was never written, and
an unticked first task is a test that was never run.

### Why it runs in the nine repositories that have no specs yet

Because it answers correctly there, which was measured rather than assumed. Against an OpenSpec root
with no specs and no changes, `openspec validate --all --strict --json` reports an empty item list,
which the filter accepts, and `openspec validate --archived` prints `No archived changes found` and exits 0. One
identical file therefore works everywhere, and a repository is gated from the commit that writes its
first spec rather than from a later commit that remembers to add the workflow.

### Why it is a separate file from the fleet gate

The same reason `zizmor.yml` is separate, and it is the reason `fleet.yml` exists in the form it
does: `fleet.yml` installs nothing, so it cannot fail for a reason that has nothing to do with the
tree. `openspec` is an npm package and needs Node. Two files means the check name says which of the
two failed, and a network fault reddens `openspec / specs` and never `fleet / invariants`.

### The version is pinned, and here that is load-bearing

`@fission-ai/openspec@2.4.2`, pinned in the workflow the way `zizmor` is pinned to `1.33.1`.
Dependabot moves an action SHA and does not move this input. Stores — the mechanism the fleet plans
with — are a beta feature whose flags, file formats and JSON keys may change between releases, so an
unpinned CLI could change the meaning of the gate without a commit here. Raising it is one commit to
`reusable-openspec.yml` here and a wrapper SHA raised by `ws fleet repin` in each repository, and
the drift check fails until every wrapper carries it.

The step from 1.10 to 2.4 brought one rule change. A requirement over 500 characters was information
in 1.10 and is a warning now, so `--strict` alone failed 17 of the 22 repositories on 2026-12-23, and
the CLI has no setting for one rule. The gate therefore reads the JSON report, passes that one finding
as before, and fails on every other warning and error. The same run found 18 specs whose Purpose was
still the archive placeholder and ten deltas with text that an archive would have dropped; those were
corrected, not filtered.

### What it does not do

It reads the artifacts, not the code. Nothing here asserts that a spec is true of the implementation,
that a scenario has a test, or that the test was written first. The last of those is not a gap that
better tooling closes — see the rejected table below.

`openspec/config.yaml` is the other half of this control and is not a check at all. Its `rules` and
`operations.apply.guidance` state the test-first task shape, and OpenSpec injects them into every
planning and implementation request. That is a rule an agent is given at the moment it plans, rather
than one it could have read. It is advisory by construction: no exit code stands behind it.

### Measured before it was turned on

`openspec init` generated nineteen files per repository at the first rollout, all of them markdown.
OpenSpec 2 generates skills only: seven under `.agents/skills/openspec*/`, one symlink to each under
`.claude/skills/`, and `.agents/skills/.openspec-target`.

That made one measurement necessary before anything was committed, and it is the lesson [the gate
matched itself](#the-gate-matched-itself-and-the-local-test-could-not-see-it) already paid for once:
a gate that scans the repository must be tested against a tree that already contains the new files.
`fleet.yml`'s CRLF step, credential step and private-key step were run against a tree carrying all
nineteen. All three passed, and no file in the set holds a base64 run long enough for the private-key
body test to consider it.

`openspec store setup` was measured too, and rejected in favour of two smaller steps. It works on a
non-empty Git repository, but it makes its own commit, with the subject
`Initialize OpenSpec store <id>` — not a Conventional Commits subject, and not one this fleet would
have written. `.openspec-store/store.yaml` is three lines; writing it by hand and running
`openspec store register . --id ratatoskr-workspace` produces the same result and commits nothing.

### The one suppression, and why it is not a raised threshold

`zizmor --persona pedantic --min-severity low` reports one finding on this file: `adhoc-packages`,
low severity, on the `npm install --global` line. The workflow gate runs at exactly that severity, so
the finding would turn all seventeen repositories red, and it was found by running zizmor over the
new file before it was committed rather than by a first red run.

The audit asks for a lockfile. There is no way to have one here: a lockfile needs a `package.json`,
and a tracked `package.json` makes `fleet.yml` demand an `eslint.config.*` in nine repositories
that have no code to lint. The property the audit protects is that what executes is a known version,
and `@fission-ai/openspec@2.4.2` is exactly that — the same pin, in the same form, as
`version: 1.33.1` in `zizmor.yml`.

So the line carries `# zizmor: ignore[adhoc-packages]` with the reason written beside it, in the same
spirit as `#[expect(clippy::too_many_lines, reason = "...")]` at a site rather than a raised number in
`clippy.toml`. A raised threshold would apply to findings nobody has seen yet; this applies to one
line. With it in place, zizmor reports nothing across every workflow in every class of repository in
the fleet.

### The known limit, and it is the same shape as the hooks

Registering a store is per-machine state. It lives in `~/.local/share/openspec`, not in any
repository, so a fresh clone, a second machine and a CI checkout each know nothing about it — exactly
like `git config core.hooksPath .githooks`. A clone that has not registered resolves `references:` to
nothing, and `openspec doctor` reports it with a pasteable fix. `DEVELOPMENT.md` in every repository
carries the two commands.

## The Rust skill catalogue

Sixteen of the twenty-two repositories hold Rust. Fifteen have a root `Cargo.toml`: Channel Digests,
ChatGPT, Claude, Contracts, Extractor, GitHub, Instagram, Knowledge, Notes, Platform, Sites,
Telegram, Threads, Vault and X. The workspace keeps its `ws` CLI under `harness/`. Each of the sixteen
carries eighteen skills under `.agents/skills/`, with `.claude/skills/` symlinked to them so Claude
Code and Codex read one copy rather than two.

The six that do not carry it are the six whose first code is another language: `ratatoskr-web`,
`ratatoskr-browser-extension`, `ratatoskr-obsidian-plugin` and `ratatoskr-site-sdk` in TypeScript,
`ratatoskr-export-agent` in Swift, and `ratatoskr-mobile` in Kotlin Multiplatform and Swift. No Rust
in this fleet crosses a language boundary — there is no UniFFI, no JNI and no Swift C ABI anywhere
in it — which is why the FFI half of the catalogue is absent from all twenty-two.

### Where they come from, and what a clone has to do

`po4yka/rust-skills`, BSD-3-Clause, vendored at commit `cb652d08` with `npx skills add`, and updated
to release `v0.2.0` (commit `9f4a3a4`) with `npx skills update`. That is the same CLI and the same layout `ratatoskr-web` already uses for its ten design skills, which is why no
second mechanism was introduced for this.

A clone does nothing. This is the one control in this document that needs no per-machine step: the
files are tracked, so a fresh checkout has them, and nothing can be silently missing for whoever did
not run a command. `git config core.hooksPath .githooks` and `openspec store register` are both the
other shape, and both are recorded here as limits.

### Eighteen of forty-four, and the rule that chose them

A skill is vendored when this fleet's own stack names the thing it covers, or when it governs how any
Rust change is written, tested or reviewed. Each stack line was read from that repository's
`DEVELOPMENT.md` and `openspec/config.yaml` rather than assumed.

| Group | Vendored |
|---|---|
| Language and discipline | `rust-discipline`, `rust-code-style`, `rust-crate-architecture`, `rust-lints`, `rust-compiler-errors`, `rust-borrow-semantics`, `rust-pattern-semantics` |
| Build and supply chain | `cargo-workflows`, `rust-security`, `rust-serde` |
| Correctness and testing | `rust-tdd`, `rust-test-tools`, `rust-panic-safety` |
| Runtime | `rust-async-internals`, `rust-networking`, `rust-database`, `rust-observability` |
| Interface | `rust-cli` |

Two of them earn their place twice over. `rust-lints` owns `clippy.toml`, `workspace.lints` and
`deny.toml`, and `clippy.toml` is where this fleet's size limits live. `rust-tdd` is the Rust form of
the task pair that every `openspec/config.yaml` in the fleet requires.

### The twenty-six that were left out

| Left out | Reason |
|---|---|
| `rust-jni`, `rust-swift-ffi`, `uniffi-boundary`, `uniffi-packaging-versioning`, `ffi-error-progress-cancel`, `rust-android-build`, `rust-ios-build`, `rust-native-linking` | No Rust here crosses a language boundary. `ratatoskr-mobile` is Kotlin Multiplatform and Swift and `ratatoskr-export-agent` is Swift; neither plans a Rust core, and nothing links a native library |
| `rust-crate-release` | Nothing here publishes to crates.io, and its subject is SemVer bumps and deprecation, which the Development status forbids while it holds |
| `rust-wasm`, `rust-embedded-no-std` | No repository targets WebAssembly or bare metal |
| `rust-performance`, `rust-hot-path`, `rust-copy-on-write` | No profile has named a hot spot, because there is nothing to profile yet. This is the configuration-for-an-unstarted-milestone that this project refuses elsewhere. Add them to a repository the day a measurement asks for them |
| `rust-unsafe`, `memory-model`, `rust-sanitizers-miri`, `rust-send-sync`, `rust-pin-projection`, `rust-variance`, `rust-type-erasure`, `rust-callback-bounds`, `rust-iterator-impl`, `rust-macros`, `rust-event-loop-state` | Advanced language material with no site in this fleet. Add one to a repository the day it writes its first `unsafe` block, hand-written `Iterator`, proc macro or `Pin` projection |
| `rust-debugging` | Half of it is Android tombstones and `addr2line` symbolication, and this fleet deploys one Linux server. The host-first reproduction half overlaps `rust-tdd` |

Adding one later is a one-line command and a fourteen-repository commit, the same shape as raising a
pinned version.

### One skill contradicts a binding rule, and the rule wins

`rust-database` carries a section on deploying migrations in expand-migrate-contract phases, with
`sqlx migrate run` in it. The Development status in every `AGENTS.md` says there are no migrations at
all while it holds: a schema change edits the schema definition in place. That is not a defect in the
skill, which is written for production Rust in general, but an agent that reads it and follows it
writes what the owner has forbidden. The section `Rust skills` in
the `AGENTS.md` of each of the sixteen names the conflict and resolves it.

That is the only conflict found. Every other vendored skill was read against the Development status
and against this document, and none of the others contradicts either.

### What the lockfile pins, and what it does not

`skills-lock.json` records the source repository, the path of each `SKILL.md` and a content hash. It
does NOT record a commit, so `npx skills update` fetches whatever the catalogue's default branch
holds at that moment. The pin here is the tracked bytes themselves: an update arrives as a diff in a
pull request, and the drift check fails for as long as the fourteen disagree. That is weaker than the
`@1.10.0` on the OpenSpec CLI and stronger than nothing, and it is stated rather than implied.

### Measured before it was committed

The rule this project applies to a gate that scans the repository is that the gate is tested against
a tree that already contains what is being added. These were run against the thirteen trees with the
skills in them, not against the trees from before:

| What | Result |
|---|---|
| The credential-URL pattern in `fleet.yml` | 0 matches across the eighteen vendored skills, and 0 across all forty-four |
| The private-key test in `fleet.yml` | 0 files carry a PEM header |
| `No CRLF in a tracked text file` | 0 |
| `Code cannot land without a gate`, and `...without its size limits` | Unchanged. No skill adds a root manifest, and the CLI is never a dependency: nothing installs it in CI |

Every step of `fleet.yml` was then run against each of the thirteen trees, and all thirteen pass.

The vendored bytes are identical in all thirteen, checked before the first push by comparing staged
blob names and modes rather than text: 67 vendored paths in each repository — 48 files, 18 symlinks
and `skills-lock.json` — and one distinct tree across the thirteen.

The update to `v0.2.0` was checked the same way before its push: 94 vendored paths in each
repository — 75 files, 18 symlinks and `skills-lock.json` — and one distinct tree across the
thirteen. The credential, private-key and CR scans above were run again on the thirteen updated
trees and on all forty-four skills, and each gives 0.

The update to `v0.7.0` ran `npx skills@1.11.0 update -p -y --source po4yka/rust-skills` in each
of the sixteen repositories. It removes no skill and adds 36 reference files: 130 vendored paths in
each repository — 111 files, 18 symlinks and `skills-lock.json`. The CLI writes the lockfile as
`version: 2`, with a `commit` field per entry and its hashes computed again, the
`plannotator/effective-html` entries of the workspace included. The skill files were compared with
the `v0.7.0` tag before the push, and they are identical.

`ratatoskr-channel-digests` received the same bytes on 2026-09-25, copied from
`ratatoskr-platform`: its 93 vendored paths and `skills-lock.json` have the blob names and modes
that platform has, and every step of `fleet.yml` passes on its tree.

## The drift check

A handful of files are the same file in every repository, and until this check nothing noticed when
they stopped being the same file. The four wrappers `fleet.yml`, `zizmor.yml`, `openspec.yml` and
`dependabot-automerge.yml`, `.githooks/pre-commit`, `CLAUDE.md` and the three assistant guard files are
byte-identical in all 22.
`.github/dependabot.yml` has two intended forms, one for a repository with Rust in it and one for a
repository without Rust.

They are identical because they were copied there, not because anything keeps them so. The next fix
lands in whichever repository its author happened to be working in, and the other 17 keep the
defect with every gate green.

`ratatoskr-workspace/.github/workflows/drift.yml` runs weekly, on demand, and on every push to
`main` that changes a `reusable-*.yml` — the one commit that creates drift on purpose, so the
rollout it owes is reported the same day. It compares git blob names rather than text, so the
comparison is exactly git's own notion of identity, and the same tree read carries the file mode —
which is how a `pre-commit` that has lost its executable bit is caught in the same pass. One
`git/trees?recursive=1` call per repository, one `git/blobs` call per workflow file (about 140) to
find every reference to a workspace reusable workflow, and one `contents` call per distinct pinned
revision, to read the called file's blob at the pinned commit. The pin comparison is the block
between `# BEGIN drift-pins` and `# END drift-pins`, and
`harness/crates/workspace-core/tests/drift_pins.rs` runs it against synthetic inputs.

| Assertion | The failure it catches |
|---|---|
| `fleet.yml`, `zizmor.yml`, `openspec.yml`, `dependabot-automerge.yml`, `.githooks/pre-commit`, `CLAUDE.md`, `.claude/settings.json`, `.codex/rules/git-safety.rules` and `opencode.json` are one blob across the fleet | A fix applied in one repository and not the others, including a wrapper whose pin was raised in one repository only |
| Every reference to a workspace reusable workflow, in every repository's workflow files — the five wrappers and the `ci.yml` callers of `reusable-release-artifact.yml` — is, at the pinned commit, the same blob as on this workspace's `main`, and the workspace's wrappers pin all five shared checks | A check fixed in the workspace and rolled out nowhere, and a release-artifact caller left on an old revision, which the wrapper-only version of this check could not see: five did so from October to December 2026. The comparison is by the called file's blob, so a workspace commit that leaves the checks alone needs no re-pin. Each finding names `./ws fleet repin`, which makes the fix |
| Every discovered `ratatoskr-*` repository except this workspace is declared in `workspace.toml` | A repository in the fleet with no pinned commit and no place in the snapshot. `ratatoskr-channel-digests` was outside the manifest for a month and nothing said so |
| The 31 files `openspec init` generates are one blob each, and the SET of their paths is the same everywhere | A partial `openspec update`: the CLI raised in the repository its author was in, forgotten in the other seventeen. A release that adds a seventh command arrives as a missing path rather than a changed one |
| `openspec/config.yaml` is PRESENT in every repository | The planning root deleted from one. Sameness is not asserted: `context:` names one repository's role, stack and tests |
| The 129 vendored skill paths are one blob each, and the SET of them is the same, across the 14 repositories whose stack is Rust | A skill edited in place in one repository; a skill added to one and forgotten in the other thirteen; a partial `npx skills update` |
| The `po4yka/rust-skills` entries of `skills-lock.json`, digested with sorted keys, are one value across those same 14. Other entries and other `.agents/skills/` directories are not compared | A lockfile raised in one repository without the files it locks, or the reverse |
| At least 14 repositories carry `.agents/skills/rust-tdd/SKILL.md`, and at least 129 vendored paths exist | The catalogue deleted from one repository, and an update that drops a skill from every repository at once |
| Every repository with a tracked `Cargo.toml`, at the root or below it, carries the catalogue | Rust arriving in a repository that never received the skills. It is the late half of the answer, and it is the only half that is checkable: nothing in a tree of documents says which language the first commit will be in |
| Each of them is present in every repository | A deletion, in a repository where `fleet.yml` itself was the thing deleted |
| `.githooks/pre-commit` has mode `100755` everywhere | A hook that is committed but inert |
| `dependabot.yml` is one blob within each of its two classes. A `Cargo.toml` at any depth puts a repository in the Rust class | The two forms drifting into three |
| The `advisories.yml` wrapper is present in every repository with Rust, and one blob across those with a root `Cargo.toml` | A deletion that no `push` trigger can see, because the file has no `push` trigger |
| `ci.yml` is PRESENT in every repository with Rust | A gate deleted from a repository that already had one |

The 2026-08-23 inventory found the drift that the Dependabot and advisory assertions are designed to
expose. GitHub, Telegram, Knowledge and Vault had Rust but used the non-Rust `dependabot.yml` form and
had no `advisories.yml`. All four now have the Rust form and `advisories.yml`.

`ci.yml` is checked for presence and deliberately not for sameness. The gates are legitimately
different: `ratatoskr-platform` runs a PostgreSQL service, a NATS container and a native arm64 job,
`ratatoskr-contracts` has none of those to run, and `ratatoskr-web` runs npm and no Rust at all. The
first version of this check required them to be identical and reported the difference as drift on its
first local run, which is how the distinction was found before it reached CI.

The presence assertion reaches the Rust repositories only, and `ratatoskr-web` is therefore outside
it: a `ci.yml` deleted there would pass this check. `fleet.yml` catches the same deletion from the
other side — it fails on a manifest with no gate — so the hole is covered, but by a different file
and only while `package.json` is still tracked. Widening the assertion to every repository with a
manifest is the fix, and it is not made here.

The repository list is discovered, not written down. A new repository that joins the fleet
without the shared files is the same drift, and a fixed list would report that as healthy by never
looking. The job also fails if fewer than 18 are discovered, which is what a repository disappearing
looks like.

It runs with the repository-scoped `GITHUB_TOKEN` and no other credential. That token can read
another repository's public data, which is all this job needs; that was the one thing about the
design that could only be confirmed by running it, and the first run reported `fleet: 16
repositories` and `collected 71 tracked paths`.

Verified against the real fleet before it shipped, on the tree data as it actually stands: the
passing case reports `every shared file is identical across the fleet` and exits 0, and four planted
defects each produce a precise message and exit 1 — a changed `fleet.yml` in one repository, a
`pre-commit` at mode `100644`, a deleted `advisories.yml`, and a seventeenth repository with none of
the files.

### An empty repository crashed it, on the first day

The fourth of those planted defects was simulated by adding a name to the discovered list with no
tree rows behind it. A real seventeenth repository is not that. `ratatoskr-web` was created about an
hour after this check shipped, and for the six minutes before its first commit it was a repository
with no commits at all. `git/trees/main` does not answer an empty tree for one of those; it answers
`409 Git Repository is empty`, `jq` then failed on `null`, and `set -euo pipefail` ended the step
with exit code 5.

The run was red, which is the correct colour, and for entirely the wrong reason: it died while
reading and never reached the comparison, so it reported nothing about the repository that caused
it. A check that fails without saying what it found is a check somebody re-runs and then ignores.

The fix treats an empty repository as a finding rather than an error. It is collected into a
separate list, reported once by name — `has no commits on main, so it carries none of the shared
files` — and left out of the per-file comparisons, because that one sentence is already the whole of
what there is to say about it. The job still exits 1.

This is the second time the same lesson has been paid for here. [The gate matched
itself](#the-gate-matched-itself-and-the-local-test-could-not-see-it) records the first: a control
tested only against a fixture agrees with the fixture. A planted row in a TSV is not an empty
repository, and only the real one had a 409 in it.

## A merged branch is deleted

**A branch that has been merged into `main` is deleted. It is not kept.** `delete_branch_on_merge` is
set on all 22 repositories, so GitHub removes the head branch at the moment the pull request merges,
and nobody has to remember to.

The rule states what to do about the branches that already existed, too: delete them. Eighty-two of
them were, in one pass, leaving `main` alone in every repository.

A merged branch holds nothing. Its head is reachable from `main` by definition, so every commit,
every tree and every blob it names survives the deletion, and `git log` still tells the whole story.
What it does hold is a name that looks like work in progress. A repository listing sixteen branches
that are all finished is a list a reader has to check one by one before learning that none of them
matters, and the pull request that merged each one is the durable record — it keeps the branch name,
the diff, the discussion and the checks that passed.

### Why this is safe, stated exactly

Two things were verified before anything was deleted, and the second was re-verified for each branch
immediately before its own `DELETE`:

| Check | Result |
|---|---|
| Every branch head reachable from `main` | 82 of 82 compared `identical` or `behind` against `main`. None was `ahead` or `diverged` |
| Nothing unmerged anywhere in the fleet | 0 branches in 0 repositories |

The re-check per branch is the part worth keeping. A single scan taken up front is a reading of a
moment, and the fleet has already paid once for trusting one of those — `docs/QUALITY_GATES.md`
opens by recounting how a repository count taken an hour early was correct when it was taken and
wrong when it was used. The loop fails closed: a branch whose status reads anything but `identical`
or `behind`, including an empty answer, is kept and reported rather than deleted.

Locally the same rule uses `git branch -d`, which refuses a branch that is not fully merged. Never
`-d`'s uppercase form: `AGENTS.md` requires explicit approval for removing an unmerged branch, and
`-D` is precisely the flag that removes one without asking.

### It does not weaken the `deletion` ruleset rule

The two look like opposites and are not. The ruleset's `deletion` rule has
`conditions.ref_name.include: ["~DEFAULT_BRANCH"]`, so it protects `main` and nothing else. It was
confirmed to work on a temporary branch: with the rule the API answers `422 Cannot delete this
branch`, and without it the same request deletes it. `delete_branch_on_merge` acts on the head branch
of a merged pull request, which is never `main`. Nothing overlaps.

## Checks that were measured and rejected

Each row is the result of a command that was run against the fleet.

| Check | Measurement | Decision |
|---|---|---|
| `typos` | 8 findings, 0 real defects | Rejected. Two findings are deliberate spelling errors in a test that asserts an unknown configuration key is refused. A correction breaks the test |
| `markdownlint` | 0 findings, with MD013 and MD060 off | Rejected for now. The documents are correct already, so the tool guards against a regression and finds no defect. 13 near-identical workflows are a cost that this does not repay. With MD013 on, the tool reports many line lengths and no defect |
| A link checker (`lychee` or equivalent) | 0 broken links. The 13 repositories have 0 relative links | Rejected. There is nothing to check. `lycheeverse/lychee-action` also fails by default when it finds no link |
| `gitleaks` in CI | Push protection is on in 22 of 22 repositories | Rejected in CI. Push protection covers a provider token. It does not cover a password in a connection string, and the pre-commit hook covers that |
| CodeQL | `code-scanning/default-setup` answers `languages: []` for each repository that has no code | Rejected. For `ratatoskr-contracts` the expected number of findings is zero, and the analysis gates nothing |
| `taplo` | Not run | Rejected. It finds no defect that `cargo fetch --locked` does not find, and it reformats the aligned dependency tables |
| `actionlint` | 0 findings across the 20 workflow files, with `shellcheck` 0.11.0 present | Rejected. GitHub refuses invalid workflow YAML before a job starts, and `zizmor` now covers the security surface from a gate rather than from a hand-run command. It is still worth running by hand when a `run:` block is edited: it is the tool that reads those blocks with `shellcheck` |
| Backticked paths that look like files | 156 findings, 0 real defects | Rejected. The documents name planned files, files in other repositories, a deliberately deleted file, and a template placeholder |
| `> Status:` vocabulary conformance | 16 findings, 0 real defects | Rejected. All sixteen are the `ARCHITECTURE.md` prose header, which is the same deliberate style in every repository |
| `clippy::cognitive_complexity` | platform's worst function scores 66 against a default of 25; contracts' worst scores 14 | Rejected. It is a `restriction` lint, so the `clippy.toml` key alone is dead config unless the lint is also named in `[workspace.lints.clippy]`. Clippy's own documentation disowns the metric and points at `too_many_lines` and `excessive_nesting`, both of which are adopted and both of which already flag the same two functions. The 66 is almost entirely early-return arms, a shape the workspace forces by denying `unwrap`, `expect` and `panic!` |
| Tightening `clippy::type_complexity` below its default of 250 | Worst score 192, `crates/http/tests/public_faults.rs:106` | Rejected. Already enforced at the default and green in both repositories. Every site under a tighter value is test scaffolding, one function pointer in a test helper costs 50 points per nesting level, and platform and contracts would need different numbers |
| `clippy::large_stack_frames`, and the byte-size threshold family — `enum-variant-size`, `array-size`, `pass-by-value-size-limit`, `trivial-copy-size-limit`, `future-size`, `large-error`, `vec-box-size` | All green at their defaults in both repositories | Rejected. They bound data layout rather than code size. `large_stack_frames` is `nursery`, so a toolchain bump could redden `main` with no code change, and it sums MIR locals — a documented over-count. Three of the byte-size keys have inverted polarity, where a smaller number is the more permissive setting |
| ESLint `max-statements`, `max-depth`, `max-nested-callbacks`, `max-classes-per-file` | Worst hand-written values 9, 1, 2 and 1 | Rejected. Each measures something `max-lines-per-function` or `complexity` already gates, or cannot fire on anything a React tree plausibly writes — the idiom is early return plus JSX conditionals, so nesting stays at 1. `max-statements` also punishes hook-heavy components structurally, since every `useState` and `useEffect` is one statement. Three gates on one defect is how a limits configuration becomes something people disable |
| `@typescript-eslint/max-params`, and `eslint-plugin-sonarjs` for cognitive complexity | Not adopted | Rejected. The core `max-params` accepts `countThis` natively on the installed ESLint, so the TypeScript variant would mean disabling the base rule and maintaining two configurations for behaviour the base rule already has. `sonarjs` would be a new dependency to gate a tree whose worst cyclomatic complexity is 7 |
| A baseline file with a NEW/GREW comparator, as the retired Python repository used for files over 1500 LOC and classes over 1000 | The baseline would hold zero entries: every number adopted here is at or above today's worst case | Rejected. That machinery exists to grandfather violations that already exist, and there are none. It is also a second source of truth that goes stale in silence, and it can re-grandfather a function that was refactored and then regressed. `#[expect]` and `eslint-disable ... -- reason` grandfather per site, beside the code the reviewer is reading, and expire by themselves |
| A `.rs` file-length limit at the conventional 1000 | Worst file 817 lines, so 183 lines of headroom | Rejected at 1000 and adopted at 850. A limit that cannot fire on plausible near-future code is decoration |
| A coverage floor per repository, at the value the tree measures today | Not run. `ratatoskr-web` has `@vitest/coverage-v8` installed and could answer in one command. `ratatoskr-platform` cannot answer without a PostgreSQL and a NATS server, so the fleet cannot be measured in one pass today | Deferred rather than rejected. The shape is the one `shadscan --fail-under 69` already uses in `ratatoskr-web`: a floor at today's value fails on a regression and does not fail on work nobody has done yet. What stops it is that a floor is worth adopting only when all three trees can be measured the same way, and two of the three have no number |
| `cargo-mutants` | Not run | Rejected for now, and it is the most interesting rejection here. It is the only tool that measures whether a test would CATCH a defect, which is precisely what a coverage percentage does not answer and precisely what a test-first rule is for. It is also minutes per mutant, against a workspace whose suite already needs two services. Revisit it on a schedule, the way `advisories.yml` runs, rather than in the gate |
| A check that the failing test was written before the implementation | Impossible by construction | Rejected. A gate reads the tree, not the hour each line was typed. `git log` cannot answer it either: a test and its implementation land in one commit as often as not, and splitting them in two to satisfy a check is the shape of a rule people work around. What is checkable is the artifact, and two things check it — `openspec validate --archived`, and the step in `fleet.yml` that fails on a manifest whose `ci.yml` never runs a test |
| Vendoring all 44 Rust skills instead of 18 | 184 files and 1.98 MB per repository, against 94 files and 763 KiB for the eighteen, as of `v0.2.0` | Rejected. Twenty-six of them have no site in this fleet and the reason for each is listed in [The Rust skill catalogue](#the-rust-skill-catalogue). A skill that cannot fire is a file to re-read on every update |
| Installing the Rust skills per machine, with `npx skills add --global`, instead of vendoring them | Not adopted | Rejected. It is genuinely one copy, which is what a central catalogue sounds like, but it is invisible to a fresh clone, to a second machine and to review, and nothing can check it. The fleet already carries two per-machine steps and records both as limits; a third that governs how code gets written is worse than 763 KiB of tracked text |
| A git submodule of `po4yka/rust-skills` instead of vendored copies | Not adopted | Rejected. One pinned SHA rather than 94 paths is a real advantage, and an uninitialised submodule is a silently empty directory: the agent reports nothing and simply has no skills. That is the failure mode this project refuses in a gate, and it is no better in a catalogue |
| A step in `fleet.yml` asserting that the Rust skills are present | Not added | Rejected. The fleet gate runs the same steps in all 18 and four of them legitimately have no Rust, so the step has no condition it can read. `Cargo.toml` is the only Rust signal a repository can see about itself, and a repository that only plans Rust does not have one yet. The drift check is where it belongs, because it is the one job that sees more than one repository at a time |
| Asserting that `openspec/config.yaml` is one blob across the fleet | 22 of 22 differ, by design | Rejected. Its `context:` block names one repository's role, its stack and where its tests live. The `rules` and `operations` beneath it ARE identical, and a tree read compares whole blobs and cannot compare a fragment of one. Presence is asserted instead |

## A cancelled run is a missing verdict

Every workflow in the fleet set `cancel-in-progress: true`. On a pull request that is right: only the
newest push needs an answer, and cancelling the superseded run is what keeps the queue short. On
`main` it is the opposite. A cancelled run leaves that commit with no verdict at all, and `main` is
the branch whose history is meant to record whether each commit passed. Two pushes a minute apart
erased the first result permanently, because the run log was the only place it existed.

All three of `fleet.yml`, `zizmor.yml` and `ci.yml` now read:

```yaml
cancel-in-progress: ${{ github.event_name == 'pull_request' }}
```

`advisories.yml`, `drift.yml` and `release.yml` set `false` outright. A scheduled run has nothing
newer to yield to, and a cancelled release is a half-published one.

This mattered less while the checks were advisory. With `required_status_checks` in the ruleset, a
cancelled run is an absent check rather than a missing note.

### A run that was never created at all

Cancellation is not the only way a commit on `main` ends up with no verdict, and the fleet has now
seen the other way. Sixteen pull requests were merged within a few minutes of each other on
2026-08-20. Fifteen produced the expected three or five `push` runs on `main`. `ratatoskr-extractor`
produced none: its three workflows are `active`, its own pull-request runs had passed minutes
earlier, and GitHub simply created no run for the merge commit.

The content was not left unaudited, and the distinction is worth keeping. The merge commit's tree is
`2cc6f37b923320bd6cc9fc9666f183f6499bc8a4`, and that is the same tree the green pull-request runs
audited — identical object name, so identical content. What is missing is the record against the
commit on `main`, not the verdict on what it contains.

There is no clean way to obtain the missing run. `fleet.yml`, `zizmor.yml` and `openspec.yml` carry
`push` and `pull_request` and no `workflow_dispatch`, so nothing can re-ask the question without a new
commit. The next commit to that repository answers it. Adding `workflow_dispatch` to the three shared
workflows would make this recoverable, and it is not done here: it is a change to three files in
eighteen repositories, and it should be decided on its own rather than folded into the change that
happened to find the problem.

### A `main` nobody pushes to

A verdict on `main` is also only as recent as the last push, and a test can go red with no push at
all. `ratatoskr-mobile`'s date-dependent test broke on 2026-09-01, on a `main` whose CI had last run
on 2026-08-30, and nothing ran again until somebody pushed.

So every repository's `ci.yml` also runs on a weekly `schedule`, on Monday, each at its own minute
between 04:58 and 05:55 UTC and never on the hour, so eighteen runs do not queue together. It is
also what re-verifies a commit that Dependabot's auto-merge put on `main`, since that merge
triggers no `push` run. The wall-clock step in the fleet gate prevents the known cause; the schedule
catches the next one, and a runner-image change, within a week.

## Git hooks

Each repository has the same `.githooks/pre-commit`. The file is 25 lines of POSIX shell under its
comments, and it needs no program to be installed. It makes three checks:

1. A staged line must not embed a credential in a URL.
2. A staged line must not contain a private key header.
3. `cargo fmt --all -- --check` must pass, if the repository has a `Cargo.toml` **and the commit
   carries a `.rs` file**.

The third condition lets one file be correct in a Rust repository and in a repository of documents.
The hook does not know which repository it is in.

The private-key check requires the base64 body that a real key brings, not only the PEM header. The
header alone appears here on purpose: `ratatoskr-contracts` has
`tools/contractsc/tests/secrets.rs`, which asserts that its own secret scanner fires on
`-----BEGIN RSA PRIVATE KEY-----`. The first version of the hook refused any staged line holding that
header, so editing that test needed `--no-verify`. The body test is also unanchored, because a key
indented inside YAML or inlined with `\n` escapes is still a key, and the base64 run must contain a
character no hexadecimal digit can be — without that last rule the fleet workflow matched itself,
through the PEM header in its own pattern and its own forty-character action SHA.

The formatting check needed the same shape of correction, and for the same reason. It first ran the
whole-tree `cargo fmt` check whenever a `Cargo.toml` was present, whatever the commit contained, and it
refused a CI-only commit in `ratatoskr-platform` because unrelated work in progress sat unformatted in
the working tree. rustfmt is whole-file, so the whole-tree check is right when Rust is being committed;
running it when none is being committed was not. A `.rs` file that is unformatted in the working tree
and absent from the commit has not entered history, and the check fires on the commit that puts it
there.

Both corrections are the same lesson. A hook that refuses a commit it has no business refusing is a
hook that gets bypassed, and a bypassed hook protects nothing.

The credential check excludes a loopback host and the names that RFC 2606 reserves. Both types
occur correctly in these repositories: `postgres://platform:platform@127.0.0.1:5432/platform` is the
local database, and `https://otel:LEAKME@collector.example:4317` is a test that asserts a credential
in an OTLP endpoint is refused. The pattern was measured before it was accepted. It gives zero
findings across the 18 repositories today, and it still finds a credential on a real host.

### The known limit of the hooks

**A committed hook directory does nothing on its own.** Each clone must run this command:

```bash
git config core.hooksPath .githooks
```

A clone that did not run the command has no hook. This includes a second machine, a CI checkout, and
a clone into a different parent directory. Git treats this as a security boundary, and a repository
cannot opt a clone in.

`git commit --no-verify` also skips the hook, and an agent can pass that option.

The hooks are therefore a convenience that finds a mistake early. The gate is CI and the branch
ruleset.

The hook makes no Clippy check. A workspace-wide Clippy run competes for the same target directory
as `rust-analyzer`, and it can block for an unbounded time. CI has the tree to itself.

The hook makes no commit-message check. The subjects in the history of these repositories already
agree with Conventional Commits. A regular expression refuses `Initial commit` and a merge subject
that Git creates locally. Both subjects are in the real history.

## Platform state

The controls in the table at the top of this document are repository settings. They are not files,
so a checkout does not show them, and a settings change removes them without a commit.

Write these settings with the GitHub API, in a loop over the 22 repositories:

```bash
gh api -X PUT   "repos/po4yka/<repo>/vulnerability-alerts"
gh api -X POST  "repos/po4yka/<repo>/rulesets" --input ruleset.json
gh api -X PUT   "repos/po4yka/<repo>/actions/permissions" \
  -F enabled=true -f allowed_actions=all -F sha_pinning_required=true
gh api -X PATCH "repos/po4yka/<repo>" -F delete_branch_on_merge=true -F allow_auto_merge=true
gh api -X PUT   "repos/po4yka/<repo>/automated-security-fixes"
```

Read each setting back after you write it. A `PATCH` that sets
`secret_scanning_non_provider_patterns` answers 200 and leaves the setting disabled, so a write that
succeeds is not evidence that the setting changed.

`sha_pinning_required` has two limits. It refuses an unpinned action from GitHub itself, so each
`uses:` line must be in SHA form before you turn the setting on. It does not apply to a reusable
workflow reference, which is why the wrappers' pins on this workspace are held to a full SHA by the
drift check instead.

## Defects that these controls found

### A flaky test in `ratatoskr-platform`

`each_role_boots_on_its_documented_configuration_and_reports_ready` fails about one time in three on
a developer machine. The test failed on an unmodified `main`, on the same machine and against the
same services, so the defect is in the test.

The test has two failure modes. In the first mode, `/health/ready` does not answer 200 before the
poll expires. In the second mode, the process does not exit 0 after SIGTERM. Each assertion has a
fixed time window.

CI has not reported this failure yet. The test is timing-sensitive, so a green run is not evidence
that the test is correct.

### A self-hosted runner on a public repository — closed

`docs/DEPLOYMENT_TARGET.md` stated that the `po4yka-RIPDPI` self-hosted runner "is removed as part of
the cleanup". It was not: `raspi-ripdpi-evidence` was registered and online on a repository that is
public and not archived. The runner is now removed, and on 2026-10-14 `total_count` is 0 on all twenty
repositories of the account.

The exposure was narrower than it first looked, and the measurement is worth keeping. One workflow of
twenty-four referenced the self-hosted label, and it is `workflow_dispatch` only, which a fork cannot
trigger. No job had ever run on the runner, and no fork had ever run a workflow there. The real path
was a fork proposing a NEW workflow on `pull_request`, which GitHub reads from the pull request head —
gated by an approval policy of `first_time_contributors`, which stops a first-time contributor and not
a returning one. With four forks and sixteen open issues, that gate opens on the day a first outside
contribution is merged.

The host-side service was removed as well, reported on 2026-08-19 and not verifiable through the API;
`DEPLOYMENT_TARGET.md` records that distinction and how to re-check it on the machine.

One note for whoever reintroduces a runner: on a public repository it needs
`approval_policy=all_external_contributors` in the same change, not afterwards.

### The gate matched itself, and the local test could not see it

The first rollout of `fleet.yml` failed in all sixteen repositories, each on the credential step, each
with "`.github/workflows/fleet.yml` contains a private key". The file carries the PEM header inside its
own pattern and a forty-character action SHA that reads as a base64 body, so header-plus-body flagged
the scanner's own source.

The reason the local run missed it is the more useful half. Every step had been run against all sixteen
repositories and all sixteen passed — before the commit, so the tree under test did not contain the file
under test. **A gate that scans the repository must be tested against a tree that already contains the
gate.**

This is the fourth time a scanner in this project has been defeated by the project's own content:
`RATATOSKR__ADMN__BIND` is a deliberate misspelling asserting that an unknown configuration key is
refused, `otel:LEAKME@collector.example` is a credential asserting that an endpoint is refused,
`secrets.rs` holds a PEM header asserting that a scanner fires, and now a workflow's own pin. A
repository set that tests scanners will always hold specimens of what scanners seek. Any fleet-wide
content check must be built for that, and must be measured before it is trusted.

### The first `zizmor` run found five things, in the two repositories that have code

The workflow gate was measured across all 16 repositories before it was turned on. Fourteen were
clean. The two with a `ci.yml` were not, and each finding was real and is fixed:

| Repository | Audit | What it was |
|---|---|---|
| `ratatoskr-platform` | `unpinned-images` | The PostgreSQL service container was `postgres:17`. A service container runs on the runner beside the build and on the same network, so a compromised image reaches the `crates.io` downloads that produce the release binary. It is pinned by digest now |
| `ratatoskr-platform` | `template-injection`, twice | `${{ github.sha }}` spliced into a `run:` block. `$GITHUB_SHA` is the runner's own variable and holds the same value, so the expression never had to be in the script at all |
| `ratatoskr-platform` and `ratatoskr-contracts` | `dependabot-cooldown` | Dependabot would propose an action release on the day it was published, with a correct-looking version comment |

None of the five was being exploited, and that is the point of listing them. Each is a rule this fleet
already states elsewhere — pin what you execute; do not splice an expression into a shell — that had
not been applied to the file in question, and nothing in the fleet was reading these files closely
enough to say so.

### Checks that passed when they should have failed

Every repository's CI and the scripts it calls were audited in September 2026 for a check that can
pass silently. Three shapes were looked for: a tool run as the condition of an `if`, where a missing
tool exits 127 and reads as false; an assertion wrapped in `|| true`; and a `grep` whose exit status
2, an error, is handled like 1, no match. `ratatoskr-channel-digests` had the first shape in its
outbox privacy audit: the search ran inside `if` with `rg`, which a runner is not guaranteed to have,
so a missing tool meant a passing audit. It now uses `grep` and fails on any status above 1. The
wall-clock step in the fleet gate and the drift job's pin read were written to the same rule: each
treats an exit status above 1 as an error and says so.

### Disposable test databases remain

`DEVELOPMENT.md` in `ratatoskr-platform` says that the integration suite creates a database for each
test and drops it afterwards. It also says that a test which panics leaves its database, so that a
person can examine the failure.

A developer machine had 64 databases with the name `platform_test_*`. Examine them before you drop
them, because one database can hold a failure that somebody kept.

CI does not have this problem. Each run gets a new service container.

## Deployment

There is no continuous deployment, and this section records why rather than leaving the absence to be
inferred.

`ratatoskr-platform` builds its artifact, and can now publish it. A `Dockerfile` is committed,
`[profile.release]` is in `Cargo.toml`, and `ci.yml` has a second job on `ubuntu-24.04-arm` — a native
arm64 runner, which a public repository gets at no cost — that builds the image, checks that each
binary loads its configuration, and smoke-tests the running artifact through its operator plane.
`.github/workflows/release.yml` is the step that keeps the result. What is still absent is a systemd
unit and any step that reaches the machine.
`ratatoskr-contracts` publishes no package until its milestone 10. `docs/DEPLOYMENT_TARGET.md` fixes
the target as one Raspberry Pi 5, `aarch64-unknown-linux-gnu`, Debian 12, glibc 2.36.

Two things were considered and rejected:

- **A cross-compiled `aarch64-unknown-linux-gnu` build on `ubuntu-latest`.** It does not link: the
  runner image has no `gcc-aarch64-linux-gnu`, and the attempt fails with `ld: unknown options:
  --as-needed -Bstatic`. Installing a cross toolchain would make it link, but a cross-compile is not the
  ABI proof `DEPLOYMENT_TARGET.md` asks for. It would catch a target-specific compilation error and it
  would not catch a page-size or loader problem, which is what that document says must be re-verified —
  a `debian:12-slim linux/arm64` container reports a 4 KiB page size against the target's 16 KiB. The
  native arm64 job replaced it, and it answers the same question in the place the question arises.
- **A deploy job.** From a public repository it needs either a self-hosted runner on the target or a
  long-lived credential to it. See the runner finding above for why neither is acceptable without a
  decision first.

### The release, and the attestation

`ci.yml` builds this image on every push and then discards it. So without this file the only way to
deploy is to build again on the target, which means the thing that runs in production is compiled by
a machine nobody audited from a tree nobody gated.

`release.yml` triggers on a `v*.*.*` tag and on nothing else automatic. It runs on
`ubuntu-24.04-arm`, so the artifact is the architecture it will be run on rather than a
cross-compile, and it publishes to `ghcr.io/po4yka/ratatoskr-platform` under the version — never
under `latest`. A moving tag is the thing this project refuses everywhere else, and a deployment that
follows one cannot say what it is running.

It then attaches a provenance attestation with `actions/attest-build-provenance`. That is a signed
statement, made with GitHub's OIDC identity rather than with a key stored in this repository, that
this image digest was produced by this workflow from this commit. A person holding the image checks
it with `gh attestation verify oci://... --repo po4yka/ratatoskr-platform` and gets an answer that
does not depend on trusting whoever handed the image over. SHA-pinning every action and
digest-pinning the PostgreSQL service protect that property on the way in; this is the same property
on the way out.

Four things fail the release rather than shipping:

| Check | The failure it catches |
|---|---|
| `git merge-base --is-ancestor` against `main` | A tag on a commit `main` cannot reach, which is a commit no gate ever saw. A tag is a name a person types and it can name anything in the repository |
| The tag version equals the `Cargo.toml` version | Tagging `v0.2.0` with the manifest still on `0.1.0`, which produces an image whose name and whose `platform_build_info` disagree |
| Each of the three binaries loads its configuration, in the image about to be published | The same assertion `ci.yml` makes, made against the artifact itself rather than against one built from the same tree. `ratatoskr-ingest` is expected to REFUSE without an explicit public bind: 78 is its correct answer and 0 would be the defect |
| The published digest is read back from the push | The attestation must name the digest a puller resolves, and those are the same number only if it is taken from the push rather than computed locally |

What has been exercised and what has not, stated plainly. A `workflow_dispatch` run with `publish`
off ran the whole first half on a native arm64 runner: the ancestry check, the version check, the
image build and the smoke test. The publishing half — the `ghcr.io` login, the push, the attestation
and the GitHub release — has NOT been run. It first runs on the first `v*.*.*` tag, and that tag has
not been created. Until then it is code that has been reviewed and linted and not executed, which is
exactly the state this document warns about elsewhere, and the honest thing to do is say so rather
than let the section imply otherwise.

One thing is deliberately left alone. `Dockerfile` names `rust:1.97.0-slim-bookworm` and
`debian:12-slim` by tag, not by digest. `zizmor` does not read a Dockerfile, so nothing reports it,
and the base image of the artifact deserves the same pin the PostgreSQL service got. It is a separate
change and it is not in this one.

## What arrives with the first code in a repository

Add these files in the same pull request as the first `Cargo.toml`, and not before:

- `rustfmt.toml`, `clippy.toml`, `rust-toolchain.toml` and `deny.toml`, copied from
  `ratatoskr-contracts`;
- `.github/workflows/ci.yml`, copied from the repository whose gate is closest;
- `.github/workflows/advisories.yml`, the wrapper, copied UNCHANGED from any repository with a root
  `Cargo.toml`;
- `.github/dependabot.yml` for the `github-actions` ecosystem, in the form the three established
  Rust repositories already use — it differs from the non-Rust form.

That `ci.yml` must run the tests. A step in `fleet.yml` fails a repository that has a manifest and a
`ci.yml` with no test invocation in it, for the same reason the step beside it fails a `Cargo.toml`
with no `clippy.toml`: every `openspec/config.yaml` in this fleet tells an agent to write the
failing test first, and a rule with nothing behind it in CI is a rule that decays. The step reads
for an invocation and not for a passing or a useful test — the pull request is where those are read.

Nothing about OpenSpec arrives with the first code. `openspec/`, `openspec/config.yaml` and
`.github/workflows/openspec.yml` are already in all twenty-two repositories, because planning is what
a repository with no code has most of. What the first code commit adds to `openspec/config.yaml` is
one line in its `context:` naming where the tests now live.

`advisories.yml` is not optional and is not a matter of taste: the drift check asserts that every
repository holding a `Cargo.toml` has it and that the file is identical in all of them.

Copy each file. Do not use a symbolic link, and do not use a path reference. Invariant 5 says that
each child repository builds independently of the workspace, and that makes an identical copy the
correct answer for everything the build reads. The shared CI checks are the one deliberate exception,
recorded under [the fleet gate](#why-the-checks-live-in-the-workspace): the repository carries the
wrappers, and the checks come from this workspace at the pinned commit.

A new repository receives the files every repository carries, the wrappers among them, from
`ws fleet init <target> [--from <fleet repo>]`, which copies them from an existing member of the
fleet. `DEVELOPMENT.md` gives its usage. It must also be declared in `workspace.toml`, or the drift
check fails.

Do not copy `clippy.toml` without a review of its content. The file in `ratatoskr-contracts` refuses
`std::collections::HashMap` and `std::time::SystemTime`. Both rules are correct for a contract crate.
In a connector repository, each rule is a guess until somebody decides that the service speaks a wire
timestamp.

Add the repository's new check names to the `required_status_checks` rule in its ruleset, and only
after a run has published them. A required check that no workflow produces gives a ruleset you must
bypass in order to work at all. For a Rust repository the names are `gate` and `deny` from
`ci.yml`, alongside the `fleet / invariants`, `zizmor / audit` and `openspec / specs` that every
repository already requires. Every job of `ci.yml` belongs in the list, because Dependabot's
auto-merge waits only for required checks. Do NOT add `advisories`: it has no `push` or
`pull_request` trigger, so requiring it would block every merge and never be satisfied.

### Site gateway provisioning (SITE-026)

`workspace-core` tests `port_allocation`, `deploy_inventory` and `sites_ingress` hold the gateway's
8183/9473 listeners, service enrolment and marked tunnel block to the pinned child files. Ingress
mutation tests drop a hostname, change its upstream, and place a gateway route outside the block.
`integration/tests/sites_ingress_test.sh` runs the production ingress tasks against a private local
configuration, uses the real cloudflared validator, checks that a second run changes nothing, and
refuses an unmanaged gateway route. Its reload handler records the call; it opens no tunnel.
The handler uses `reload-or-restart` for the standard cloudflared unit, which has no `ExecReload`.
The disposable unit also has no `ExecReload`, so a converge must exercise the restart fallback.
The Molecule case `sites_tree_and_ingress` checks the bundle tree's owner, group and mode, the
rendered rule and the real gateway's refusal of a hostname that has no approval. Molecule's
idempotence phase and `freeze_guard` remain separate checks.

These checks do not prove DNS or TLS termination, production file permissions, or the safety of
scripts in a site bundle. A bundle attestation proves where a bundle was built; it does not prove
that its scripts are safe. The owner must review site code before approving its capabilities.
