# Blob references

How services hand stored bytes to each other without a shared blob service, and how a shared digest is erased safely.

## The reference

- A service that stores bytes outside its database publishes a `BlobRef`: the owning service, a content digest with its algorithm, the
  media type and the byte length. An event carries the reference and never the bytes.
- No repository provides a blob storage service, and no contract requires one.
- A consumer hashes what it read. If the digest differs, the artifact counts as missing, not as changed.

## Ownership

- Each service writes its own blobs, under a content-addressed path of its own on the durable device of the host, and never into
  the store of another service.
- Platform, the control plane, owns no blobs, except the files that a client hands over for a capture. It keeps them only
  for the Extractor. A change that stores a document, a summary or an embedding there is refused.
- The owner decides the lifetime of a blob. It stays readable after its event aged out of the bus.

## Reading the root of another service

- On the single host a consumer may read the bytes directly from the owner's content-addressed root, when the owner granted
  a dedicated read group on that root. No HTTP transfer is needed.
- Before it uses the bytes, the consumer checks the owning service, the digest algorithm, the digest, the byte length and
  a fresh hash of what it read. It copies the verified bytes into its own store when it needs them as its own.
- It never writes, renames or deletes anything under that root.
- The root belongs to the owner's user and the read group and has the setgid bit, so new files inherit the group. The owner writes with
  a umask that leaves the group able to read.

| Root | Group | Reader |
|---|---|---|
| `/mnt/nvme/ratatoskr/blobs/ratatoskr-telegram` | `ratatoskr-telegram-blobs` | Extractor |
| `/mnt/nvme/ratatoskr/blobs/ratatoskr-notes` | `ratatoskr-notes-blobs` | Knowledge, sites |
| `/mnt/nvme/ratatoskr/blobs/ratatoskr-platform` | `ratatoskr-platform-blobs` | Extractor |

- The Extractor stores its own copy of the PDF with the same digest. A `BlobRef` whose owner is neither
  `ratatoskr-telegram` nor `ratatoskr-platform` fails the run with the class `blob_owner`, and nothing is read from the root.

Tests: `ratatoskr-extractor/services/extractor/tests/blob_pdf_pipeline.rs`,
`ratatoskr-extractor/crates/blob-store/tests/ownership.rs`.

## The digest lock

ChatGPT, Claude and Knowledge share one stored blob between tenants and exports. The invariant is that no committed row references a missing
blob. One lock per digest protects it, in the service's own database:
`pg_advisory_xact_lock(hashtextextended('blob:' || <digest_hex>, 0))`.

- An eraser handles each item in one transaction. It takes the lock and checks every reference column again with the function that the
  planner uses. It then either skips the item as shared, or erases the bytes idempotently and marks the item purged, and commits while it
  still holds the lock.
- A registrar takes the lock before it inserts the first row that references a digest, and then checks that the blob
  is present. If the blob is missing, it stores the bytes again when it still has them. Otherwise the import run fails with a
  retryable class, and no reference row is written.
- The tenant lock stays outside the digest lock. Several digests are locked in ascending order.

Tests: `ratatoskr-knowledge/crates/knowledge/tests/deletion_blob_race.rs`,
`ratatoskr-chatgpt/crates/chatgpt-archive/tests/blob_store.rs`,
`ratatoskr-claude/crates/claude-archive/tests/blob_store.rs`.
