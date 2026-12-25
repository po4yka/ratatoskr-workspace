# Site content delivery

The anonymous Content Delivery API: how anyone, and every site page, reads the current release of a site through
Edge, how long an answer can be cached, how requests are limited, and what the site SDK generates from the
contract. Edge applies the limits and `ratatoskr-sites` answers.

## Routes

Each route accepts `GET` and `HEAD` and belongs to the public part of the class `site-origin`
([site-route-classes](site-route-classes.md)).

| Route below `/v1/sites/{site}/content/` | Answer | Capability |
|---|---|---|
| `release` | the current `sites/release.v1` document | `pages.read` |
| `pages/{slug}` | one `sites/page.v1` | `pages.read` |
| `assets/{sha256}` | the bytes of one asset, with its media type | `assets.read` |
| `search` | search over the current release | `search.publication` |

- Another method is refused by Edge with 405 and the contract error envelope, and never reaches the sites service.
- Only the current release is served. A page or asset outside it is 404 `sites.page_not_found` or
  `sites.asset_not_found`, also when an earlier release held it.
- The sites service filters the release by the effective publications of the site
  ([site-manifest](site-manifest.md)) on each request, so a removed publication stops before the next build.

Tests: `services/sites/tests/delivery.rs` in `ratatoskr-sites`.

## Anonymous and the same for everyone

- A request needs no credential. Edge reads no cookie and no `Authorization` header, forwards neither, and mints
  only an anonymous claim with a correlation id.
- The answer never carries `Set-Cookie`. Status, headers (apart from the date and the correlation id) and body
  are the same without a credential, with an invalid one and with a valid owner credential.

## Absence

- A missing site, an unapproved site, a withdrawn site, and a public capability outside the effective set all get
  the same status, headers and body: 404 `sites.site_not_found`.
- The sites service decides this from memory, through one code path that reads no database row, so its timing does
  not tell the cases apart. Edge decides first from the approval row, and asks the sites service for the active
  manifest only when the site is approved.

## Caching

| Route | `Cache-Control` | `ETag` |
|---|---|---|
| release, page, search | `public, max-age=60` at most | changes with the release and with the effective publications |
| asset | `public, max-age=3600` at most | the digest of the asset |

- A matching `If-None-Match` is answered with 304 and no body.
- Refusals and failures are `no-store`.
- A withdrawal therefore stops all public content within 3600 seconds, also in a shared cache.
  `docs/OWNER_GUIDE.md` in `ratatoskr-sites` tells the owner so.

## Rate limits

- Edge applies two token buckets before it does any other work for a public request: 120 requests a minute for
  each client across every site, and 1200 requests a minute for each site.
- The client is the value of `X-Ratatoskr-Client-IP`. Edge trusts that header only from the gateway
  ([site-gateway](site-gateway.md)).
- A request over either limit is 429 with the contract fault and `Retry-After`, and never reaches the sites
  service.

Tests: `crates/public-api/tests/public_route_class.rs` in `ratatoskr-platform`.

## Search

- Search returns only pages of the current release: slug, title and a snippet of at most 300 Unicode scalar
  values, in descending relevance, with ties in the order of the slug. The body also has `has_more`.
- The index is built from the release itself. It never reads Knowledge or a note outside the release.
- `q` has 1 to 256 Unicode scalar values, `limit` is 1 to 50 (default 10) and `offset` is 0 or more. Any other
  value is 400 `sites.request.invalid` before a search runs.

Tests: `services/sites/tests/search.rs` in `ratatoskr-sites`.

## Site SDK

- `@po4yka/ratatoskr-site-sdk` has a typed client for every route above. Its types are generated from
  `sites/release.v1`, `sites/page.v1` and `openapi/content-delivery.json` of `ratatoskr-sites`, which the SDK pins
  with a digest lock.
- The SDK check fails and names the file when the committed generated code differs from a fresh generation.
- The starter template builds with no code change and renders a release that the API serves, for example the
  contract fixtures `fixtures/sites/release/valid/minimal.json` and `fixtures/sites/page/valid/*.json`.

Tests: `scripts/check-generated.test.ts`, `template/tests/fixture-release.test.ts` in `ratatoskr-site-sdk`.
