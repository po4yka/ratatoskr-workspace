# Design

## Context

Three assistants work in these repositories, and each reads its own configuration format. All three
read `AGENTS.md`, Claude Code through the import in `CLAUDE.md`.

## Decisions

### D1. Deny only what Git cannot restore

The list holds force-push, `git reset --hard`, `git clean`, whole-tree checkout and restore, forced
deletion of a branch, a worktree, a stash or a tag, `--no-verify`, and the deletion of a release or a
repository. An assistant has a safe alternative to each one, and the owner can run the command
directly.

A merge and an ordinary push are not on the list. The owner does ask assistants to publish, a deny
rule cannot be lifted inside a session, and an `ask` rule stalls an unattended cloud session. The
rule in `AGENTS.md` covers them: they need an explicit request.

### D2. A guard, not a boundary

All three formats match command text. `git -C . push --force` or a script passes. The documents say
so, and the prose rule stays in `AGENTS.md`. The branch ruleset refuses the deletion of `main` but has
no `non_fast_forward` rule, so nothing on the server stops a force-push.

### D3. One list in three files, held together by a test

A generator would need a source format, a command and a check for one short list.
`harness/crates/workspace-core/tests/agent_guards.rs` compares the files instead: Claude Code and
OpenCode deny the same patterns, and each example that the Codex rules forbid is also denied there.
Codex matches prefixes only, so it does not catch a flag after other arguments.

### D4. Identical files, including the `repos/` rule

`Edit(/repos/**)` has an effect only in the workspace, because only the workspace has that directory.
Keeping it in every copy keeps the file one blob, which is what `drift.yml` can compare.

### D5. No Stop hook

A hook that runs the gate when an assistant stops would start PostgreSQL, NATS or Gradle on every
turn in most repositories. The vendor guidance also reports that current models check their own work
and that forced verification adds cost. `AGENTS.md` asks for one run of the full gate at the end, and
CI is the control.

### D6. Shared sections are repeated, not linked

Codex and OpenCode do not follow an import, so a rule that every assistant needs has to be in each
`AGENTS.md`. The shared sections are short and have the same text in each product repository.

## Risks

- A Codex rules file is loaded only after the user trusts the project, and OpenAI marks the format
  experimental. `codex execpolicy check` validated this file with version 0.180.0.
- A rule can be lost in a rewrite. Each repository was compared with its previous `AGENTS.md` by a
  reviewer that did not write the new one.
