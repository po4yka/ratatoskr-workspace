# Proposal

## Why

The instructions that every coding assistant loads have grown past the size at which they work.
`AGENTS.md` had 113 to 697 lines per repository, and most had more than 400. Claude Code's
documentation warns of lower adherence above 200 lines, and Codex stops reading project instructions
at 32 KiB, which cut the end off `ratatoskr-web/AGENTS.md` (34,283 bytes). Several files also stated
a phase that ended months ago, and an assistant follows a stale statement literally.

The rules that protect work Git cannot restore existed only as prose. Prose can be missed. Each of
the three assistants can refuse a command, and no repository used that.

## What Changes

- Three guard files, byte-identical in all 22 repositories, make Claude Code
  (`.claude/settings.json`), Codex (`.codex/rules/git-safety.rules`) and OpenCode (`opencode.json`)
  refuse the common spellings of commands that destroy uncommitted or published work, and refuse an
  edit below the workspace's `repos/`.
- `drift.yml` compares the three files across the fleet, and `ws fleet init` gives them to a joining
  repository. A test keeps the three lists in agreement.
- Every `AGENTS.md` is rewritten to at most 200 lines: what an assistant cannot learn from the code,
  with the reason for each rule. Detailed rules for one subsystem move to
  `docs/ENGINEERING_RULES.md` of the same repository, which `AGENTS.md` links to by topic.
- `docs/AGENT_HARNESS.md` in the workspace states how the instructions, the skills, the guard files
  and the gates divide the work, and cites the vendor guidance behind each choice.
- Status claims that contradict the tree are corrected in the documents of each repository.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `fleet-bootstrap`: a joining repository also receives the three guard files.
- `fleet-ci`: the drift check compares the three guard files, and the three refuse the same commands.

## Impact

- Repositories, in order: the 21 product repositories, in any order between them, because each commit
  stands alone; then `ratatoskr-workspace`. The workspace lands last because its `drift.yml` fails on
  a repository without the files.
- Outside this change: `CLAUDE.md`, the vendored skills, the files `openspec init` generates, the
  reusable workflows and their pins, product code, and any hook that runs tests at the end of a turn.
- No secret, token or product behaviour changes.
- Rollback: revert the commit of the repository in question. Revert the workspace commit first when
  the guard files are removed from the whole fleet.
