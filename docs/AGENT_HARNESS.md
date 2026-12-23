# Agent harness

> Status: Implemented
> Last reviewed: 2026-12-23

This document says how the instructions, the skills, the guard files and the gates of the fleet divide
the work, and which published guidance each choice follows. Read it before you change an `AGENTS.md`,
a guard file or a skill, or before you add a hook.

## What each layer does

| Layer | Files | What belongs there |
|---|---|---|
| Instructions | `AGENTS.md`, and `CLAUDE.md`, which imports it | What an assistant cannot learn from the code: ownership, invariants, decisions, traps, exact commands, completion criteria |
| Detailed rules | `docs/ENGINEERING_RULES.md` and the other documents that `AGENTS.md` links to | Rules for one subsystem, read when a task touches it |
| Procedures | `.agents/skills/`, linked from `.claude/skills/` | A workflow or a reference sheet, opened when its description matches |
| Specs | `docs/specs/` | How the system behaves today, in plain prose |
| Plans | `docs/plans/` | The work in motion, one page each, deleted when the work is done |
| Guards | `.claude/settings.json`, `.codex/rules/git-safety.rules`, `opencode.json` | A refusal of commands that destroy work Git cannot restore |
| Gates | `DEVELOPMENT.md`, `.github/workflows/`, the branch ruleset | Everything a tool can decide. `QUALITY_GATES.md` describes them |

A rule belongs to the lowest layer that can hold it. If a gate checks it, `AGENTS.md` does not repeat
it. If only one subsystem needs it, a document holds it and `AGENTS.md` says when to read that
document.

## How to write an instruction

- Every line of `AGENTS.md` loads on every task. The limit here is 200 lines. Claude Code's
  documentation warns of lower adherence above that size, and Codex stops reading at 32 KiB.
- State the goal, the reason and the check. Prescribe steps only where the order or the completeness
  matters.
- Give a rule its scope and its reason. If it has an exception, write the exception into the rule.
  Current models apply a bare "never" too widely.
- Do not use capital letters for emphasis, and do not ask a model to be extra careful or to think
  hard. Anthropic measured about 11% more cost per task from one such sentence. The effort setting
  is the control for depth.
- Delete a statement about the present when it stops being true. An assistant follows a stale sentence
  as literally as a current one. Status belongs in `README.md`. `AGENTS.md` holds only the rules of
  `Development status`, which bind until the owner changes them.
- Before you add a rule after a mistake, ask whether a test, a lint or a guard can catch the mistake.

The sections `Working agreements`, `Development status` and `How a change starts` have the same text in
every product repository, and `Rust skills` has the same text in each one whose stack is Rust, because
Codex and OpenCode do not follow an import. Change one of them in all repositories in one rollout. The
workspace differs in two paragraphs: it holds the
specs that several repositories share, and it vendors the HTML skills.

Do not add a second planning flow, a second copy of a skill for another assistant, or a skill whose
advice `AGENTS.md` or a linter already gives. Claude Code reads `.claude/skills/`, Codex reads
`.agents/skills/`, and OpenCode reads both, so one copy and one link serve all three. No repository
configures an MCP server today.

## Verification, delegation and autonomy

- **Verification has a budget.** The changed tests run once, and the full gate runs once at the end.
  Current models check their own work, and a harness that forces more checks adds cost without a
  better result. A hard-to-reproduce bug, a schema, concurrency or a security boundary gets more.
- **No hook runs the gate when an assistant stops.** Most gates here need PostgreSQL, NATS, Gradle or
  Xcode, so such a hook would start them on every turn. CI is the control.
- **Delegation is a choice.** A subagent pays for itself on independent parallel work or on a review
  with a fresh context. No instruction requires one, and a review stops after two rounds.
- **A report is evidence.** Models defer to other agents too easily, so `AGENTS.md` asks each one to
  check a claim against the code.
- **Approval names an action.** Work inside a worktree needs none. A push, a merge, a live host or a
  provider account needs an explicit request, and the approval covers only that action.

