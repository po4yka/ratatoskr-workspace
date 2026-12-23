# Fleet CI

The CI behaviour that every Ratatoskr repository shares and that no single repository can verify alone.
`docs/QUALITY_GATES.md` records the reasons and the measurements.

## Shared checks have one definition

- The checks `fleet`, `zizmor`, `advisories` and Dependabot auto-merge are defined only in this repository, in
  `.github/workflows/reusable-{fleet,zizmor,advisories,dependabot-automerge}.yml`.
- Every repository carries the wrappers `fleet.yml`, `zizmor.yml` and `dependabot-automerge.yml`, and every
  repository with Rust carries `advisories.yml`. A wrapper holds only triggers, concurrency and permissions,
  and its one job calls the reusable workflow at a pinned 40-hex commit of `ratatoskr-workspace`.
- The workspace's own advisories wrapper passes `manifest-dir: harness`.
- A check changes in the reusable workflow. A repository receives the change through a commit made with
  `ws fleet repin`, which raises the pin and changes nothing else.

## Required status checks

- The `main` ruleset of every repository requires `fleet / invariants`, `zizmor / audit` and every job of the
  repository's own `ci.yml`, by the name that the job publishes. A failed job therefore blocks auto-merge.
  Known gap: the `linux/arm64 artifact` job of Extractor and Telegram is not required yet.
- It does not require a check that no `push` or `pull_request` run produces, such as `advisories` or `drift`.

## Drift between repositories

`drift.yml` runs every week, on `workflow_dispatch`, and on each push to `main` that changes a
`.github/workflows/reusable-*.yml`, so a change that no repository pins yet is reported on the day it lands. It
fails and names the file and the repositories when:

- `fleet.yml`, `zizmor.yml`, `dependabot-automerge.yml`, `.githooks/pre-commit`, `CLAUDE.md` or one of the
  guard files `.claude/settings.json`, `.codex/rules/git-safety.rules` and `opencode.json` is not one blob across
  the fleet;
- a reference to a workspace reusable workflow, in any workflow file of any repository, pins a commit at which
  the called file is a different blob from the one on `main`. The message names the pinned SHA and
  `ws fleet repin`. Different commits with the same blob are both current;
- a reference is not a full 40-hex commit, or its commit or file cannot be read on GitHub. The message does not
  suggest `ws fleet repin`, which cannot fix a failed read;
- the workspace's wrappers pin fewer than four reusable workflows;
- a `ratatoskr-*` repository other than this one is not declared in `workspace.toml`.

Tests: `harness/crates/workspace-core/tests/drift_pins.rs`, `harness/crates/workspace-core/tests/agent_guards.rs`.

## Tests never read the wall clock

- `fleet / invariants` fails, with the file and the line, when a tracked test file reads the wall clock without
  a `wall-clock:` comment on the same line. The reads are `Clock.System`, `SystemTime::now`, `Utc::now`,
  `Local::now`, `OffsetDateTime::now_utc`, `OffsetDateTime::now_local`, `Timestamp::now`, `Zoned::now`,
  `Date.now(`, `new Date()`, `System.currentTimeMillis`, the `java.time` `.now(` family, and Swift `Date()`.
- Rust `Instant::now()` is allowed.

## Checks fail closed

A check fails when its tool is absent or errors. A tool whose absence would read as false is not the condition of
an `if`, an assertion is not wrapped in `|| true`, and a `grep` exit status above 1 is an error.

## Schedules and advisories

- Every `ci.yml` also runs once a week on Monday, at a minute that is not on the hour and differs between
  repositories.
- In a repository with Rust, `cargo deny` runs in its own job with the id `deny`, apart from formatting, Clippy
  and tests. Both jobs are required, so an advisory cannot hide a test failure.

## Dependencies

- A Cargo manifest uses an exact `=x.y.z` requirement for a registry dependency only with a comment on the same
  or the preceding line that says why. Every Cargo command in CI runs with `--locked`.
- Dependabot security updates are on in the settings of every repository. `.github/dependabot.yml` names only the
  `github-actions` ecosystem, and both of its forms say that security updates are enabled in the settings.
- `allow_auto_merge` is on. The auto-merge workflow enables a squash merge only on a pull request authored by
  `dependabot[bot]` from a branch of the same repository, whoever triggers the run. It does nothing on any other
  pull request.

## Every assistant refuses the same irreversible commands

- The guard files make Claude Code, Codex and OpenCode refuse commands that discard uncommitted work, rewrite or
  delete published history, or skip the credential hook.
- Claude Code and OpenCode deny the same patterns, and they deny every example that the Codex rules forbid.
- The files do not refuse an ordinary push, a commit, or `git branch -d` on a merged branch.

Tests: `harness/crates/workspace-core/tests/agent_guards.rs`.
