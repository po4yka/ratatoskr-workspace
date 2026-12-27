# Analysis read

How a client reads one accepted analysis and the text that it was made from. Knowledge owns both, and Platform
(Edge) serves the public routes. A client uses only the public routes.

## Routes

| Public route of Edge | Listener route of Knowledge |
|---|---|
| `GET /v1/library/items/{analysis_id}` | `GET /internal/analyses/{analysis_id}?tenant=<tenant>` |
| `GET /v1/library/sources/{family}/{source_id}/analysis` | the lookup by the identity of the source |
| `GET /v1/library/items/{analysis_id}/document?offset=<n>` | `GET /internal/analyses/{analysis_id}/document?tenant=<tenant>&offset=<n>` |

- `analysis_id` is the identity in a search result. It is not the identity of a run.
- The lookup leads from a record of a source service to its analysis. [source-library-read.md](source-library-read.md) describes it.
- Edge sets `tenant` from the session and refuses a request that names one. Knowledge answers only on its
  loopback API listener.
- An unknown analysis and an analysis of another user give the same 404.
- A stored result is checked again on each read. A broken one gives 502 and is not served.

## The analysis

- The answer holds the family, the contract version, the provider and the model, the title, the time, the typed
  `result` and the citations. `family` and `contract_version` select the shape of `result`.
- A citation is `{path, block_id}`: `path` is a JSON Pointer into `result`, and `block_id` names a block of the
  document.
- `tags`, `read_state` and `favorite` are what the user set on this analysis.
- `newer_analysis_id` names the analysis that took the place of this one. It is missing on the newest one.
  [library-item-lifecycle.md](library-item-lifecycle.md) says how a user asks for a new analysis or deletes an item.
- `source_url` is the address of the source. Edge passes only an `http` or `https` address, and leaves the member out
  otherwise.
- Edge leaves out the owner context and the versions of the prompt and of the context builder.

## The document

- The document is the text that was analysed, not a later extraction. Knowledge stores it in the transaction that
  accepts the result.
- An article, a repository, a social post, an archived conversation, an archived project and a note have one. The
  recap of a channel digest has none, and its id gives 404 here.
- A page has at most 262144 bytes. A client reads pages until `next_offset` is null.
- A long block comes as several entries with one `block_id`. A client joins them while `continues` is true.
- `in_context` is false for a block that the model did not receive in full.
- All text comes from the source, the `language` of a code block included. A client escapes it.

Tests: `ratatoskr-knowledge/services/knowledge/tests/analysis_read.rs`,
`ratatoskr-platform/crates/public-api/tests/library_reader.rs`.
