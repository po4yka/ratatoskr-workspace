# Tasks

## 1. Reference scanner and rewrite (workspace-core)

- [x] 1.1 Add `harness/crates/workspace-core/tests/fleet_repin.rs` with `raises_every_workspace_reference_and_nothing_else`: a fixture checkout whose `fleet.yml` and `ci.yml` call `reusable-fleet.yml` and `reusable-release-artifact.yml` at an old SHA, plus a call to another repository's workflow. Assert both workspace references carry the target SHA, the other call and every other byte are unchanged, and the report lists both changes. Add `src/repin.rs` with a stub `fleet_repin` that changes nothing, so the test compiles; run it and confirm it fails on the assertion about the target and the rewritten files, not on a compile error.
- [x] 1.2 Add the module `harness/crates/workspace-core/src/repin.rs` with the literal-prefix scanner (design D3), the plan type and `fleet_repin`, reusing the git helpers of `fleet.rs`; verify 1.1 passes with `cargo test -p workspace-core --test fleet_repin --locked`.
- [x] 1.3 Add `a_current_checkout_is_reported_and_not_written` and `the_checkout_is_left_uncommitted` to `fleet_repin.rs`; assert the file modification times are unchanged and the report says current, and that the checkout's `HEAD` is unchanged with the files modified in its working tree. Run them and record whether they fail; if they pass on 1.2 already, say so in the commit message instead of forcing a failure.
- [x] 1.4 Make any of 1.3 that failed pass; verify with `cargo test -p workspace-core --test fleet_repin --locked`. (Both 1.3 tests passed on the 1.2 code already: plan-then-write skips current files and the command never runs `git commit`. Nothing to change.)

## 2. Target resolution and refusals

- [x] 2.1 Add `the_workspace_raises_its_own_wrappers_to_head`, `a_target_outside_origin_main_is_refused` and `a_target_with_a_stale_reusable_blob_is_refused` to `fleet_repin.rs`, with a fixture workspace that has an `origin` remote and an `origin/main` ref. Assert the default target is the SHA the workspace wrappers pin, that `--to HEAD` raises the workspace's five wrappers, and that the two refusals return a validation diagnostic naming the commit (and `reusable-zizmor.yml`) with every checkout byte-for-byte unchanged. Run them; they must fail on the assertions about the default target and the refusals.
- [x] 2.2 Implement design D1 and D2 in `repin.rs`; verify 2.1 passes.
- [x] 2.3 Add `a_checkout_with_uncommitted_workflow_changes_is_refused` and `a_wrapper_that_differs_beyond_its_pin_is_refused` (two checkouts, one with a changed line in `zizmor.yml`). Assert the validation diagnostic names the checkout and file, the uncommitted edit is still there, and neither checkout changed. Run them; they must fail on the refusal assertions.
- [x] 2.4 Implement the clean-status check, the identity check of design D5 and the plan-then-write order with atomic writes of design D4; verify 2.3 and every earlier `fleet_repin.rs` test pass.

## 3. Command line

- [x] 3.1 Add `fleet_repin_reports_changes_and_exits_zero` and `fleet_repin_refusal_exits_with_validation_status` to `harness/crates/workspace-cli/tests/commands.rs`, using `ws_at` and fixture checkouts. Assert stdout lists `old -> new` per reference with exit 0, and a refused run exits with the validation status and writes nothing. Run them; they must fail because `ws fleet repin` prints usage.
- [x] 3.2 Add `parse_fleet_repin` and the dispatch for `fleet repin [--to <rev>] <repo-dir>...` in `harness/crates/workspace-cli/src/main.rs`, with the same exit-status mapping as `fleet init`; verify 3.1 passes and `./ws fleet repin --help`-style misuse prints usage.
- [x] 3.3 Document the command and the two-run rollout of design D1 in `DEVELOPMENT.md` and `README.md` (the command list), and replace the "scripted one-line change per repository" text in `docs/QUALITY_GATES.md` (around lines 736-741 and 944-945) with the command. No failing test: documentation. Verify the documented commands match `main.rs`.

## 4. Drift check

