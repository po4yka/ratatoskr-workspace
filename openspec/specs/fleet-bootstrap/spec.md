# Fleet Bootstrap Specification

## Purpose
Defines how a repository joining the fleet receives the files every fleet repository must carry identically, and what it is told about the required files it still has to write.

## Requirements

### Requirement: A joining repository receives the shared fleet files byte for byte

`ws fleet init <target-dir>` SHALL copy, from the committed tree of the source repository, every path that `drift.yml` requires to be one blob across the fleet and that is not repository-specific: `.github/workflows/fleet.yml`, `.github/workflows/zizmor.yml`, `.github/workflows/openspec.yml`, `.github/workflows/dependabot-automerge.yml`, `.githooks/pre-commit`, `.gitattributes`, `.editorconfig`, `LICENSE`, and every path under the prefixes `openspec init` generates. Each copy SHALL have the source blob's exact bytes, a `100755` blob SHALL be written executable, and a symbolic link SHALL be written as a symbolic link with the same target. Uncommitted source content SHALL NOT be copied.

#### Scenario: Shared and generated files arrive identical

- **WHEN** `harness/crates/workspace-core/tests/fleet.rs::rust_target_receives_every_shared_generated_and_rust_file` runs the command against an empty Rust target
- **THEN** each shared and generated path in the target has the source blob's bytes, `.githooks/pre-commit` is executable, and a file outside the fleet set is not copied

#### Scenario: Only committed content is copied

- **WHEN** `fleet.rs::only_committed_content_is_copied` edits a fleet file and adds an untracked skill in the source after its commit
- **THEN** the target receives the committed bytes and not the untracked skill

#### Scenario: A file the source lacks is reported

- **WHEN** `fleet.rs::absent_source_files_are_reported` uses a source without `dependabot-automerge.yml`
- **THEN** the command succeeds and reports that path as absent from the source

### Requirement: Class-specific files follow the target's class

A target with a root `Cargo.toml` SHALL be the Rust class and SHALL additionally receive `.github/dependabot.yml`, `skills-lock.json`, `.github/workflows/advisories.yml`, and every vendored skill path under `.agents/skills/` and `.claude/skills/` other than the `openspec init` ones. Any other target SHALL be the non-Rust class and SHALL additionally receive `.github/dependabot.yml` only. A source is the Rust class when its committed tree has a `Cargo.toml` at any depth, the rule `drift.yml` applies. When the classes differ the command SHALL fail, SHALL tell the operator to pass `--from` a fleet repository of the target's class, and SHALL write nothing. `advisories.yml` SHALL be copied only from a source with a root `Cargo.toml`, because `drift.yml` requires one blob only across those; from any other Rust source it SHALL be reported as not copied.

#### Scenario: A Rust target receives the catalogue and its symlinks

- **WHEN** `fleet.rs::rust_target_receives_every_shared_generated_and_rust_file` runs against a target with a root `Cargo.toml`
- **THEN** `skills-lock.json`, `advisories.yml`, `dependabot.yml` and the vendored skills arrive, and `.claude/skills/rust-tdd` is a symbolic link to `../../.agents/skills/rust-tdd`

#### Scenario: A non-Rust target receives no Rust files

- **WHEN** `fleet.rs::non_rust_target_receives_dependabot_but_no_rust_files` runs from a non-Rust source into a target without `Cargo.toml`
- **THEN** `dependabot.yml` arrives and no Rust skill, `skills-lock.json` or `advisories.yml` does

#### Scenario: A source of the other class is refused

- **WHEN** `fleet.rs::class_mismatch_fails_and_writes_nothing` runs from a Rust source into a non-Rust target
- **THEN** the command fails with `fleet.class-mismatch`, the message names `--from`, and the target is unchanged

#### Scenario: The advisory workflow is withheld from a source whose Rust is nested

- **WHEN** `fleet.rs::advisories_are_withheld_from_a_source_with_nested_rust` runs from a source whose only `Cargo.toml` is below the root
- **THEN** every other Rust-class file arrives and `advisories.yml` is reported as not copied

### Requirement: An existing differing file is never replaced silently

Before writing, the command SHALL compare every planned path with the target. An identical file SHALL be left alone. When any path differs in bytes, executable bit or link target, the command SHALL fail with one `fleet.conflict` per path and write nothing, unless `--force` is given, in which case it SHALL replace those files. A directory where a file belongs SHALL be a conflict even with `--force`.

#### Scenario: A conflict stops the run and `--force` resolves it

- **WHEN** `fleet.rs::differing_file_is_a_conflict_unless_forced` runs against a target whose `LICENSE` differs
- **THEN** the run fails naming `LICENSE` and writes no other file, and a second run with `--force` replaces `LICENSE` with the source bytes

#### Scenario: A second run changes nothing

- **WHEN** `fleet.rs::second_run_changes_nothing` runs the command twice
- **THEN** the second run copies no file and reports every planned file unchanged

### Requirement: The operator learns which required files remain

After copying, the command SHALL list each file that `fleet.yml` requires, and a Rust repository additionally needs, that the target still lacks and that cannot be copied because its content is repository-specific: `.gitignore`, `README.md`, `AGENTS.md`, `CLAUDE.md`, `DEVELOPMENT.md`, `SECURITY.md`, `openspec/config.yaml`, `docs/ARCHITECTURE.md`, `docs/REQUIREMENTS.md`, `docs/THREAT_MODEL.md`, `docs/TESTING.md`, `docs/adr/README.md`, and for the Rust class `clippy.toml` and `.github/workflows/ci.yml`.

#### Scenario: Missing hand-written files are listed

