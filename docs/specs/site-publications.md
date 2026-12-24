# Site publications

How a publication selects notes from a vault connection, how `ratatoskr-sites` builds an immutable release from
them, when a build starts, and what happens when the vault connection goes away. The owner, Edge and every
reader of a site can see the result. What a release must never contain is in
[site-release-privacy](site-release-privacy.md).

## Publications

- A publication belongs to exactly one site and selects from exactly one vault connection. Several
  publications, of one site or of different sites, can select from the same connection.
- It has a mode (`all` or `flagged`), a release mode (`automatic` or `manual`), included and excluded folders,
  included tags and an extra frontmatter allowlist.

## Selection

For each Markdown file the first rule that matches decides:

1. An excluded folder excludes the file, also when its frontmatter has `publish: true`.
2. When included folders are named, a file outside them is excluded, also with `publish: true`.
3. `publish: false` excludes, also when the file has an included tag.
4. A `publish` list that does not name the site excludes. So does any other value that is not `true` and does
   not name the site. An empty value counts as no key.
5. `publish: true`, or a `publish` value that names the site, includes.
6. An included tag includes.
7. The mode `all` includes, and the mode `flagged` excludes.

A file that is not Markdown is never selected by a folder or a tag. It is published only when a published page
uses it. A file under `.obsidian/`, and a file that the vault connection does not index, is never selected, even
when a publication includes that folder.

Tests: `crates/publications/tests/selection.rs` in `ratatoskr-sites`.

## Slugs

- Each page has a slug that is unique in its release: the frontmatter key `slug`, or else a slug from the vault
  path without `.md`. The path is put in Unicode NFC and lower-cased, its Cyrillic letters are transliterated, and
  each run of characters other than ASCII letters, digits and `/` is replaced by one `-`. `Заметка о сети.md`
  gives `zametka-o-seti`. A path of ASCII characters only is never transliterated.
- One table serves Russian, Ukrainian and Belarusian; `docs/specs/sites-releases.md` in `ratatoskr-sites` holds
  it. A character outside the table becomes part of a `-` run.
- When two selected files get the same slug, the build fails with `sites.slug_collision`, which names both files.
  A slug outside the grammar fails with `sites.slug_invalid`. So does a folder or file name that has a non-ASCII
  character and gives no ASCII letter or digit, and the error names the file. The current release stays current.

Tests: `crates/publications/tests/slug.rs` in `ratatoskr-sites`.

## Releases

- The id of a release is the SHA-256 of its canonical release document (`sites/release.v1`). A release never
  changes after it is built: its document and pages still hash to its id after later builds.
- A build with the digest of the current release makes no new release and publishes no event.
- A new release becomes current, and the outbox row of `evt.sites.release.published.v1` is written, in one
  transaction. A reader sees the previous release or the new one, never a mix.
- The event carries the site id, the release id, the publication ids, the page count and the time of
  publication. It never carries a title, a slug, a vault path or page content.

Tests: `services/sites/tests/release_build.rs`, `services/sites/tests/release_switch.rs` in `ratatoskr-sites`.

## When a build starts

- On `cmd.sites.release.build_requested.v1`, which only Edge publishes. The sites service never publishes a
  command.
- For an `automatic` publication that already has a release, after `evt.notes.file.changed.v1` reports a file
  that the publication selects now or selected in the current release. A change to any other file starts no
  build and reports no operation. A `manual` publication ignores file changes.
- As a removal build, in every release mode (next section).
- The first release that contains a publication comes only from the build command, whatever the release mode.
  Without this rule, notes that already carry Obsidian Publish flags would go public before the owner asks.
- A build that no command requested reads a `manual` publication from the current release, not from the vault.
- Changes that arrive while a build of a site runs cause at most one more build of that site after it.

Tests: `services/sites/tests/build_triggers.rs` in `ratatoskr-sites`.

## Removal builds

- When the effective publications of a released site shrink, or a released publication is changed or deleted,
  the service requests a build of the origin `removal`.
- It reads only the files that the current release was built from, applies the publications that stay in the
  effective set, and publishes no note change that the owner did not release.
- A build from the release can only shrink a publication. A released file stays eligible for a publication only
  when that publication published it at release time and its current configuration still selects it.
- So the new release holds no slug or title of a removed publication in the pages that stay, a changed note
  keeps its released text, and a newly excluded folder loses its notes.

Tests: `services/sites/tests/removal_build.rs`, `services/sites/tests/release_narrowing.rs` in `ratatoskr-sites`.

## Operations

- Edge mints each build request as an operation of the kind `sites.release.build`. The sites service reports
  progress and result through `evt.platform.operation.reported.v1`, and Platform applies a report for that kind
  only from `ratatoskr-sites`. A report from any other producer is rejected and changes nothing.
- A build that makes a release ends `succeeded` with the release id in its result. A build that makes no new
  release also succeeds, and names the existing release id.

Tests: `crates/operations/tests/report_authority.rs` in `ratatoskr-platform`.

## Disconnected vaults and withdrawn sites

- On `evt.notes.vault.disconnected.v1`, every publication over that connection becomes `suspended` and does not
  build. A build request that reads a suspended publication fails with `sites.publication_suspended`. The current
  release stays current until the approval is withdrawn.
- A `PUT` of the publication with another vault connection makes it active again.
- A site with a withdrawn approval serves nothing: its content routes answer exactly as for a site that never
  existed. Its releases stay stored. No route deletes a site.

Tests: `services/sites/tests/disconnect.rs` in `ratatoskr-sites`.
