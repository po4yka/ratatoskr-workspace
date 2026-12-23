# Notes analysis intake

How Knowledge turns changes of note files into analysis and search entries, and how it removes them. Notes sends
no command to Knowledge: the [file change event](notes-file-changes.md) is the request.

## Analysis

- Knowledge creates analysis and search entries only from `evt.notes.file.changed.v1`. The idempotency key is
  `file_id` plus revision, so a redelivery starts no second run.
- It analyses only Markdown files. Another media type gives no run and no error, and the message is acknowledged.
- A revision that is too large or not UTF-8 is rejected.

## Removal

- `deleted` removes the analyses, embeddings and search entries of the file. So does a rename to a type that is
  not Markdown, and a rejected revision.
- `evt.notes.vault.disconnected.v1` removes them for every file of the connection. After that, no search of the
  owner returns such a file, and no embedding of it is left.
- An older event, by connection sequence, never recreates data of a removed file.

## Bytes

- Knowledge reads the bytes only through the `BlobRef` of the event in the blob root of `ratatoskr-notes`,
  read-only, as a member of the group `ratatoskr-notes-blobs`.
- A digest mismatch counts as a missing artifact, not as a changed file. For a missing artifact, Knowledge
  negatively acknowledges the message with the transient delay and creates no run.

Tests: `services/knowledge/tests/notes_intake.rs` in `ratatoskr-knowledge`.
