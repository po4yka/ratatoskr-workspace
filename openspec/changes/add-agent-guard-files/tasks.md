# Tasks

## 1. Guard files in the workspace

- [x] 1.1 Add `.claude/settings.json`, `.codex/rules/git-safety.rules` and `opencode.json` to `SHARED` in `harness/crates/workspace-core/tests/support/fleet.rs`, so `fleet.rs::rust_target_receives_every_shared_generated_and_rust_file` fails because `ws fleet init` does not copy them. Add `harness/crates/workspace-core/tests/agent_guards.rs` with four tests that fail because the files do not exist and `drift.yml` does not read them.
- [x] 1.2 Add the three files, extend `SHARED_FILES` in `harness/crates/workspace-core/src/fleet.rs`, and make `drift.yml` read and compare them. Verify that 1.1 passes.
- [x] 1.3 Check the files with the real assistants in a throwaway repository: `claude -p` refuses five denied actions and runs the allowed ones, `codex execpolicy check` returns `forbidden` and no match as intended, `opencode debug config` loads the rules. No failing test: a check of third-party tools.

## 2. Instructions and documentation

- [ ] 2.1 Rewrite the workspace `AGENTS.md`, add `docs/AGENT_HARNESS.md`, and correct `README.md`, `DEVELOPMENT.md`, `docs/README.md`, `docs/IMPLEMENTATION_PLAN.md`, `docs/QUALITY_GATES.md`, `docs/TESTING.md`, `docs/THREAT_MODEL.md`, `docs/ARCHITECTURE.md`, `docs/DEPLOYMENT_TARGET.md` and `openspec/config.yaml`. No failing test: documentation.

## 3. Implementation by repository

The owner authorized direct signed commits to `main` for this work, so each item links the pushed commit instead of a pull request. An item closes after the CI of that commit is green. No item starts from a failing test: they change instructions, assistant configuration and documentation.

- [ ] 3.1 `ratatoskr-contracts`
- [ ] 3.2 `ratatoskr-platform`
- [ ] 3.3 `ratatoskr-extractor`
- [ ] 3.4 `ratatoskr-knowledge`
- [ ] 3.5 `ratatoskr-github`
- [ ] 3.6 `ratatoskr-vault`
- [ ] 3.7 `ratatoskr-x`
- [ ] 3.8 `ratatoskr-instagram`
- [ ] 3.9 `ratatoskr-threads`
- [ ] 3.10 `ratatoskr-chatgpt`
- [ ] 3.11 `ratatoskr-claude`
- [ ] 3.12 `ratatoskr-telegram`
- [ ] 3.13 `ratatoskr-channel-digests`
- [ ] 3.14 `ratatoskr-notes`
- [ ] 3.15 `ratatoskr-web`
- [ ] 3.16 `ratatoskr-mobile`
- [ ] 3.17 `ratatoskr-browser-extension`
- [ ] 3.18 `ratatoskr-export-agent`
- [ ] 3.19 `ratatoskr-obsidian-plugin`
- [ ] 3.20 `ratatoskr-site-sdk`
- [ ] 3.21 `ratatoskr-sites`
- [ ] 3.22 `ratatoskr-workspace`
