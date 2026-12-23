# Site manifest

What a site repository asks for, what the owner approves, and the one rule that decides which capabilities,
hostname and publications are in force for a site. `ratatoskr-sites` stores manifests, Platform holds the
approval, and Edge reads both.

## The file

- A site manifest is the TOML file `ratatoskr-site.toml`. It validates against the contract
  `sites/site-manifest.v1`.
- It holds `site_id` (lower-case ASCII letters, digits and `-`, 3 to 40 characters), exactly one `hostname`,
  `publications` (one or more ids) and `capabilities`. Neither list names an item twice.
- The optional `github_repository` object holds only `repository` (the canonical lower-case `owner/name`) and
  `repository_id` (the immutable numeric id, as a string). A legacy manifest can omit it, but the owner cannot
  approve a manifest without it: Edge answers 400 `platform.request.invalid`.
- An unknown key, an unknown capability name or a second hostname is refused with `sites.manifest_invalid`
  (422). The refusal names the key or the value, and the active manifest does not change.

Tests: `crates/manifest/tests/validate.rs` in `ratatoskr-sites`, `tools/contractsc/tests/sites_fixtures.rs` in
`ratatoskr-contracts`.

## Submission

- The sites service stores each valid submission by the SHA-256 of its bytes. The last valid submission of a
  site is its active manifest.
- A submission grants nothing. The content routes of a new site answer 404 `sites.site_not_found` until the
  owner approves it.

## Capabilities

The set is closed, and each name has a fixed audience. The first four are for an anonymous visitor; the other
four work only for a `site_owner` session of the site ([site-owner-session](site-owner-session.md)).

| Capability | Audience | Gives |
|---|---|---|
| `pages.read` | anyone | the pages and the navigation of the current release |
| `assets.read` | anyone | the assets of the current release |
| `search.publication` | anyone | search over the current release only |
| `live.release` | anyone | `release.published` events |
| `draft.read` | site owner | unpublished changes of the site's publications |
| `notes.edit` | site owner | edits of the source notes, and a release request |
| `library.read` | site owner | the owner's library |
| `knowledge.search` | site owner | search across the owner's knowledge |

## Approval

- Platform's `identity.site_approvals` is the only store of site approvals. It holds one row for each site,
  bound to the approved manifest digest.
- Edge itself serves `POST` (approve) and `DELETE` (withdraw) `/v1/sites/{site}/manifest/approval`, only for a
  primary session with `platform.owner`.
- An approval names the digest that it approves. When that is not the digest of the active manifest, the answer
  is 409 `platform.site.manifest_digest_stale`, and nothing changes.
- Two approved sites never have the same hostname. An approval that would give a hostname to a second site
  fails with 409 `platform.site.hostname_taken` and leaves both approvals as they were.
- Each change writes the row and one `evt.platform.site_approval.changed.v1` in one transaction. The event
  carries the site id, the digest, the approved capabilities, the hostname, the GitHub repository binding and
  the state `approved` or `withdrawn`. A repeated approval or withdrawal changes nothing and announces nothing.
- A withdrawal also revokes the live `site_owner` sessions of the site, in the same transaction.

Tests: `crates/public-api/tests/site_approvals.rs` in `ratatoskr-platform`.

## The projection in the sites service

- The sites service consumes the event through the durable `ratatoskr_sites_approvals` and keeps a read
  projection of the last approval of each site. No other input changes the projection.
- It has no approval route: a request such as `POST /internal/sites/{site}/approval` is an unknown route. No
  other table of the sites schema holds an approval.
- After a withdrawal reaches it, every content route of the site answers 404 `sites.site_not_found`.

Tests: `services/sites/tests/manifest_projection.rs` in `ratatoskr-sites`.

## The effective set

This is the only definition of what is in force for a site:

- its capabilities are those of the last approved manifest that the active manifest also declares;
- its publications are those that both manifests name;
- its hostname is the approved one.

So an addition takes effect only after an approval, and a removal stops at once, before any new approval. A
changed hostname and an added publication also wait: no page of the added publication enters a release before
the approval. Without an approval, or after a withdrawal, the set is empty.

A public capability outside the effective set, and any content of a site without an approval or with a withdrawn
one, is 404 `sites.site_not_found` with the same body as for a site id that does not exist.

Tests: `services/sites/tests/effective_set.rs`, `services/sites/tests/route_classes.rs` in `ratatoskr-sites`.
