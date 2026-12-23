# Tasks

## 1. Guard files in the workspace

- [x] 1.1 Add `.claude/settings.json`, `.codex/rules/git-safety.rules` and `opencode.json` to `SHARED` in `harness/crates/workspace-core/tests/support/fleet.rs`, so `fleet.rs::rust_target_receives_every_shared_generated_and_rust_file` fails because `ws fleet init` does not copy them. Add `harness/crates/workspace-core/tests/agent_guards.rs` with four tests that fail because the files do not exist and `drift.yml` does not read them.
- [x] 1.2 Add the three files, extend `SHARED_FILES` in `harness/crates/workspace-core/src/fleet.rs`, and make `drift.yml` read and compare them. Verify that 1.1 passes.
- [x] 1.3 Check the files with the real assistants in a throwaway repository: `claude -p` refuses five denied actions and runs the allowed ones, `codex execpolicy check` returns `forbidden` and no match as intended, `opencode debug config` loads the rules. No failing test: a check of third-party tools.

## 2. Instructions and documentation

- [x] 2.1 Rewrite the workspace `AGENTS.md`, add `docs/AGENT_HARNESS.md`, and correct `README.md`, `DEVELOPMENT.md`, `docs/README.md`, `docs/IMPLEMENTATION_PLAN.md`, `docs/QUALITY_GATES.md`, `docs/TESTING.md`, `docs/THREAT_MODEL.md`, `docs/ARCHITECTURE.md`, `docs/DEPLOYMENT_TARGET.md` and `openspec/config.yaml`. No failing test: documentation.

## 3. Implementation by repository

The owner authorized direct signed commits to `main` for this work, so each item links the pushed commit instead of a pull request. An item closes after the CI of that commit is green. No item starts from a failing test: they change instructions, assistant configuration and documentation.

- [x] 3.1 `ratatoskr-contracts`: [0298830](https://github.com/po4yka/ratatoskr-contracts/commit/029883052bd9ea7eb3335a2af983dca9ed67a403)
- [x] 3.2 `ratatoskr-platform`: [20a0c66](https://github.com/po4yka/ratatoskr-platform/commit/20a0c66408d4d0da9d94af4b6e252d58c7eb1a10)
- [x] 3.3 `ratatoskr-extractor`: [f563ca4](https://github.com/po4yka/ratatoskr-extractor/commit/f563ca4e9c1deb97abcf32e43bbc49ea54fec720)
- [x] 3.4 `ratatoskr-knowledge`: [254b5cd](https://github.com/po4yka/ratatoskr-knowledge/commit/254b5cd927ed362d7ba7b180e54b3274e7c55fb4)
- [x] 3.5 `ratatoskr-github`: [2158dc9](https://github.com/po4yka/ratatoskr-github/commit/2158dc90eb1018b121b4e752d98952b0a7f6c3af)
- [x] 3.6 `ratatoskr-vault`: [942298f](https://github.com/po4yka/ratatoskr-vault/commit/942298f38e1fe9d95308901f0948b6fd465fad0f)
- [x] 3.7 `ratatoskr-x`: [b83d56a](https://github.com/po4yka/ratatoskr-x/commit/b83d56a6d8af2b56bf7e36082c7b36502569f1af)
- [x] 3.8 `ratatoskr-instagram`: [a1026b9](https://github.com/po4yka/ratatoskr-instagram/commit/a1026b94f74c4fe2eec77c8d4e4a28823853109c)
- [x] 3.9 `ratatoskr-threads`: [a2cf23c](https://github.com/po4yka/ratatoskr-threads/commit/a2cf23c7d4e152f05056d34100d97550f16cbe12)
- [x] 3.10 `ratatoskr-chatgpt`: [bb8d731](https://github.com/po4yka/ratatoskr-chatgpt/commit/bb8d731342d660477a3524865302223099947424)
- [x] 3.11 `ratatoskr-claude`: [2ec857f](https://github.com/po4yka/ratatoskr-claude/commit/2ec857fda111d1f97393b5ff46c63de3da881a7d)
- [x] 3.12 `ratatoskr-telegram`: [4f21c04](https://github.com/po4yka/ratatoskr-telegram/commit/4f21c04d87c4f486b3c91e5e1d61d1f24f18b0e9)
- [x] 3.13 `ratatoskr-channel-digests`: [367beed](https://github.com/po4yka/ratatoskr-channel-digests/commit/367beed4cf37dc9c5d32333141852dd7a694342d)
- [x] 3.14 `ratatoskr-notes`: [b4d91ef](https://github.com/po4yka/ratatoskr-notes/commit/b4d91efc4f945a5f83a18b2da97917fc617d66c0)
- [x] 3.15 `ratatoskr-web`: [b92e1a1](https://github.com/po4yka/ratatoskr-web/commit/b92e1a163ba64aedfcbc6af8eaf2f2e009460885)
- [x] 3.16 `ratatoskr-mobile`: [b280442](https://github.com/po4yka/ratatoskr-mobile/commit/b2804426c4ea921915a94d3f80b27a11f230923b)
- [x] 3.17 `ratatoskr-browser-extension`: [a582885](https://github.com/po4yka/ratatoskr-browser-extension/commit/a58288500ad1cfb88f06d4ebc3f15c766f74973b)
- [x] 3.18 `ratatoskr-export-agent`: [ad571c6](https://github.com/po4yka/ratatoskr-export-agent/commit/ad571c6c2629a487b7b8af96a3632a069e2322ee)
- [x] 3.19 `ratatoskr-obsidian-plugin`: [4e623c6](https://github.com/po4yka/ratatoskr-obsidian-plugin/commit/4e623c6b0d08554e2df34b57c13e958b70d195a0)
- [x] 3.20 `ratatoskr-site-sdk`: [09bba65](https://github.com/po4yka/ratatoskr-site-sdk/commit/09bba65202ffb7628f3fe845faf9e92a769d21af)
- [x] 3.21 `ratatoskr-sites`: [1738ac6](https://github.com/po4yka/ratatoskr-sites/commit/1738ac6d36fbc121d9e5f2ab033d681eba5de663)
- [ ] 3.22 `ratatoskr-workspace`
