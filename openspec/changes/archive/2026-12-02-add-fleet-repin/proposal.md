# Proposal

## Why

Every fleet repository calls the workspace's reusable workflows at a pinned 40-hex commit, and nothing
raises those pins when a reusable workflow changes. Dependabot does not raise them, and `@main` is
not an option because `sha_pinning_required` and the fleet gate refuse an unpinned `uses:`. The drift
check therefore stayed red from 2026-10-19 to 2026-12-02 (issue #21) until the 22 repositories were
re-pinned by hand. The drift check also reads only the workspace's own wrappers, so the
`reusable-release-artifact.yml` pins in the `ci.yml` of six product repositories went stale with no
signal at all: today they point at three different old commits.

## What Changes

- A new harness command, `ws fleet repin <REPO_DIR>... [--to <SHA>]`, raises every reference to a
  workspace reusable workflow (`po4yka/ratatoskr-workspace/.github/workflows/reusable-*.yml@<sha>`)
  in the `.github/workflows/*.yml` files of each given repository checkout. That covers the five
  fleet wrappers and the callers of `reusable-release-artifact.yml`. The target defaults to the commit
  that the workspace's own wrappers pin; the workspace raises its own wrappers first with
  `--to HEAD`. The command refuses a target that `origin/main` does not contain, a target at
  which a called reusable workflow is a different blob from the one on `HEAD`, a repository with
  uncommitted changes under `.github/workflows/`, and a shared wrapper that would still differ from
  the workspace copy after the re-pin. A refused run writes nothing. The command reports each
  changed reference as old pin and new pin, and it never commits or pushes.
- `drift.yml` reads the reusable-workflow references of every fleet repository's workflow files,
  not only the workspace's wrappers. A reference whose pinned blob differs from the blob on
  workspace `main` fails the check and names the repository, the file, the reusable workflow and
  the pinned SHA. The failure tells the operator to run `ws fleet repin`. The check also runs on a
  push to `main` that changes a `reusable-*.yml`, so the second step of a rollout is announced at
  once instead of at the next scheduled run.
- `docs/QUALITY_GATES.md` and `DEVELOPMENT.md` describe the two-step rollout with the command.
- Rollout in the same change: run the command for every product repository, which raises the stale
  `reusable-release-artifact.yml` pins of platform, extractor, telegram, knowledge and sites, then
  refresh the workspace pins.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `fleet-bootstrap`: adds the requirement that one command raises every pin of a workspace reusable
  workflow in a repository checkout, with its refusal rules.
- `fleet-ci`: the drift requirement covers every reference to a workspace reusable workflow in
  every repository, not only the five wrappers of the workspace, and names the command that fixes
  a stale pin. The "A check is changed once" scenario names the command.

## Impact

- Repositories, in order:
  1. `ratatoskr-workspace` first: `harness/crates/workspace-core/src/fleet.rs` (or a new module
     beside it), `harness/crates/workspace-cli/src/main.rs`, the tests, `.github/workflows/drift.yml`,
     `docs/QUALITY_GATES.md`, `DEVELOPMENT.md`. This must merge first, because the extended drift
     check fails on the stale release-artifact pins and the command is what fixes them.
  2. Then the product repositories, each one commit that changes only pins: `ratatoskr-platform`,
     `ratatoskr-extractor`, `ratatoskr-telegram`, `ratatoskr-knowledge` and `ratatoskr-sites`
     (`ci.yml`, the `reusable-release-artifact.yml` caller). The order between them does not matter.
     The other sixteen need no commit today, because their wrappers already pin `d469fb1`.
  3. Last, the workspace pins and `workspace.lock`.
- The service artifacts stay verifiable: the deployment checks them with `--signer-workflow` and
  `--source-digest` and does not pin the signer workflow's commit. The site bundle trust anchor
  (`signer_commit` in `deploy/ansible/group_vars/all/sites-verifier.json`) is a pin of
  `ratatoskr-site-sdk`'s own `reusable-site-bundle.yml`, not of a workspace workflow, so the command
  and the drift check do not touch it.
- No new secret, token or GitHub App. No product behaviour changes.
- Outside this change: automatic re-pinning from a workflow (it needs a credential with write access
  to every repository, which the owner chose not to add now); Dependabot configuration; the pins of
  third-party actions; `ratatoskr-site-sdk`'s own `reusable-site-bundle.yml` pin and the sites
  verifier policy.
- Rollback: revert the workspace commit; the drift check then reads only the workspace's wrappers
  again. The re-pin commits in the product repositories are plain pin changes and can stay or be
  reverted one by one. Nothing user-facing ships with this change.