For a task that runs longer than one session, keep the state in files and not in the conversation: the
plan in `docs/plans/`, the changeset, and small commits. A new session starts from those.

## The guard files

The three files refuse the same list for the three assistants, and they are byte-identical in all 22
repositories. `drift.yml` compares them, `ws fleet init` copies them to a joining repository, and
`harness/crates/workspace-core/tests/agent_guards.rs` keeps the lists in agreement.

| Refused | Why | Do this instead |
|---|---|---|
| `git push --force`, `-f`, `--mirror` | Rewrites published history | A new commit. The owner runs an agreed force-push |
| `git reset --hard`, `git clean`, `git checkout .`, `git restore .` | Discards uncommitted or untracked work, perhaps not yours | Commit or `git stash push`, or restore one named file |
| `git stash drop`, `git stash clear` | Deletes work that no branch holds | Leave the stash and report it |
| `git branch -D`, `git worktree remove --force` | Skips the check that the work is merged | `git branch -d`, `git worktree remove` |
| `git tag -d`, `gh release delete`, `gh repo delete` | Removes a published snapshot | Ask the owner |
| `git commit --no-verify` | Skips the hook that finds credentials | Fix what the hook reports |
| `rm` of `.workspaces` | Deletes every task worktree | Remove one worktree |
| Reading `.env` and `.env.*`, except `.env.example` | Puts a secret in a transcript | Read the example |
| Editing below `repos/` | The pinned baselines are read-only. Only the workspace has this directory | A task worktree |

The Codex file holds the entries that a command prefix can express, and no rule for file access.

Limits, stated plainly:

- The rules match the text of a command. `git -C . push --force`, `git push --force-with-lease`, a
  `+` refspec, or a script passes. The files stop a mistake, not an adversary.
- No server-side control stops a force-push. The branch ruleset refuses the deletion of `main`, but it
  has no `non_fast_forward` rule, for the reason in
  [Quality gates](QUALITY_GATES.md#what-the-ruleset-requires-and-what-it-cannot).
- Codex loads project rules only in a trusted project, and OpenAI calls the format experimental.
- `opencode.json` uses the `permission` key, which the published OpenCode schema accepts but marks
  deprecated in favour of `permissions`. Check that the rules still load after an OpenCode upgrade.
- A deny rule cannot be lifted inside a session. That is why an ordinary push and a merge are not on
  the list: the owner does ask for them. An `ask` rule for them would stop an unattended cloud
  session.

Check a change to the files before you commit it:

```bash
cd harness && cargo test -p workspace-core --test agent_guards --locked
codex execpolicy check --rules .codex/rules/git-safety.rules -- git push --force origin main
```

## Review

`AGENTS.md` has a `## Code Review Rules` section in each repository. Codex review reads that heading,
and Claude Code reads the file as part of its instructions, so one text serves both. A finding needs a
file, a line and the state that fails.

## Sources

Read on 2026-12-23. When one of them changes, compare it with this document before you change the
instructions.

- Anthropic: [Getting the most out of Opus 5.6](https://claude.dev/blog/getting-the-most-out-of-opus-5-6/),
  [Unhobbling agent harnesses](https://claude.dev/blog/unhobbling-agent-harnesses/),
  [Rethinking Claude Code best practices](https://claude.dev/blog/rethinking-claude-code-best-practices/)
- Anthropic: [How Claude remembers your project](https://code.claude.com/docs/en/memory),
  [Configure permissions](https://code.claude.com/docs/en/permissions)
- Anthropic prompting guides:
  [Claude Opus 5.6](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-opus-5-6),
  [Claude Fable 5.2](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-fable-5-2)
- OpenAI: [Using GPT-6.3 Astra](https://developers.openai.com/api/docs/guides/latest-model/gpt-6.3-astra.md),
  [Custom instructions with AGENTS.md](https://learn.chatgpt.com/docs/agent-configuration/agents-md),
  [Rules](https://learn.chatgpt.com/docs/agent-configuration/rules),
  [Review GitHub pull requests](https://learn.chatgpt.com/docs/third-party/github)
- OpenCode: [Permissions](https://opencode.ai/docs/permissions)