- **WHEN** `fleet.rs::hand_written_required_files_are_reported` runs against a Rust target that already has `SECURITY.md`
- **THEN** the report lists `README.md`, `clippy.toml` and `.github/workflows/ci.yml` and does not list `SECURITY.md`

#### Scenario: The command line reports the result

- **WHEN** `harness/crates/workspace-cli/tests/commands.rs::fleet_init_copies_and_reports_missing_files` runs `ws fleet init <target>` from a source workspace root
- **THEN** it exits 0 and prints the copied, absent and still-missing paths, and `fleet_init_conflict_exits_with_validation_status` exits 2 with `fleet.conflict` until `--force` is given

### Requirement: One command raises every pin of a workspace reusable workflow

`ws fleet repin <repo-dir>...` SHALL rewrite, in each given checkout's `.github/workflows/*.yml`, every reference `po4yka/ratatoskr-workspace/.github/workflows/reusable-<name>.yml@<sha>` to the target's 40-hex SHA, and SHALL change no other byte. The target SHALL be the one commit that the workspace's committed wrappers pin, unless `--to <rev>` names another.

#### Scenario: Wrappers and a release-artifact caller are raised

- **WHEN** `fleet_repin.rs::raises_every_workspace_reference_and_nothing_else` runs the command against a checkout whose `fleet.yml` and `ci.yml` call workspace reusable workflows at an older commit
- **THEN** both references carry the target SHA, every other byte of both files is unchanged, a reference to another repository's workflow is unchanged, and the report lists both changes with their old and new pins

#### Scenario: The workspace raises its own wrappers first

- **WHEN** `fleet_repin.rs::the_workspace_raises_its_own_wrappers_to_head` runs `ws fleet repin --to HEAD` against the workspace checkout after a commit that changed `reusable-zizmor.yml`
- **THEN** the workspace's five wrappers pin that commit, and a following run without `--to` against a product checkout uses the same commit as its target

### Requirement: A re-pin reports its edits and commits nothing

The command SHALL report each changed reference as file, reusable workflow, old pin and new pin, SHALL report a checkout with nothing to change as current without writing to it, and SHALL NOT commit or push.

#### Scenario: A current checkout is left alone

- **WHEN** `fleet_repin.rs::a_current_checkout_is_reported_and_not_written` runs the command against a checkout whose references already carry the target SHA
- **THEN** the command succeeds, reports the checkout as current, and does not rewrite any file

#### Scenario: Nothing is committed

- **WHEN** `fleet_repin.rs::the_checkout_is_left_uncommitted` runs the command against a clean git checkout
- **THEN** the checkout's `HEAD` is unchanged and the changed workflow files show as modified in its working tree

### Requirement: A re-pin targets only what workspace main already holds

The command SHALL refuse a target commit that the workspace's `origin/main` does not contain, and SHALL refuse a target at which any reusable workflow that a given checkout calls is absent or is a different blob from the same file at the workspace `HEAD`. A refused run SHALL write no file in any given checkout and SHALL end with a validation diagnostic, which the command line reports with the validation exit status.

#### Scenario: An unpushed target is refused

- **WHEN** `fleet_repin.rs::a_target_outside_origin_main_is_refused` names with `--to` a workspace commit that `origin/main` does not contain
- **THEN** the run ends with a validation diagnostic that names the commit, and every checkout is byte-for-byte unchanged

#### Scenario: A target with an older reusable workflow is refused

- **WHEN** `fleet_repin.rs::a_target_with_a_stale_reusable_blob_is_refused` names a commit at which `reusable-zizmor.yml` differs from the workspace `HEAD`
- **THEN** the run ends with a validation diagnostic that names `reusable-zizmor.yml` and the commit

### Requirement: A re-pin changes pins only

The command SHALL refuse a checkout under the workspace's `repos/`, SHALL refuse a checkout that has uncommitted changes under `.github/workflows/`, and SHALL refuse a checkout other than the workspace in which `fleet.yml`, `zizmor.yml`, `openspec.yml` or `dependabot-automerge.yml` would, after the re-pin, still differ from the workspace's committed copy of the same file. A refusal of one checkout SHALL leave every given checkout unchanged.

#### Scenario: Local edits are protected

- **WHEN** `fleet_repin.rs::a_checkout_with_uncommitted_workflow_changes_is_refused` runs the command against a checkout with an uncommitted edit to `ci.yml`
- **THEN** the run ends with a validation diagnostic that names the checkout, the edit is still there, and `commands.rs::fleet_repin_refusal_exits_with_validation_status` sees the command line exit with the validation status for the same refusal

#### Scenario: A drifted wrapper is not hidden by a re-pin

- **WHEN** `fleet_repin.rs::a_wrapper_that_differs_beyond_its_pin_is_refused` runs the command against two checkouts, one of whose `zizmor.yml` differs from the workspace copy in a line other than the pin
- **THEN** the run ends with a validation diagnostic that names that checkout and `zizmor.yml`, and neither checkout is changed

#### Scenario: A target the workspace's wrappers do not pin is refused with its reason

- **WHEN** `fleet_repin.rs::a_target_other_than_the_workspace_pin_is_refused_with_its_reason` runs the command with `--to HEAD` against a product checkout while the workspace's wrappers pin an earlier commit
- **THEN** the run ends with a validation diagnostic that tells the operator to re-pin the workspace first, and the checkout is unchanged

#### Scenario: A pinned baseline is refused

- **WHEN** `fleet_repin.rs::a_pinned_baseline_submodule_is_refused` runs the command against a checkout under the workspace's `repos/`
- **THEN** the run ends with a validation diagnostic and the checkout is unchanged
