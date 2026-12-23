# ADR-0013: Specs and plans are plain markdown

> Status: Accepted  
> Date: 2026-12-23  
> Supersedes: [ADR-0008](0008-openspec-and-test-first.md), except its test-first rule

## Context

ADR-0008 made OpenSpec the planning layer of the fleet. After four months the owner asked for a simpler
and less formal way to write specs. On the day of the decision the 22 repositories held:

| What | Amount |
|---|---|
| Specs | 274 files, about 23,000 lines |
| Archived changes | 239, about 59,000 lines |
| Changes that were not archived | 126, of which 109 had every task ticked |
| Generated skill and command files | 31 per repository, the same six skills in three copies |

The 109 finished changes show the main cost. Their behaviour had shipped, and the specs did not say so,
because folding a change into the specs was a separate step with strict rules about order and matching
headers. The gate checked the form of the files, and could not see that they were behind the code.

## Decision

- `docs/specs/<topic>.md` says in plain prose how the system behaves today. It changes in the same commit
  as the behaviour.
- `docs/plans/<name>.md` is a plan of at most one page for work in motion: goal, decisions with reasons,
  steps, check. The commit that finishes the work deletes it.
- Neither has a template, a generator or a validator. `AGENTS.md` states the rule in every repository.
- Behaviour that more than one repository can see stays in this repository, in `docs/specs/`.
- The test-first rule of ADR-0008 stays. It lives in `AGENTS.md`.
- Changesets do not change. They still record the order, the rollback and the evidence of
  cross-repository work.

The finished changes were folded into the specs first. Then every spec was moved and shortened, and a
second reader compared each one with the old text and with the code. Open tasks
that still described real work became plans. Tasks that were done in the code, or that only served
OpenSpec, did not.

## Consequences

- CI no longer refuses a change that was closed with an open task, and nothing checks the form of a spec.
  Review is the control for both.
- No Node package, per-machine store registration or generated file is needed to plan a change.
- `openspec / specs` has to leave the required checks of the 22 rulesets. Until the owner removes it, a pull
  request cannot merge, because no workflow produces that check.
- The old files are in Git. Commit `238d0f1` of this repository holds them:
  `git show 238d0f1:openspec/...`. Older changesets and evidence name `openspec/` paths, and those records
  stay as they were written.

## Alternatives

- **Keep OpenSpec and only remove the duplicate generated files.** It was in progress when the owner
  decided. It leaves the strict format and the separate archive step, which were the complaint.
- **Delete the specs and rely on code and tests.** Rejected by the owner: a contract that several
  repositories share would have no readable description.
- **Move the specs without shortening them.** Rejected by the owner: it keeps the formal style.
