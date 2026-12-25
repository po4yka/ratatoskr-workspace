# Document IR

The canonical document that an extracting service produces and an analysing service reads. `ratatoskr-contracts` publishes it, the
Extractor writes it and Knowledge reads it.

- It carries the identity of the document, the address that it came from, a content digest, an optional title and
  language, an ordered sequence of typed blocks, and the provenance: which strategy produced it, and from which stored
  blob.
- The block kinds are `heading`, `paragraph`, `list`, `code`, `quote` and `table`. A reader refuses a document with a
  kind that it does not know. The Extractor therefore emits a kind only after every reader runs a build that knows
  it. The fields are in `docs/specs/document-blocks.md` of `ratatoskr-contracts`.
- A reader gets the blocks, the digest and the provenance from the document alone, never from the tables of the
  extracting service.
- It holds only what both sides use. A field that only one repository reads belongs in the storage of that repository, and a
  change that adds it here is refused.
- Configuration, fetching and address policy do not depend on Document IR.

[content-document-identity.md](content-document-identity.md) states how the document identifier is derived.

Tests: `ratatoskr-contracts/crates/document-contracts/tests/document_roundtrip.rs`.
