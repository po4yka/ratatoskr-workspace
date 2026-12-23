# Identity of an extracted document

One owner has one document per content digest, whichever way the bytes arrived. The Extractor derives the identifier, and Knowledge enforces
the rule in its database.

## The identifier

- The document identifier is derived and never minted. It is the first 16 bytes of SHA-256 over
  `"ratatoskr.document.v1\0"`, the bytes of the owner's UUID and the hexadecimal bytes of the content digest, with
  the version nibble set to 8 and the RFC 4122 variant bits set.
- The document assembly of the Extractor takes the owner and not an identifier, so no parser can mint one. The same blocks for the same owner always
  give the same identifier.

## The same content twice

- The same bytes can arrive plain and forwarded, as a blob and by a URL, or by two operations. Every operation
  completes. Each emits `evt.content.document.extracted.v1` with an equal `Document.content_digest` and `document_id`, and
  names `document:<id>` in its report.
- Library search returns one document.

## In Knowledge

- Knowledge keeps at most one `source_refs` row per tenant, extractor context and content digest. When an equal digest
  exists under another document identifier, Knowledge uses that row, creates no run and answers `AlreadyAnalysed`. Events of
  an older extractor with two identifiers therefore still give one row, one run and one search document.
- A partial unique index enforces it, and a conflict on either key resolves to the existing row.
- Two tenants with the same bytes each keep their own document.

Tests: `ratatoskr-extractor/crates/document-ir/tests/stable_identity.rs`,
`ratatoskr-extractor/services/extractor/tests/document_identity.rs`,
`ratatoskr-knowledge/crates/knowledge/tests/document_intake.rs`, and flows F2 and F3 of `integration/native/run.sh`.
