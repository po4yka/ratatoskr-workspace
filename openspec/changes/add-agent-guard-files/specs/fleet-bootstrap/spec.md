# Fleet Bootstrap Specification

## MODIFIED Requirements

### Requirement: A joining repository receives the shared fleet files byte for byte

`ws fleet init <target-dir>` SHALL copy, from the committed tree of the source repository, every path that `drift.yml` requires to be one blob across the fleet and that is not repository-specific: `.github/workflows/fleet.yml`, `.github/workflows/zizmor.yml`, `.github/workflows/openspec.yml`, `.github/workflows/dependabot-automerge.yml`, `.githooks/pre-commit`, `.gitattributes`, `.editorconfig`, `LICENSE`, the assistant guard files `.claude/settings.json`, `.codex/rules/git-safety.rules` and `opencode.json`, and every path under the prefixes `openspec init` generates. Each copy SHALL have the source blob's exact bytes, a `100755` blob SHALL be written executable, and a symbolic link SHALL be written as a symbolic link with the same target. Uncommitted source content SHALL NOT be copied.

#### Scenario: Shared and generated files arrive identical

- **WHEN** `harness/crates/workspace-core/tests/fleet.rs::rust_target_receives_every_shared_generated_and_rust_file` runs the command against an empty Rust target
- **THEN** each shared and generated path in the target has the source blob's bytes, `.githooks/pre-commit` is executable, and a file outside the fleet set is not copied

#### Scenario: Only committed content is copied

- **WHEN** `fleet.rs::only_committed_content_is_copied` edits a fleet file and adds an untracked skill in the source after its commit
- **THEN** the target receives the committed bytes and not the untracked skill

#### Scenario: A file the source lacks is reported

- **WHEN** `fleet.rs::absent_source_files_are_reported` uses a source without `dependabot-automerge.yml`
- **THEN** the command succeeds and reports that path as absent from the source
