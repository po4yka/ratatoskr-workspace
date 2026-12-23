# Site owner editing

How the owner reads the source of a note on a site, how an edit on the site reaches the vault through the notes
write path, how a conflict comes back, and how a release follows. Every route here needs a `site_owner` session
([site-owner-session](site-owner-session.md)).

## Scope

- A note is in scope while an active publication of the site's effective set selects it now. Each request checks
  this again, also for a note that is not yet in a release.
- A note outside the scope gets the same not-found error as an unknown note, on every route below.
- A `source_ref` is an opaque reference to a note of one site. It appears only in answers to a `site_owner`
  session.

## Reading a draft

With `draft.read`, `GET .../drafts/pages/{slug}` and `GET .../drafts/sources/{source_ref}` return the Markdown
source, the `source_ref` and the current revision hash that the notes service reports for the file.

## Uploading content

- With `notes.edit`, `POST .../drafts/sources/{source_ref}/blobs` sends the new content to the notes transfer
  route of the connection that holds the note, and returns a `BlobRef`, whose owner is the notes service, and the
  content hash. The content has at most 16 MiB.
- Platform never keeps the content. It never writes it to its outbox, its logs or JetStream.

## Editing

- With `notes.edit`, `POST .../edits` takes a `source_ref`, a `base_hash`, the content `BlobRef`, the content hash
  and an idempotency key.
- Edge resolves the `source_ref` through the loopback scope query of the sites service to a connection id and a
  path, opens one operation, returns its id, and publishes one `cmd.notes.file.write_requested.v1` with that
  connection id and path, the `base_hash`, the `BlobRef` and `origin: "site:<site id>"`. For a note outside the
  scope it publishes no command.
- An edit changes only the content of one existing file.
- The owner stream gets `edit.completed` with the new revision hash only after the notes service reports that the
  channel acknowledged the write.
- A repeated edit with the same idempotency key returns the same operation id and publishes no further command.

## Conflicts

- When the `base_hash` is not the current revision, nothing is overwritten. When notes raises a conflict for an
  edit with the origin `site:<site id>`, Edge sends `edit.conflicted`, with the operation id and the conflict id, to
  the owner sessions of that site.
- With `draft.read`, `GET .../conflicts/{conflict_id}` returns the base, current and proposed versions for a file
  in scope. The answer never names the vault path or the connection.
- A new edit whose `base_hash` is the current revision resolves the conflict through the ordinary write path.

## Releases after an edit

- An edit starts no release itself. In a `manual` publication anonymous callers keep the content of the previous
  release until a release is requested, and the owner's draft shows the edited content.
- In an `automatic` publication an edit reaches a release only through the file change that it causes
  ([site-publications](site-publications.md)). Platform publishes no build command for it.
- With `notes.edit`, `POST /v1/sites/{site}/releases` works in both release modes. It needs an `Idempotency-Key`,
  publishes one `cmd.sites.release.build_requested.v1` and returns an operation id. Only Edge produces that
  command. When the build makes a new release, every caller with `live.release` gets `release.published`.

Tests: `crates/public-api/tests/site_edits.rs` in `ratatoskr-platform`, `services/sites/tests/scope.rs`,
`services/sites/tests/drafts.rs` in `ratatoskr-sites`, `integration/run-site-owner-editing.sh` here.
