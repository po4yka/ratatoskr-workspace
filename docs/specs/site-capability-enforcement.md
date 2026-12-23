# Site capability enforcement

How Edge decides whether the caller of a `site-origin` route may use the capability that the route needs.
[site-route-classes](site-route-classes.md) defines the class of each route, and
[site-manifest](site-manifest.md) defines which capabilities a site has.

## One capability for each route

- Each `site-origin` route names exactly one capability of the closed set. Edge refuses to start when a route
  names none, and names the route.
- Edge checks the capability against the effective set of the site before it forwards the request or reads any
  data for it.

| Route below `/v1/sites/{site}/` | Capability |
|---|---|
| `content/release`, `content/pages/{slug}` | `pages.read` |
| `content/assets/{sha256}` | `assets.read` |
| `content/search` | `search.publication` |
| `events` | `live.release` |
| `drafts/pages/{slug}`, `drafts/sources/{source_ref}`, `conflicts/{conflict_id}` | `draft.read` |
| `drafts/sources/{source_ref}/blobs`, `edits` | `notes.edit` |
| `library` | `library.read` |
| `knowledge/search` | `knowledge.search` |

## Refusals

| Case | Answer |
|---|---|
| A public capability, for a site with no approved manifest or a withdrawn approval | 404 `sites.site_not_found` |
| A public capability that the site did not request | 404 `sites.site_not_found`, as for an unknown site |
| An owner-only capability, for an anonymous caller or a session of another site | the unauthenticated error, whatever the manifest and the approval say |
| An owner-only capability outside the effective set, for a `site_owner` session of the site | 403 `edge.capability_not_granted` |
| Edge cannot read the effective set | the retryable unavailable error (503 `edge.upstream_unavailable`) |

- The owner-only capabilities are `draft.read`, `notes.edit`, `library.read` and `knowledge.search`.
- After a withdrawal, a `site_owner` session gets the unauthenticated error, because the withdrawal revoked it.
- The check fails closed on every `site-origin` route and, for a `site_owner` session, on the release route. No
  command is published and no data is read.

Tests: `crates/public-api/tests/site_capabilities.rs` in `ratatoskr-platform`.
