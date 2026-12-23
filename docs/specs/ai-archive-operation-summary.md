# AI-archive operation summary

The privacy-safe summary of an archive import that a client reads from the Platform operation.

- ChatGPT and Claude add one result to every terminal report of a successful or partially successful import. Its
  `result_kind` is `ai_archive.import`, its target is `ai_archive:<uuid>`, and it carries a typed
  `ai_archive_import_summary`.
- The summary holds the archive id, which must equal the target, the provider, the completeness state, the counts of
  conversations, messages, assets and gaps, and the count of warnings. It accepts no other field.
- It never holds archive content, titles, local paths, provider identifiers, credentials, raw parser diagnostics, or the
  text of a single gap or warning.
- A `succeeded` import with a complete report has the state `complete` and zero gaps. An import that is not `complete`
  carries its exact state and at least one gap.
- A client uses the summary only when it is present and valid for its `ai_archive.import` target. A terminal operation
  without a valid summary is an unverified result: the client says that details are not available, and never
  presents the import as complete or free of gaps.

The states are `complete`, `conversations_complete`, `structurally_partial`, `assets_partial`, `unknown` and
`failed_validation`.

Tests: `ratatoskr-contracts/crates/operation-contracts/tests/snapshot_roundtrip.rs`,
`ratatoskr-export-agent/Tests/AgentCoreTests/BackendImportStatusTests.swift`.
