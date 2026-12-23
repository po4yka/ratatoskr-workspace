# Workspace snapshot

How this repository identifies one compatible state of the whole fleet, and how `ws` verifies it. The repositories
that it pins are in [workspace-fleet-membership](workspace-fleet-membership.md).

## The manifest

- `workspace.toml` has exactly one entry for each product repository: id, path, canonical remote, default branch,
  kind, owner, security class, commands, contracts, integration profiles, digest inputs and dependencies.
- Ids, paths and remotes are unique. A commit never appears in the manifest; an unknown field is an error.
- A duplicate or a missing repository fails the validation, which names every such entry and changes nothing.

## Pins

- The committed gitlink at the declared path is the exact revision of a repository. The manifest never overrides it.
- For each repository the manifest path and remote, the `.gitmodules` entry and the gitlink agree. A mismatch fails
  with the repository id and the values that conflict.
- An initialized submodule at another commit, or with tracked or untracked changes, fails and is named. The check
  never cleans, resets or changes it.

## Dependencies

- Every dependency names a declared repository, a kind and a purpose. The graph of all dependencies has no cycle, so
  one stable order exists with each repository after everything it depends on. `contracts` comes before its consumers.
- An unknown repository fails with its id. A cycle fails with the ids of every repository in it.

## The lock

- `workspace.lock` is generated only from the manifest, `.gitmodules`, the gitlinks and the declared digest inputs at
  the pinned commits. Do not edit it.
- For each repository it records the path, the remote, the default branch, the commit, and the SHA-256 of every
  declared digest input: a contract, a schema, a generated client, a dependency lock or a deployment file. It also
  records the SHA-256 of the manifest and of `.gitmodules`.
- The same inputs give a byte-identical file on every supported host: stable order, and no timestamp, host path,
  credential or other local value.
- `ws lock check` fails when the lock differs from a fresh generation, reports the difference, and never rewrites the
  file.
- A declared input that does not exist at the pinned commit fails the generation, which names the repository and the
  path. So does a path that leaves the repository, a symbolic link or a nested submodule.

## Verification

- `git submodule update --init --recursive` initializes the submodules of a fresh clone. `ws doctor` then checks
  the manifest, the topology, the gitlinks, the state of the submodules, the dependencies, the digests and the lock.
  It needs public repository access only, no credential, and it changes nothing.
- With an uninitialized submodule, `ws doctor` fails, names that exact command, and does no network access or Git
  change of its own.
- CI initializes the pinned submodules and runs `ws lock check` and `ws doctor` on the commit.
  A commit whose snapshot sources disagree, or with a pin that its public remote does not serve, fails and does not
  represent a verified `main`.

Tests: `harness/crates/workspace-core/tests/manifest.rs`, `harness/crates/workspace-core/tests/git_topology.rs`,
`harness/crates/workspace-core/tests/baseline.rs`, `harness/crates/workspace-core/tests/dependencies.rs`,
`harness/crates/workspace-core/tests/digests.rs`, `harness/crates/workspace-core/tests/lock.rs`,
`harness/crates/workspace-cli/tests/commands.rs`, `harness/crates/workspace-cli/tests/ci_contract.rs`,
`harness/crates/workspace-cli/tests/committed_snapshot.rs`.
