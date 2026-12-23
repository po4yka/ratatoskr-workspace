# Site bundle provenance

Why a stored or active bundle can come only from the repository that the owner approved and from the pinned build
workflow. `ratatoskr-sites` verifies the proof itself, so the right to deploy never replaces it.

## The approval binds one repository

- The site manifest names one GitHub repository and its immutable numeric id. The manifest digest and the approval
  event bind both ([site-manifest](site-manifest.md)). After a change of either, the owner must approve again before
  another deploy is stored or activated.
- A deploy from another repository is refused. So is a valid attestation with the approved name but another
  repository id, because a name can be reused. Neither changes the stored deploys, `current` or `previous`.

## The request

- `POST /v1/sites/{site}/deploys` takes JSON with `commit`, `artifact_sha256` and `attestation_bundle`, at most
  1 MiB. A raw tar archive or a missing proof is refused before anything is stored.
- The deploy authority of [site-route-classes](site-route-classes.md) applies as well. An owner or primary session
  passes the same provenance policy as a deployer device.
- The request cannot choose a host, a URL, a redirect target, a repository path, a credential source or a tag. A
  value of that kind in place of the digest fails before any outbound request.

## What the server verifies before it stores

- The signed attestation binds the actual OCI artifact digest to the approved repository and id, the requested source
  commit, and the allowed workflow at its pinned commit: `reusable-site-bundle.yml` of `ratatoskr-site-sdk`.
- The issuer is GitHub Actions, the predicate is SLSA provenance, and the runner is GitHub-hosted. What the client
  says about its own checks gives no trust.
- The server builds the public GHCR path from the current approval and fetches only by the SHA-256 digest. A tag that
  moves during the deploy changes nothing.
- It checks the digest of the raw OCI manifest, its media type, and that it has exactly one archive layer with the
  expected digest and size. Then the checks of [site-bundles](site-bundles.md) run on every file. No fetched path
  skips them.
- When any check fails, no deploy and no activation state is stored, and no part of a bundle becomes visible.

## The approval can change

- Storage and activation read the approval again. A withdrawal or a new binding during the verification stops both.
- The server writes a proof record beside each stored deploy. Activation, a rollback and a repeated deploy need that
  record to match the current repository binding and the current workflow policy. Otherwise they are refused, and
  `current` and `previous` stay as they are. A stored deploy without a record never becomes current.
- The same site and commit with another artifact digest is a conflict, also under concurrent requests. The stored
  bytes and proof stay.

## Bounds and failures

- One verification and one activation run at a time, each with a deadline of 2 minutes. A second one is
  refused at once and does not wait.
- Metadata and tool output have at most 1 MiB, and the archive at most the bundle limit plus 16 MiB.
- On a timeout, a disconnect of the caller or a stop of the service, the child processes are stopped, the temporary
  files are removed, and the pending work never stores or activates a deploy later.
- A failure never turns the verification off. With no working verifier, every deploy is refused.

| Case | Code |
|---|---|
| the proof is empty or does not verify | 422 `sites.bundle.provenance_invalid` |
| a body that is not valid JSON, or lacks a field | 400 `sites.request.invalid` |
| a content type other than `application/json` | 400 `platform.request.invalid`, from Edge |
| a request over 1 MiB | 413 `sites.bundle.too_large` |
| another artifact for a stored commit, or a changed approval | 409 `sites.bundle.conflict` |
| the site is not approved | 404 `sites.site_not_found` |
| an activation of a commit that is not stored | 404 `sites.bundle.not_found` |
| another verification or activation runs | 429 `sites.verifier.busy` |
| the deadline passed | 504 `sites.verifier.timeout` |
| the verifier or its trust root is unavailable | 503 `sites.verifier.unavailable` |

Tests: `crates/deploys/tests/provenance.rs`, `services/sites/tests/deploy_provenance.rs`,
`services/sites/tests/verifier_readiness.rs` in `ratatoskr-sites`, `integration/tests/site_bundle_real_proof.sh` here.
