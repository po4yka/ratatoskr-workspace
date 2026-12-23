# Notes device channels

How the Obsidian plugin (`plugin`) and the macOS export agent (`cli`) send vault changes to `ratatoskr-notes`
through Edge, how they catch up after a gap, and what a browser or site session may do on the same routes.

## Who may send

- The plugin pairs through Platform as a device of kind `obsidian_plugin`. The `cli` channel uses the registered
  device of `ratatoskr-export-agent`, kind `export_agent`.
- Edge authenticates the device and forwards a minted claim with the owner, the device id and the device kind. No
  identity header of the client passes. Edge does not decide which connection a device may use; notes does.
- A `plugin` or `cli` connection records the device that created it and takes changes only from that device. For a
  vault on several devices, the refusal points the owner to Obsidian Sync.
- The plugin keeps its credential, and every token from it, in storage that the operating system protects. It
  never writes them into the vault folder, also not into its own `data.json`.

| Request | Answer |
|---|---|
| for a connection of another owner | 404 `notes.connection.not_found` |
| for a connection that failed | 404 `notes.connection.not_found` |
| from the own device of a removed connection | 410 `notes.connection.removed`; the device does not retry |
| from a device kind that does not match the channel | 409 `notes.channel_mismatch` |
| from a second device for the same vault id | 409 `notes.channel_mismatch` with the hint to Obsidian Sync |

A refused request records nothing.

Tests: `services/notes/tests/device_channel.rs`, `services/notes/tests/device_claims.rs` in `ratatoskr-notes`;
`crates/public-api/tests/notes_routes.rs` in `ratatoskr-platform`; `tests/credential.test.ts` in
`ratatoskr-obsidian-plugin`.

## Change batches

- `POST /v1/notes/connections/{id}/changes` takes at most 256 changes in a body of at most 2 MiB. A larger batch
  gets 413 `notes.channel.batch_too_large`.
- A change names the NFC path, the kind (`created`, `updated`, `renamed` with the old path, `deleted`), the SHA-256
  and the byte length of the new bytes (not for `deleted`), and the change sequence of the device, which grows by
  one for each change.
- A batch that skips a number commits nothing and gets 409 `notes.channel.sequence_gap` with the committed
  sequence.
- The answer names the highest committed sequence. The same batch sent again gets the same answer and makes no
  second revision and no second `evt.notes.file.changed.v1`.

## Bytes come first

- A batch or a manifest may name only a hash that its own connection uploaded, a revision of a file of its own
  connection, or the blob of no bytes. Any other hash gets 409 `notes.channel.bytes_missing` with the list of
  missing hashes, also when another connection holds the bytes. Nothing is committed.
- Upload goes to `/v1/notes/connections/{id}/blobs` with the shared chunked, resumable transfer contract (route
  class `transfer`): at most 64 MiB for a session and 16 MiB for a chunk. 0 bytes get 400; an empty file needs no
  upload.
- Notes checks the SHA-256 at finalize. A mismatch is the outcome `digest_mismatch` with status 200, not an error,
  and registers no blob.

## Manifest after a gap

- A device that cannot prove that it saw every change sends a manifest: every indexed path with its hash, at most
  100 000 entries in a body of at most 32 MiB.
- Notes answers with the hashes it needs. After the upload it records exactly the changes that make its copy
  equal to the manifest: `created` and `updated` for new and different paths, `deleted` for missing paths, and
  `renamed` when one missing and one new path have the same hash.

Tests: `services/notes/tests/device_channel.rs`, `services/notes/tests/device_uploads.rs` in `ratatoskr-notes`.

## Same result on every channel

For the same vault content, `plugin`, `cli` and `sync` give the same current paths, the same revision hashes and
the same index. No automated test compares the three channels.

## Uploads from a session

- Edge also forwards an upload on the blob route from a primary session, with the owner, the session kind in
  `x-ratatoskr-session-kind`, and no device id. Edge does not decide which connection the session may use.
- Notes takes such an upload only from the owner of the connection; another owner gets 404. A batch or a manifest
  from a primary session gets 409 `notes.channel_mismatch`.
- An uploaded blob alone is no revision and no event. It enters the vault only through a
  [write](notes-write-command.md) that the channel acknowledges.

Tests: `services/notes/tests/write_content.rs` in `ratatoskr-notes`, `crates/public-api/tests/notes_routes.rs` in
`ratatoskr-platform`.

## Uploads from a site owner session

- A site edit uploads through `POST /v1/sites/{site}/drafts/sources/{source_ref}/blobs`. Edge streams it to the blob
  route with the owner, the session kind `site_owner` and the header `x-ratatoskr-origin: site:<site id>`. It never
  presents the session as a primary session.
- Notes registers the blob and nothing else: no change, no manifest, no revision and no event.
- With a `site_owner` claim, notes serves only the open, chunk, finalize and close steps of an upload, and
  `GET /v1/notes/conflicts/{id}`. A batch or a manifest gets 409 `notes.channel_mismatch`. Every other route, and an
  upload without the site origin, gets 401.

Tests: `services/notes/tests/site_owner_routes.rs`, `services/notes/tests/device_channel.rs` in `ratatoskr-notes`;
`crates/public-api/tests/site_edits.rs` in `ratatoskr-platform`.
