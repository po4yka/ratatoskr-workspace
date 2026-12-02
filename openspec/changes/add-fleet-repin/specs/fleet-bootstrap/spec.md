# Spec Delta

## ADDED Requirements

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