- [x] 4.1 Add `harness/crates/workspace-core/tests/drift_pins.rs` with `a_stale_release_artifact_caller_fails_and_names_it`, `a_stale_pin_names_the_repin_command`, `current_pins_in_every_repository_pass` and `drift_runs_on_a_push_that_changes_a_reusable_workflow`. They extract the block between `# BEGIN drift-pins` and `# END drift-pins` from `.github/workflows/drift.yml` and run it with `python3` against synthetic `refs.tsv`, `pins.tsv` and tree files, and read the workflow's triggers. Run them; they must fail because the block and the push trigger do not exist.
- [x] 4.2 Change `.github/workflows/drift.yml` as design D6 and D7 describe: collect every workflow blob from `trees.tsv`, extract the references into `refs.tsv`, read the pinned blobs once per (path, SHA), move the comparison into the marked block, and add the `push` trigger. Verify 4.1 passes, `zizmor` and `actionlint`-free YAML parse succeed locally (`python3 -c 'import yaml'` load), and the snapshot job's `cargo test` passes.
- [x] 4.3 Update `docs/QUALITY_GATES.md`'s drift table (around line 1130) for the wider pin check and the push trigger. No failing test: documentation.

## 5. Integration check in the workspace

- [x] 5.1 Run the full harness gate locally (`cargo fmt --check`, `cargo clippy --workspace --all-targets --all-features --locked -- -D warnings`, `cargo test --workspace --all-features --locked`, `./ws lock check`, `./ws doctor`) and `openspec validate add-fleet-repin --strict` with the CI's OpenSpec version; record each exit code.
- [x] 5.2 Run `./ws fleet repin` against a fresh checkout of every product repository (read-only dry use: inspect the plan; the edits are kept for 6.2) and verify that it plans changes only for the `reusable-release-artifact.yml` callers of platform, extractor, telegram, knowledge and sites, and reports the other sixteen as current.

## 5a. Findings of the independent review

The review of groups 1 to 5 found one major and several minor defects. Each fix is a pair.

- [x] 5a.1 Add the failing tests `drift_pins.rs::a_pin_that_cannot_be_read_is_reported_as_unreadable`, `a_reference_to_a_workflow_main_no_longer_has_is_reported` and `a_pin_that_is_not_a_full_sha_is_reported` (they failed: no such problem was printed), `fewer_than_five_workspace_wrapper_pins_fail` (it passed: the rule existed and only lacked a test), and `fleet_repin.rs::a_target_other_than_the_workspace_pin_is_refused_with_its_reason` and `a_pinned_baseline_submodule_is_refused` (they failed: wrong message, and no refusal).
- [x] 5a.2 Fix them: in `drift.yml`, record an unreadable pin instead of letting `gh api` output a broken row (the major finding), report a non-40-hex ref and an unreadable pin separately from a stale one; in `repin.rs`, refuse a checkout under `repos/`, explain a refusal that is only a pin mismatch, name the files already rewritten when a write fails, and remove the temporary file on failure. Verify `drift_pins.rs` 8/8, `fleet_repin.rs` 10/10, clippy, actionlint and zizmor.

## 6. Implementation by repository

The owner authorized direct signed commits to `main` for this work, so each item links the pushed commit instead of a pull request, and closes only after that commit's CI is green.

- [x] 6.1 `ratatoskr-workspace`: groups 1 to 5 pushed to `main`; `drift.yml` dispatched after step 6.2 and green. Links: [379c0a4](https://github.com/po4yka/ratatoskr-workspace/commit/379c0a4), drift run [46851349693](https://github.com/po4yka/ratatoskr-workspace/actions/runs/46851349693) ("every shared file is identical across the fleet").
- [x] 6.2 `ratatoskr-platform`, `ratatoskr-extractor`, `ratatoskr-telegram`, `ratatoskr-knowledge`, `ratatoskr-sites`: one commit each made by `./ws fleet repin` in a task worktree from `origin/main`, changing only the `reusable-release-artifact.yml` pin in `ci.yml`; CI green, including `linux/arm64 artifact` and `release-artifact`. Links: [platform 498a386](https://github.com/po4yka/ratatoskr-platform/commit/498a386), [extractor 772775b](https://github.com/po4yka/ratatoskr-extractor/commit/772775b), [telegram 8ada81b](https://github.com/po4yka/ratatoskr-telegram/commit/8ada81b), [knowledge adab8b0](https://github.com/po4yka/ratatoskr-knowledge/commit/adab8b0), [sites b2181d3](https://github.com/po4yka/ratatoskr-sites/commit/b2181d3). The telegram `gate` failed once in `sender_delivers_one_chat_fifo_under_concurrency` (chat A out of order) and passed on the re-run; the pin change cannot reach that test.
- [x] 6.3 `ratatoskr-workspace`: submodule pins and `workspace.lock` refreshed, snapshot test pins updated, `workspace snapshot` green. Link: [6dbe3a7](https://github.com/po4yka/ratatoskr-workspace/commit/6dbe3a7).

## Workflow follow-up

- Archive the change with `/opsx:archive` after 6.3, so the deltas fold into `openspec/specs/fleet-bootstrap` and `openspec/specs/fleet-ci`.
