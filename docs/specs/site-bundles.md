# Site bundles

The static bundle that a site repository publishes for a commit, who can deploy it, and how the host stores,
activates and rolls back deploys. Site repositories, `ratatoskr-site-sdk`, Edge and `ratatoskr-sites` share it. The
signed proof is in [site-bundle-provenance](site-bundle-provenance.md).

## The bundle

- A bundle is a tar archive whose root holds `ratatoskr-bundle.json`, valid against `sites/bundle-manifest.v1`.
- The manifest names the site id, the repository, the full commit SHA, the entry document, whether the entry
  fallback is on, and every file with its path, size, SHA-256 and a `hashed` flag for a content-hashed name.
- The archive holds no file that the manifest does not list.
- Every path is relative and in NFC, with no `..`, absolute prefix, symbolic link, hard link or device entry. No path
  starts with `_r/`, which the gateway reserves for forwarding. A path under `.ratatoskr/` is accepted.
- The files together have at most the configured bundle limit, by default 64 MiB.

| Refusal | Code |
|---|---|
| a file that the manifest omits | 422 `sites.bundle.unlisted_file` |
| a file that differs from its digest; the answer names the path | 422 `sites.bundle.digest_mismatch` |
| an unsafe path or a link | 422 `sites.bundle.unsafe_path` |
| a path under `_r/` | 422 `sites.bundle.reserved_path` |
| a manifest of another site | 422 `sites.bundle.site_mismatch` |
| over the bundle limit | 413 `sites.bundle.too_large` |

The path rules of an entry are checked before any byte of that file is written. A refused bundle leaves nothing
stored.

Tests: `crates/deploys/tests/receipt.rs` in `ratatoskr-sites`, `crates/sites-contracts/tests/bundle_manifest.rs` in
`ratatoskr-contracts`.

## Publishing

- The reusable workflow `reusable-site-bundle.yml` of `ratatoskr-site-sdk` publishes one OCI artifact for a commit:
  the tag `sha-<full commit SHA>`, the type `application/vnd.ratatoskr.site-bundle.v1`, and a build-provenance
  attestation that binds its digest to the repository, the workflow and the commit.
- A published tag never moves to another digest. A second run for the commit keeps the tag and reports that the
  artifact exists.
- The step fails and publishes nothing when the manifest names a commit other than the one that is built.

Tests: `tests/bundle-workflow.test.ts`, `tests/bundle-manifest.test.ts` in `ratatoskr-site-sdk`.

## The deploy command

- `ratatoskr-site deploy` pulls the artifact, verifies its attestation against the site repository, and checks every
  file against the manifest, on the machine where it runs, before it sends any request. It refuses a bundle whose
  manifest names another site than the command. A failed check exits non-zero and names the check.
- It sends only `commit`, `artifact_sha256` and `attestation_bundle`, as JSON. These checks help the user early; they
  are no authority, because the server verifies again.

Tests: `tests/deploy.test.ts`, `tests/deploy-provenance.test.ts` in `ratatoskr-site-sdk`.

## Who can deploy

- `POST /v1/sites/{site}/deploys` and `POST /v1/sites/{site}/deploys/{commit}/activate` have the class `deploy`
  ([site-route-classes](site-route-classes.md)). The sites service stores or activates only for a site that its
  approval projection marks as approved. Any other site is 404 `sites.site_not_found`.
- A `site_deployer` device is paired only through a pairing code with the expected kind `site_deployer` and exactly
  one site id, created by a primary session with the live `platform.owner` grant. A code of this kind without a site
  is refused and not created.
- The owner lists and revokes the device like any other device. After a revocation its refresh token gives no
  session.

Tests: `crates/public-api/tests/sites_deploy_routes.rs`, `crates/public-api/tests/site_deployer_codes.rs`,
`crates/identity/tests/site_deployer_pairing.rs` in `ratatoskr-platform`.

## Storing and activating

- A deploy is idempotent on the site id, the commit and the verified artifact digest. Every retry verifies the proof
  again. The same identity returns the stored deploy and leaves its proof record as it is. Another digest for a
  stored commit is 409 `sites.bundle.conflict`.
- Activation makes a stored deploy the current one in one atomic step. A request sees the complete previous deploy or
  the complete new one, never a mix.
- The replaced deploy becomes `previous` and stays stored. Activating it again is the rollback: it needs no download
  and no outbound request.
- Activation needs the server-written proof record of the deploy to match the approved repository and the current
  policy. A deploy directory without that record never activates.
- The service keeps the current deploy, the previous one, and other recent deploys up to the retention count, by
  default 5 with both included. An activation removes the oldest ones beyond it, never the current or the previous
  deploy. A deploy stored after the last activation is kept until the next one.

Tests: `crates/deploys/tests/unit/activation.rs`, `services/sites/tests/deploy_routes.rs` in `ratatoskr-sites`.
