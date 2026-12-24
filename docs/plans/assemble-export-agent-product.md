# Export Agent: composed proof and first release

> Deferred by the owner on 2026-12-24 ([close-product-gaps](close-product-gaps.md)). Defects of the agent are fixed there. The
> composed proof and the release below wait.

## Goal

Prove the upload from the Export Agent through Edge to the real ChatGPT and Claude importers in one composed run, then publish the
first notarized release and accept it on a clean Mac. The code is on `main` in Platform, ChatGPT, Claude and the Export
Agent; [export-agent-product-flow.md](../specs/export-agent-product-flow.md) describes it.

## Decisions

- Platform owns the staged upload, and the provider service owns the accepted raw archive. A raw receipt is progress, and only the
  import is terminal. The proof must show both.
- Every service in the profile uses its own bus identity, because an anonymous broker would hide a missing permission.
- The agent starts at login through the user-controlled `SMAppService.mainApp`, without a helper.
- Signing, notarization and the clean-machine run are separate evidence, and none of them stands in for another one.
- Nothing is published without the owner's Apple credentials.

## Open steps

1. Run `integration/run-export-agent-product.sh` on a Mac with Docker, Swift, Go and Keychain access. It was never run. Its
   assertions must cover: a raw receipt is not terminal; a forced interruption of a chunk and a restart of the agent
   keep one operation; both importers give a terminal summary; duplicate bytes create no second import; evidence and logs hold no path, content, digest,
   token or credential. Show once that an assertion fails without the boundary that it tests.
2. Fix only what that run finds. Record the revisions and the teardown in `integration/evidence/XPA-020.md`, which is marked
   superseded today, and in `changesets/XPA-020-export-agent-product.yaml`.
3. Owner: set the secrets `APPLE_DEVELOPER_ID_APPLICATION_P12_BASE64`,
   `APPLE_DEVELOPER_ID_APPLICATION_P12_PASSWORD`, `APPLE_NOTARY_KEY_ID`, `APPLE_NOTARY_ISSUER_ID` and
   `APPLE_NOTARY_PRIVATE_KEY_BASE64`, and run the `distribution` workflow of `ratatoskr-export-agent` for an annotated tag
   on the proven revision.
4. Owner: accept the published ZIP on a clean Mac with `scripts/distribution/clean-machine-acceptance.sh` of
   `ratatoskr-export-agent`. Record the workflow URL, the source commit, the notary submission, the ZIP digest, the release URL and the
   results.
5. Search the final diffs and artifacts for credentials, Apple material, personal exports, paths, content or full digests in logs,
   wider macOS entitlements, an anonymous broker, a fixed access token, a terminal report for a raw receipt and the stale port `9084`.
6. Run the full gate of Platform, ChatGPT, Claude and the Export Agent at the recorded commits, and confirm that the pins of this
   workspace name them. Then set the changeset to `complete`. Without the Apple credentials or a clean Mac the release stays open, and
   nothing is published.

## Check

The composed run passes on pinned revisions, `integration/tests/export_agent_product_profile_test.sh` passes, and the releases page shows the
accepted version with its ZIP and checksum.
