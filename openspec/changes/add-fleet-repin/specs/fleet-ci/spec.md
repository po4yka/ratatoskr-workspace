# Spec Delta

## MODIFIED Requirements

### Requirement: Shared checks are defined once in the workspace

The `fleet`, `zizmor`, `openspec`, `advisories` and Dependabot auto-merge checks SHALL be defined only in `ratatoskr-workspace/.github/workflows/reusable-{fleet,zizmor,openspec,advisories,dependabot-automerge}.yml`. Every repository SHALL carry the wrappers `fleet.yml`, `zizmor.yml`, `openspec.yml` and `dependabot-automerge.yml`, and every repository with Rust SHALL carry `advisories.yml`. Each wrapper SHALL hold only triggers, concurrency and permissions, and SHALL call its reusable workflow at a pinned 40-hex commit of `ratatoskr-workspace`. The workspace's advisories wrapper SHALL pass `manifest-dir: harness`.

#### Scenario: A wrapper calls the workspace at a commit
- **WHEN** a repository's `fleet.yml`, `zizmor.yml`, `openspec.yml`, `dependabot-automerge.yml` or `advisories.yml` is read
- **THEN** its only job calls `po4yka/ratatoskr-workspace/.github/workflows/reusable-<name>.yml@<sha>` where `<sha>` is 40 hexadecimal characters

#### Scenario: A check is changed once
- **WHEN** a step of a shared check changes
- **THEN** the change is made in the workspace's reusable workflow, and each repository receives it by a commit that `ws fleet repin` produced in its checkout, which raises the wrapper's pinned SHA and changes nothing else

### Requirement: Drift between repositories is detected

The workspace `drift.yml` SHALL fail when `fleet.yml`, `zizmor.yml`, `openspec.yml` or `dependabot-automerge.yml` differs by blob between any two repositories; when any reference to a workspace reusable workflow in any fleet repository's `.github/workflows/*.yml` is, at the pinned commit, a different blob from the same file on workspace `main`, or the workspace's wrappers pin fewer than five reusable workflows; and when any discovered `ratatoskr-*` repository other than `ratatoskr-workspace` is not declared in `workspace.toml`.

#### Scenario: A check fixed in the workspace but not rolled out
- **WHEN** `reusable-fleet.yml` on workspace `main` differs from the blob at the SHA the wrappers pin
- **THEN** the drift job fails and names the file and the pinned SHA

#### Scenario: A stale pin outside the wrappers
- **WHEN** `drift_pins.rs::a_stale_release_artifact_caller_fails_and_names_it` runs the drift check's pin step against a fleet in which one repository's `ci.yml` calls `reusable-release-artifact.yml` at a commit whose blob differs from `main`
- **THEN** the check fails and names that repository, `ci.yml`, `reusable-release-artifact.yml` and the pinned SHA

#### Scenario: A stale pin names its fix
- **WHEN** `drift_pins.rs::a_stale_pin_names_the_repin_command` runs the drift check's pin step against any stale reference
- **THEN** the failure tells the operator to run `ws fleet repin` on the named repository's checkout

#### Scenario: A pin that is not a full SHA is reported
- **WHEN** `drift_pins.rs::a_pin_that_is_not_a_full_sha_is_reported` runs the pin step against a reference pinned to `main`
- **THEN** the check fails and says the reference is not a full 40-hex commit

#### Scenario: A pin that cannot be read is reported, not hidden
- **WHEN** `drift_pins.rs::a_pin_that_cannot_be_read_is_reported_as_unreadable` and `drift_pins.rs::a_reference_to_a_workflow_main_no_longer_has_is_reported` run the pin step against a pinned commit or file that GitHub does not return
- **THEN** the check fails, names the reference, and does not suggest `ws fleet repin`, which cannot fix a failed read

#### Scenario: Fewer than five shared checks are pinned
- **WHEN** `drift_pins.rs::fewer_than_five_workspace_wrapper_pins_fail` runs the pin step without the workspace's `advisories.yml` reference
- **THEN** the check fails and reports that only four reusable workflows are pinned

#### Scenario: Current pins pass
- **WHEN** `drift_pins.rs::current_pins_in_every_repository_pass` runs the drift check's pin step against a fleet whose references all pin commits at which each called file has the `main` blob
- **THEN** the pin step reports no problem, also when the pinned commits differ from one another

#### Scenario: A repository outside the manifest
- **WHEN** a `ratatoskr-*` repository exists on GitHub and no `workspace.toml` entry's remote names it
- **THEN** the drift job fails and names the repository

#### Scenario: One automerge wrapper differs
- **WHEN** `dependabot-automerge.yml` in one repository has a different blob from the rest
- **THEN** the drift job fails and lists the repositories holding each version

## ADDED Requirements

### Requirement: A changed reusable workflow announces its rollout at once

The workspace `drift.yml` SHALL also run on every push to `main` that changes a `.github/workflows/reusable-*.yml` file, in addition to its schedule, so that a reusable workflow change that no repository pins yet is reported on the day it lands.

#### Scenario: A reusable workflow change triggers the drift check
- **WHEN** `drift_pins.rs::drift_runs_on_a_push_that_changes_a_reusable_workflow` reads the triggers of `.github/workflows/drift.yml`
- **THEN** they include a `push` to `main` filtered to `.github/workflows/reusable-*.yml`, and keep the schedule and `workflow_dispatch`
