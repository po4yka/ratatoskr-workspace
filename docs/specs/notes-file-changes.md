# Notes file changes

The event `evt.notes.file.changed.v1`: what a consumer gets when a file in a connected vault changes, and what it
can rely on. `ratatoskr-notes` publishes it; Knowledge and the sites service consume it.

## The event

| Field | Value |
|---|---|
| `tenant_id` | the owner |
| connection id, `file_id` | the connection, and an id that stays with the file |
| path | relative to the vault, in Unicode NFC |
| old path | only for `renamed` |
| kind | `created`, `updated`, `renamed` or `deleted` |
| revision | lowercase hex SHA-256 of the bytes; for `deleted`, the last revision |
| `BlobRef` | owned by `ratatoskr-notes`, its digest equals the revision; absent for `deleted` |
| media type, connection sequence | the sequence orders the events of one connection |

The event never carries the bytes or any part of the text.

## Paths

- A path that a device sends in NFD is published in NFC, and a later change with the NFC form updates the same
  `file_id`.
- Two files of one connection collide when their paths are equal after NFC and Unicode default case folding, for
  example `Note.md` and `note.md`. The file seen second gets no revision and no event, and the connection reports
  the condition `notes.file.path_collision` with both paths. The two are never merged.

## Excluded files

- No event for a path under `.obsidian/` or `.trash/`, under a folder that the owner excluded for the connection,
  or for a file above the size limit (default 64 MiB).
- A file that becomes excluded is published once as `deleted`. Later changes there publish nothing.

Tests: `crates/notes-index/tests/paths.rs`, `services/notes/tests/file_events.rs` in `ratatoskr-notes`.

## Order

- Bytes with the hash of the current revision of the path create no revision and no event.
- The connection sequence starts at 1 and grows by exactly one for each event of the connection. A gap means that
  the consumer missed an event.

Tests: `services/notes/tests/file_events.rs` in `ratatoskr-notes`.

## The blob root

- The root belongs to the group `ratatoskr-notes-blobs`. Every directory has mode 2750 (setgid), and every blob has
  mode 0640, because notes writes with the umask 0027. No other user can read a blob.
- The members of the group are the service users of `ratatoskr-knowledge` and `ratatoskr-sites`. A further consumer
  joins through its own change. The user of another service, for example `ratatoskr-x`, cannot read the root.

Tests: `services/notes/tests/blob_root.rs` in `ratatoskr-notes`, and the Molecule verify case
`notes_blob_read_group` in this repository.
