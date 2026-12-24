# Site route classes

The class of every route under `/v1/sites`, the guard that Edge applies for each class, and the second check in
the sites service. Every caller of a site route can see the result.

## Every route has one class

- `/v1/sites` itself and every route under `/v1/sites/{site}/` has exactly one class in the route table of Edge.
  Edge refuses to start when a route has none, and names the route.
- A path that no row holds is 404 at Edge. Another method on a known path is 405.

| Route below `/v1/sites` | Class |
|---|---|
| `GET` (the list of sites) | `management` |
| `GET`, `PUT /{site}/manifest` | `management` |
| `POST`, `DELETE /{site}/manifest/approval` | `management`, served by Edge itself |
| `GET`, `PUT`, `DELETE /{site}/publications` and `/{site}/publications/{publication}` | `management` |
| `GET /{site}/releases` | `management` |
| `POST /{site}/sign-in-codes` | `management`, served by Edge itself |
| `POST /{site}/sessions` | `sign-in`, the only route of this class |
| `POST /{site}/releases` | `release`, the only route of this class |
| `POST /{site}/deploys` and `/{site}/deploys/{commit}/activate` | `deploy`, never `management` |
| `GET`, `HEAD /{site}/content/*` | `site-origin`, anonymous part `public` |
| `GET /{site}/events` | `site-origin` |
| `GET /{site}/drafts/pages/{slug}` and `/{site}/drafts/sources/{source_ref}` | `site-origin` |
| `POST /{site}/drafts/sources/{source_ref}/blobs` | `site-origin`, budget class `transfer` |
| `POST /{site}/edits` | `site-origin` |
| `GET /{site}/conflicts/{conflict_id}` | `site-origin` |
| `GET /{site}/library` and `/{site}/knowledge/search` | `site-origin` |

A change that needs another class adds it here.

## Guards

A request that a guard refuses never reaches the sites service.

- **`management`**: only a primary Platform session whose user holds the live `platform.owner` grant. No site
  capability matters. Any other caller, a `site_owner` session included, gets the stable forbidden or
  unauthenticated error.
- **`release`**: the `management` guard, or a `site_owner` session of the same site whose effective set holds
  `notes.edit`. A `site_owner` session without `notes.edit` gets 403 `edge.capability_not_granted`. A session of
  another site counts as no credential. Edge refuses every other caller before it writes a command. An accepted
  request writes one `cmd.sites.release.build_requested.v1`.
- **`deploy`**: the `management` guard, or a registered device of the kind `site_deployer` that was paired for the
  same site. A deployer of another site gets `edge.capability_not_granted`. The forwarded claims name the device
  kind and the site. A `site_deployer` session authenticates on no route of another class.
- **`sign-in`**: an anonymous caller, authenticated only by the code and the PKCE verifier
  ([site-owner-session](site-owner-session.md)).
- **`site-origin`**: one capability for each route
  ([site-capability-enforcement](site-capability-enforcement.md)).

Tests: `crates/public-api/tests/site_route_classes.rs`, `crates/public-api/tests/sites_build_command.rs`,
`crates/public-api/tests/sites_deploy_routes.rs` in `ratatoskr-platform`.

## The sites service checks again

The sites service refuses a request with Edge's anonymous claim on every route outside
`/v1/sites/{site}/content/`, the draft routes included, with 401 `sites.request.unauthenticated` and no data.

A site belongs to one user, and only the sites service knows who that is. The owner grant alone does not open a
site: for another user the sites service answers as for a site that does not exist. Edge compares the user itself only
where it answers without the sites service: the withdrawal of an approval and the sign-in code need the user who
approved the site, and every other caller gets the 404 of a site without an approval.

Tests: `services/sites/tests/route_classes.rs` in `ratatoskr-sites`, `crates/public-api/tests/site_ownership.rs` in
`ratatoskr-platform`.

## The client capability `sites.manage`

- Platform lists `sites.manage` (`Capability::SitesManage`) with the route `/v1/sites` to any signed-in caller
  while the sites route is configured and the database is reachable, and never otherwise. `notes.vaults` works
  the same way.
- It belongs to the web client, which shows its sites section only when it is listed. It is not a site
  capability, no guard above reads it, and the management routes still need the owner grant.

Tests: `crates/public-api/tests/capabilities.rs` in `ratatoskr-platform`.
