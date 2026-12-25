# Release artifacts

What each deployable repository publishes for a commit, so that the host runs a `linux/arm64` binary that CI built,
and a consumer can find it by commit and verify it before it installs it. The deployable repositories publish it, and
[host-provisioning](host-provisioning.md) consumes it.

## Content

- A repository that ships a systemd unit other than a template unit (`*@.service`) publishes one `linux/arm64`
  artifact for every commit that reaches `main`: `ghcr.io/po4yka/<repository>:sha-<full commit SHA>`.
- The artifact holds every binary that an `ExecStart=` of those units names, a `SHA256SUMS` file for the binaries, and
  an SPDX SBOM.
- The SBOM names every crate of the `Cargo.lock` of the commit with its version. It does not say which of them are in a
  binary: the lock file also names what only a test, a build script or another platform uses. An SBOM that lacks a
  crate of the lock file, or a lock file without a crate, fails the workflow before it publishes.
- A binary that a unit starts and the build did not produce, or a built file that no unit starts, fails the workflow
  before it publishes.
- A template unit needs no artifact, because it starts only host programs.
- `ratatoskr-web` ships no unit and no binary. It publishes `ghcr.io/po4yka/ratatoskr-web:sha-<full commit SHA>`
  of the type `application/vnd.ratatoskr.web-bundle.v1` with `web-bundle.tar.gz`, a `SHA256SUMS` file for it and
  an SPDX SBOM. The target ABI and the one workflow below are about binaries, so they do not apply to it.

## Target ABI

- Each binary is built natively on `aarch64` against glibc 2.36, the version of Debian 12, so that it also
  starts on the newer Debian 13 of the host. The workflow reads the ELF
  header and every required `GLIBC_` version. Another machine, or a version newer than `GLIBC_2.36`, fails it.
- The publishing job of a repository starts only after the smoke test of that repository passed on `aarch64` for the
  same commit. That test starts the binary, waits for readiness, sends SIGTERM and expects exit code 0.

## Provenance

- Each artifact has a GitHub build-provenance attestation that binds its digest to the repository, the workflow and
  the commit.
- A published tag never moves to another digest. When the workflow runs again for a commit whose tag exists, it leaves
  the tag and the digest as they are and reports that the artifact exists.
- A consumer runs `gh attestation verify` with `--repo po4yka/<repository>`, `--source-digest <commit>` and
  `--signer-workflow po4yka/ratatoskr-workspace/.github/workflows/reusable-release-artifact.yml`, and then checks every
  binary against `SHA256SUMS`. An artifact that was changed after publication fails one of the two checks.
- The signer of the web bundle is `po4yka/ratatoskr-web/.github/workflows/ci.yml`. `ratatoskr_signer_workflows` in
  `deploy/ansible/group_vars/all/host.yml` names each repository with a signer of its own.

## One workflow

The build, the ABI check, the SBOM with its check, the push and the attestation are one reusable workflow in this repository,
`reusable-release-artifact.yml`. Each deployable repository has exactly one job that calls it, pinned to a full commit
SHA, and copies none of its steps. A missing call, a second call or a moving reference fails the check, which names
the repository.

## Template units start no built binary

A template unit has no release artifact, so it can start only host programs. The check reads `ExecStart=`,
`ExecStartPre=`, `ExecStartPost=`, `ExecCondition=`, `ExecReload=`, `ExecStop=` and `ExecStopPost=` of every pinned
`*@.service`, and refuses what it cannot read. A failure names the repository, the unit and the program.

- The allowed programs, by exact path, are `/usr/bin/ob`, `/bin/rm`, and `/bin/sh` with `-c`. A bare name, a path such
  as `/usr/local/bin/ratatoskr-notes`, and a wrapper such as `/usr/bin/timeout`, `/usr/bin/env` or `/bin/bash` are
  refused.
- In a `/bin/sh -c` string, every command word is a dash builtin that starts no other command, `cat`, or an allowed
  program by its exact path. This also holds inside `$(...)`, backticks and a nested `/bin/sh -c`. The command
  after `exec` or `command` follows the same rule. `eval`, `.`, `source` and `trap` are refused.
- `/bin/sh` takes only the options `-c`, `-e`, `-u` and `-x`. The string does not name PATH and holds no process
  substitution and no specifier other than `%i`.
- A command setting holds no backslash, no `$` variable that systemd expands and no `;` word. No line of the unit
  continues on the next line.
- `EnvironmentFile=` and `ExecSearchPath=` are refused. `Environment=` and `PassEnvironment=` may set only `HOME` and
  `XDG_CONFIG_HOME`, so never PATH, ENV, `BASH_ENV`, `NODE_OPTIONS`, `NODE_PATH`, `NODE_ENV` or `LD_PRELOAD`.
- Settings that can put another file at the path of a program are refused: `BindPaths=`, `BindReadOnlyPaths=`,
  `RootDirectory=`, `RootImage=`, `RootImageOptions=`, `MountImages=`, `ExtensionImages=`, `ExtensionDirectories=` and
  `TemporaryFileSystem=`.
- No binary in `services.json` is named `cat` or `node`, because systemd puts `/usr/local/bin` first in PATH and
  `/usr/bin/ob` starts `node` through it.

Tests: `harness/crates/workspace-core/tests/release_artifact_check.rs`,
`harness/crates/workspace-core/tests/release_artifact_callers.rs`.
