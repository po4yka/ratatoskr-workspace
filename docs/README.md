# Workspace documentation

> Status: Proposed  
> Last reviewed: 2026-12-23

- `ARCHITECTURE.md` — target superproject, harness, worktree, integration, and release architecture.
- `REQUIREMENTS.md` — functional and non-functional requirements.
- `DOMAIN.md` — workspace terminology, lifecycle, and invariants.
- `INTERFACES.md` — CLI, MCP, Git, GitHub, child-command, and integration boundaries.
- `DATA_MODEL.md` — manifest, lockfile, changeset, task, and release metadata.
- `THREAT_MODEL.md` — assets, trust boundaries, threats, and mitigations.
- `TESTING.md` — repository-local and workspace-level validation strategy.
- `IMPLEMENTATION_PLAN.md` — ordered vertical slices and Definition of Done.
- `DEPLOYMENT_TARGET.md` — **the one machine everything runs on**, and the storage, supervision, port
  and database contracts that follow from it. `Accepted`, and the first document to change when the
  host does.
- `FIRST_DEPLOYMENT.md` — the steps of the owner for the first deployment: the look at the host, the
  backup, the playbook, the bot, the smoke test and the way back. `Proposed`: nobody has run it yet.
- `QUALITY_GATES.md` — the static analysis, linters, CI and Git hooks that the 22 repositories have,
  the checks that were measured and rejected, why there is no continuous deployment yet, and what
  arrives with the first code. `Implemented`.
- `AGENT_HARNESS.md` — how the instructions, skills, guard files and gates divide the work of the
  coding assistants, what the guard files refuse, and the published guidance behind it. `Implemented`.
- `NOTES_AND_SITES.md` — the target architecture for Obsidian vault connections and independent
  sites, and the shared names that its five changesets use. `Proposed`.
- `specs/` — the behaviour that more than one repository can see, one file per topic. `Implemented`, except
  where a file marks a rule as planned.
- `plans/` — the open cross-repository work, one page each.
- `adr/README.md` — ADR process and decision backlog.

Root documents: `README.md`, `AGENTS.md`, `DEVELOPMENT.md`, and `SECURITY.md`.

`Proposed` describes intended behavior; `Accepted` is approved design; `Implemented` requires code and passing evidence; `Deprecated` is retained for migration/history. Generated references should come from code or `workspace.toml`, not hand-maintained copies.
