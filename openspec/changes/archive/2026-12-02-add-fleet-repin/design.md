# Design

## Context

See proposal.md for the motivation. The facts that shape the approach:

- `ws fleet init` (`harness/crates/workspace-core/src/fleet.rs`) already reads committed content
  with `git ls-tree` and `git cat-file` through the crate's git helpers, refuses before it writes,
  and is dispatched from `harness/crates/workspace-cli/src/main.rs` with the exit statuses
  `EXIT_USAGE`, `EXIT_VALIDATION` and `EXIT_IO`. Its writes are not atomic.
- `drift.yml` builds `pins.tsv` from the workspace checkout's own `.github/workflows/*.yml` only,
  reads each pinned blob through the contents API, and compares it with the workspace `main` tree
  from `git/trees/main?recursive=1`. It already fetches that tree for every `ratatoskr-*`
  repository, so every repository's workflow paths and blob ids are already in `trees.tsv`.
- `release_artifact_check.rs` tests the Python block of `reusable-release-artifact.yml` by
  extracting the lines between `# BEGIN artifact-check` and `# END artifact-check` and running them
  against synthetic files. The drift pin step can be tested the same way.
- The harness has no `regex` dependency, and `clippy.toml` keeps functions small.
- A commit cannot contain its own SHA. The workspace's wrappers can therefore never pin the commit
  that holds them, only an earlier one.

## Goals / Non-Goals

**Goals:**
- One command turns a stale fleet into a set of uncommitted, reviewable pin edits.
- The drift check sees every workspace reusable-workflow reference in the fleet, and its failure
  says what to run.
- The drift pin logic is covered by tests that run in the snapshot job.

**Non-Goals:**
- Committing, pushing or opening pull requests across repositories (the operator or an agent does
  that in task worktrees, as today).
- Raising third-party action pins, or pins of a reusable workflow that lives in another product
  repository (for example `ratatoskr-site-sdk`'s `reusable-site-bundle.yml`).
- Changing what the reusable workflows do.

## Decisions

### D1. The default target is the commit the workspace's wrappers pin, not `HEAD`

Every fleet repository's four shared wrappers must be byte-identical to the workspace's copies, pin
included. Because the workspace's wrappers can only pin an earlier commit (Context), the target that
keeps them identical is exactly the SHA they already pin. A rollout is therefore two runs:

1. In the workspace, after the commit `C1` that changed a reusable workflow:
   `./ws fleet repin --to HEAD .` raises the workspace's own five wrappers to `C1`; commit and push
   that as `C2`.
2. For each product checkout: `./ws fleet repin <checkout>` with no `--to` raises it to `C1`, the
   SHA in the workspace's wrappers at `C2`.

The command resolves the default by reading the five wrappers from the workspace `HEAD` tree and
refuses when they do not pin one single SHA.

*Alternative rejected:* default to `HEAD`. A product repository would then pin `C2`, while the
workspace's wrappers pin `C1`, and the byte-identity rule of `drift.yml` would fail on every repin.

### D2. A target must be on `origin/main`, and must hold the `HEAD` blobs

`git merge-base --is-ancestor <target> origin/main` in the workspace must succeed, so a pin never
names a commit that GitHub does not have; the command refuses with a clear message when
`origin/main` is missing locally. For each reusable workflow a checkout calls, the blob id at the
target must equal the blob id at the workspace `HEAD` (`git rev-parse <rev>:<path>`). This is the
same equality the drift check applies against `main`, checked locally and before any write.

### D3. References are found by scanning for one literal prefix

A reference is `po4yka/ratatoskr-workspace/.github/workflows/reusable-` + a name of `[a-z-]+` +
`.yml@` + exactly 40 lowercase hex characters. A small hand-written scanner finds each occurrence and
its byte range; the rewrite replaces only the 40 SHA bytes. No `regex` dependency is added, and a
reference to any other repository's workflow does not match the prefix, so it is left alone.

### D4. Plan everything, then write atomically

The command first builds the full plan for every given checkout: clean status under
`.github/workflows/` (`git status --porcelain -- .github/workflows`), references, blob checks,
the new file contents, and the shared-wrapper identity check (D5). Any refusal ends the run with
`EXIT_VALIDATION` before the first write. Only then does it write each changed file through a
temporary file in the same directory and a rename, so an interrupted run leaves each file either old
or new. The report goes to stdout; diagnostics to stderr, as in `fleet init`.

### D5. The identity check uses the workspace's committed wrappers

For a checkout that is not the workspace, each of `fleet.yml`, `zizmor.yml`, `openspec.yml` and
`dependabot-automerge.yml`, after the rewrite, must equal the workspace `HEAD` blob of the same path.
`advisories.yml` is excluded: the workspace has its own form of it (`manifest-dir: harness`), and the
drift check already compares the Rust repositories' copies with one another. A checkout is the
workspace when its `git rev-parse --show-toplevel` equals the workspace root.

### D6. The drift pin step moves into its own marked block

`drift.yml` gains a step that:

1. collects, from `trees.tsv`, every `.github/workflows/*.yml` blob of every repository and reads
   each blob once through `git/blobs/<sha>`;
2. extracts every workspace reusable-workflow reference, writing `refs.tsv` with repository, file,
   reusable path and pinned SHA;
3. reads, once per distinct (path, SHA), the pinned blob through the contents API into `pins.tsv`.

The comparison itself is a Python block between `# BEGIN drift-pins` and `# END drift-pins`. It
reads `refs.tsv`, `pins.tsv` and the workspace `main` tree, and prints one problem per stale
reference: repository, file, reusable workflow, pinned SHA, and "run `./ws fleet repin <checkout of
the repository>`". It also keeps the rule that the workspace's wrappers pin five reusable workflows.
The existing problem list collects its output, so the issue and the job status behave as today.
`harness/crates/workspace-core/tests/drift_pins.rs` extracts that block and runs it with `python3`
against synthetic TSV files, like `release_artifact_check.rs`.

### D7. The drift check also runs on a push that changes a reusable workflow

`on.push` with `branches: [main]` and `paths: ['.github/workflows/reusable-*.yml']` is added beside
the schedule and `workflow_dispatch`. The run that follows a reusable-workflow change fails until
the rollout is done, and its issue comment names the command. `drift_pins.rs` asserts the triggers.

## Risks / Trade-offs

- [The drift job makes more API calls: one blob per workflow file, about 130 per run] → It runs
  weekly and on a reusable-workflow push only; the calls are reads with the job's own token.
- [A repin still needs one commit per repository] → The command makes each commit a mechanical
  diff of 40-hex strings; the operator commits in task worktrees and pushes, as today.
- [An operator re-pins a checkout that is behind its `origin/main`] → The command does not fetch.
  The rollout steps in `DEVELOPMENT.md` start each worktree from `origin/main`, and the push fails
  if `origin/main` moved, so a stale base cannot land silently.
- [The workspace's `advisories.yml` is not compared with the Rust form] → Unchanged from today: the
  drift check compares the Rust copies with one another.

## Migration Plan

1. Land the command, the drift change, the tests and the documents in `ratatoskr-workspace`.
2. Run `./ws fleet repin` for every product checkout. Today this changes only the
   `reusable-release-artifact.yml` caller in the `ci.yml` of platform, extractor, telegram,
   knowledge and sites, because the wrappers already pin `d469fb1`. Commit and push each.
3. Dispatch `drift.yml`; it must pass.
4. Refresh the workspace pins and `workspace.lock`.

Rollback: revert the workspace commit. The product re-pin commits are harmless pin raises and can
stay.
