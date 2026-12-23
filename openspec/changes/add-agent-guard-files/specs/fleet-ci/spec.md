# Fleet CI Specification

## ADDED Requirements

### Requirement: Every assistant refuses the same irreversible commands

The guard files `.claude/settings.json`, `.codex/rules/git-safety.rules` and `opencode.json` SHALL make Claude Code, Codex and OpenCode refuse commands that discard uncommitted work, rewrite or delete published history, or skip the credential hook. Claude Code and OpenCode SHALL deny the same command patterns, and every example command that the Codex rules forbid SHALL be denied by them as well. The guard files SHALL NOT refuse an ordinary push, a commit, or the deletion of a merged branch with `git branch -d`.

#### Scenario: The lists agree
- **WHEN** `agent_guards.rs::claude_code_and_opencode_deny_the_same_commands` and `agent_guards.rs::every_codex_example_is_a_command_claude_code_denies` compare the three files
- **THEN** a pattern that one file has and another lacks fails the test and is named

#### Scenario: Ordinary work stays possible
- **WHEN** `agent_guards.rs::an_ordinary_push_and_a_task_branch_stay_allowed` matches `git push origin main`, `git commit -m x` and `git branch -d topic` against the denied patterns
- **THEN** none of them is denied

## MODIFIED Requirements

### Requirement: Drift between repositories is detected

The workspace `drift.yml` SHALL fail when `fleet.yml`, `zizmor.yml`, `openspec.yml`, `dependabot-automerge.yml` or one of the assistant guard files `.claude/settings.json`, `.codex/rules/git-safety.rules` and `opencode.json` differs by blob between any two repositories; when any reference to a workspace reusable workflow in any fleet repository's `.github/workflows/*.yml` is, at the pinned commit, a different blob from the same file on workspace `main`, or the workspace's wrappers pin fewer than five reusable workflows; and when any discovered `ratatoskr-*` repository other than `ratatoskr-workspace` is not declared in `workspace.toml`.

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

#### Scenario: One guard file differs
- **WHEN** `agent_guards.rs::the_drift_check_reads_and_compares_every_guard_file` reads `.github/workflows/drift.yml`
- **THEN** each guard file is in the set of paths that the job collects and in the set that it requires to be one blob across the fleet
