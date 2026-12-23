# Fleet bootstrap

How a repository that joins the fleet receives the shared files, and how a change to a shared workflow
reaches the repositories that call it. `DEVELOPMENT.md` shows how to run both commands.

## `ws fleet init <target>` copies the shared files

- It copies from the committed tree of the source repository (`--from`, by default this workspace).
  Uncommitted and untracked content is never copied.
- Every target receives `.github/workflows/fleet.yml`, `zizmor.yml` and `dependabot-automerge.yml`,
  `.githooks/pre-commit`, `.gitattributes`, `.editorconfig`, `LICENSE`, and the guard files
  `.claude/settings.json`, `.codex/rules/git-safety.rules` and `opencode.json`.
- A target with a root `Cargo.toml` is the Rust class. It also receives `.github/dependabot.yml`,
  `skills-lock.json`, `.github/workflows/advisories.yml` and every path under `.agents/skills/` and
  `.claude/skills/`. Any other target receives only `.github/dependabot.yml` in addition.
- A copy has the exact bytes of the source blob. A `100755` blob is written executable, and a symbolic link
  is written as a link with the same target.
- A source is the Rust class when its committed tree has a `Cargo.toml` at any depth, which is the rule of
  `drift.yml`. When the classes differ, the command fails with `fleet.class-mismatch`, tells the operator to
  pass `--from` a repository of the target's class, and writes nothing.
- `advisories.yml` is copied only from a source with a root `Cargo.toml`, because `drift.yml` compares it only
  across those. From another Rust source it is reported as not copied.
- A shared file that the source lacks is reported, and the command still succeeds.

## It never replaces a file silently

- Every planned path is compared before anything is written. An identical file is left alone, so a second
  run copies nothing.
- A path that differs in bytes, executable bit or link target gives one `fleet.conflict`. Any conflict stops
  the run with nothing written and exit status 2, unless `--force` is given, which replaces those files.
- A directory where a file belongs is a conflict even with `--force`.

## It lists what the target still has to write

The report names each required file that the target lacks and that cannot be copied: `.gitignore`,
`README.md`, `AGENTS.md`, `CLAUDE.md`, `DEVELOPMENT.md`, `SECURITY.md`, `docs/ARCHITECTURE.md`,
`docs/REQUIREMENTS.md`, `docs/THREAT_MODEL.md`, `docs/TESTING.md`, `docs/adr/README.md`, and for the Rust class
`clippy.toml` and `.github/workflows/ci.yml`.

Tests: `harness/crates/workspace-core/tests/fleet.rs`, `harness/crates/workspace-cli/tests/commands.rs`.

## `ws fleet repin <checkout>...` raises the pins

- In each checkout's `.github/workflows/*.yml`, every reference
  `po4yka/ratatoskr-workspace/.github/workflows/reusable-<name>.yml@<sha>` receives the 40-hex SHA of the
  target. No other byte changes, and a reference to another repository's workflow is left alone.
- The target is the one commit that the workspace's committed wrappers pin, unless `--to <rev>` names another.
  The workspace raises its own wrappers first, with `--to HEAD`, after the commit that changed a reusable
  workflow.
- The command reports each change as file, reusable workflow, old pin and new pin. It reports a checkout with
  nothing to change as current and does not write to it. It never commits or pushes.

It refuses, with a validation diagnostic and the validation exit status:

- a target commit that `origin/main` of the workspace does not contain;
- a target at which a workflow that a given checkout calls is absent, or is a different blob from the same
  file at the workspace `HEAD`;
- a target other than the commit that the workspace's wrappers pin, for a product checkout; the message says
  to re-pin the workspace first;
- a checkout under the workspace's `repos/`;
- a checkout with uncommitted changes under `.github/workflows/`;
- a product checkout whose `fleet.yml`, `zizmor.yml` or `dependabot-automerge.yml` would still differ from the
  workspace's committed copy after the re-pin.

One refusal leaves every given checkout unchanged.

Tests: `harness/crates/workspace-core/tests/fleet_repin.rs`, `harness/crates/workspace-cli/tests/commands.rs`.
