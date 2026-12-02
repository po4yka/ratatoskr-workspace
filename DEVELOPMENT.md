# Developing Ratatoskr Workspace

> Status: Implemented snapshot slice; later orchestration proposed
> Owner: `ratatoskr-workspace`  
> Last reviewed: 2026-08-30
> Related: `README.md`, `AGENTS.md`, `docs/ARCHITECTURE.md`

## Current stage

The repository implements the complete read-only snapshot slice: twenty-one public gitlinks, semantic
manifest validation, deterministic content evidence, status/doctor commands, and hosted CI. One
manual, task-namespaced Web/Platform integration profile also exists under `integration/`; see
`integration/README.md`. Task-worktree lifecycle, generated profiles, PR/release automation, MCP,
and deterministic agent runners remain proposed.

## Intended toolchain

Rust, system Git, Docker Compose, GitHub APIs, and adapters for Claude Code and Codex. Toolchain versions must be pinned and used consistently by local development and CI.

## Snapshot commands

```bash
git submodule update --init --recursive
./ws manifest check
./ws lock check
./ws status
./ws doctor
```

Only `./ws lock generate --output workspace.lock` writes snapshot state; `./ws fleet init` below
writes only into the repository it is given. The four checks above are
read-only and never initialize or repair submodules. `ws bootstrap`, task, environment, PR, release,
drift, graph, and MCP commands remain planned and must not be documented as executable.

## Joining a repository to the fleet

```bash
./ws fleet init <target-dir> [--from <fleet-repo-dir>] [--force]
```

It copies, from the committed tree of `--from` (default: this workspace), the files `drift.yml`
requires to be identical across the fleet: `fleet.yml`, `zizmor.yml`, `openspec.yml`,
`dependabot-automerge.yml`, `.githooks/pre-commit`, `.gitattributes`, `.editorconfig`, `LICENSE`
and every file `openspec init` generates. A target with a root `Cargo.toml` is the Rust class and
also gets `.github/dependabot.yml`, `skills-lock.json`, `advisories.yml` and the vendored Rust skills
with their `.claude/skills/` symlinks; any other target gets `.github/dependabot.yml` only. Bytes,
the executable bit and symlinks are kept exactly, and uncommitted content in the source is never
copied.

- The source must be of the target's class, or the command fails and asks for `--from` a fleet
  repository of that class. This workspace is the Rust class.
- `advisories.yml` is copied only from a source with a root `Cargo.toml`. This workspace's copy runs
  in `harness/` and is reported as not copied; pass `--from` a Rust product repository to get it.
- A file that exists and differs is a conflict: every conflict is listed and nothing is written,
  unless `--force` is given.
- Files the source lacks are reported, and so are the required files the target still has to write
  itself: `.gitignore`, `README.md`, `AGENTS.md`, `CLAUDE.md`, `DEVELOPMENT.md`, `SECURITY.md`,
  `openspec/config.yaml`, the five `docs/` files `fleet.yml` requires, and for Rust `clippy.toml`
  and `.github/workflows/ci.yml`.
- Relative paths resolve against the workspace root, as for `ws lock generate --output`. The
  command never commits, and never touches `repos/`.

## Rolling out a change to a reusable workflow

```bash
./ws fleet repin [--to <rev>] <checkout>...
```

Every fleet repository calls the workspace's reusable workflows at a pinned commit, in its wrappers
(`fleet.yml`, `zizmor.yml`, `openspec.yml`, `advisories.yml`, `dependabot-automerge.yml`) and in the
`ci.yml` callers of `reusable-release-artifact.yml`. A change to a `reusable-*.yml` reaches a
repository only when that pin is raised, and `drift.yml` fails until every pin is raised. The
command rewrites the 40 SHA bytes of each such reference in the given checkouts and changes nothing
else. It reports each change as old pin and new pin, and it never commits or pushes.

A rollout is two runs, because the workspace cannot pin the commit that holds its own wrappers:

1. In the workspace, after the commit that changed the reusable workflow is on `origin/main`:
   `./ws fleet repin --to HEAD .`, then commit and push the five raised wrappers.
2. For each product repository, in a task worktree started from its `origin/main`:
   `./ws fleet repin <worktree>` with no `--to`. The target is the commit the workspace's wrappers
   now pin, so every wrapper stays byte-identical to the workspace copy. Commit and push each one.

Relative checkout paths resolve against the workspace root, as for `ws fleet init`. The command
refuses, and writes nothing in any checkout, when a checkout is a pinned baseline under `repos/`;
when the target is not on the workspace's `origin/main`; when a called reusable workflow is absent at the target or differs there from the
workspace `HEAD`; when a checkout has uncommitted changes under `.github/workflows/`; and when a
shared wrapper would still differ from the workspace copy after the re-pin (bring it back with
`ws fleet init --force` first).

## Workflow

1. Read `AGENTS.md` and identify the changeset.
2. Never edit pinned submodule baselines directly.
3. Work only in task-specific worktrees.
4. Keep one writer per repository and task.
5. Run repository-local checks before workspace integration checks.
6. Update requirements, interfaces, threat model, tests, and ADRs when behavior changes.

## Quality gates

Formatting, linting, tests, generated artifacts, manifest/lock consistency, contract compatibility, integration profiles, and secret scanning must pass before a release snapshot advances `main`.

`docs/QUALITY_GATES.md` records which of those gates exist today, in which repository, and what each one measured before it was accepted. It also lists the checks that were rejected, with the reason, so that a later reader does not add them again.

Code size limits are part of that set. A function, a signature, a block and a file each have a
maximum, the numbers live in the linter configuration of the repository they govern, and
`docs/QUALITY_GATES.md` records each number with the command that measured it. Eight repositories
currently have a product manifest and size-limit configuration; the other nine have no product
code. `fleet.yml` fails when a `Cargo.toml` arrives without `clippy.toml`, or a `package.json`
without `eslint.config.js`, so a first code commit cannot land without the file that carries its
limits.

Every repository carries `.githooks/pre-commit`. It is inert until a clone runs `git config core.hooksPath .githooks`, and `git commit --no-verify` skips it. Run the command in each clone you work in, and treat the hook as a convenience rather than a control: the gate is CI and the branch ruleset.

## What a clone needs before you plan a change

A change is planned with OpenSpec, which is a CLI a clone installs for itself. Use the version
`.github/workflows/openspec.yml` pins, so your terminal and the gate answer the same:

```bash
npm install --global @fission-ai/openspec@1.10.0
```

This repository is the store. Registering it is per-machine state that no repository can turn on
for you — the same kind of step as `git config core.hooksPath .githooks` above:

```bash
openspec store register . --id ratatoskr-workspace
```

`openspec doctor` reports whether both are in place.

## The Rust skills in this repository

`.agents/skills/` holds eighteen Rust skills vendored from `po4yka/rust-skills`, and
`.claude/skills/` symlinks to them. Unlike the steps above this needs nothing from your machine: the
files are in the tree, so a fresh clone already has them.

Update them with the catalogue and never by hand:

```bash
npx skills update
```

That rewrites `.agents/skills/` and `skills-lock.json` from the catalogue. Run it in one repository,
read the diff, then apply the same change to every Ratatoskr repository whose stack is Rust.
`ratatoskr-workspace/.github/workflows/drift.yml` fails when one copy differs from the others.
