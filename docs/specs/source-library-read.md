# Reading a source library

How a client reads what a source service holds for a user, and how it goes from a record to its analysis. The services are GitHub,
Instagram, Threads, X, ChatGPT, Claude and Vault. The records of each service are described in its own `docs/specs`.

## Path

- Edge serves one prefix for each service and sends the request to its loopback listener without a change of the path: `/v1/gh`,
  `/v1/instagram`, `/v1/threads`, `/v1/x`, `/v1/chatgpt`, `/v1/claude` and `/v1/vault`. A prefix whose gateway route is not
  configured has no routes.
- Edge authenticates the user and names them in `x-ratatoskr-user-id`. It removes every `x-ratatoskr-` header of the client. The service trusts
  the header, because only Edge can reach the listener.

## Rules that every service keeps

- A request reads the database of the service and calls no provider and no other service.
- A list is `{"items": [...], "next_cursor": "..."}`, and `next_cursor` is `null` on the last page. `limit` is 1 to 100, 25 when it is
  missing. A cursor is opaque and belongs to the list that returned it.
- A cursor names the place of the last row and not an offset, so a walk shows each row that stays once, also while an import
  writes. A row that arrives during the walk can be missing from it.
- An object of another user and a missing one give the same `404`.
- An unknown or repeated parameter, a value outside its rule and a cursor that does not decode are `400`.
- An error is the shared envelope, and every answer has `Cache-Control: no-store`.
- A value that the service does not have is `null`, and the member is always there.
- A title, a name, a description and a text come from the source and can contain markup. A client escapes them.
- No answer holds a credential, a local path or an error text of a provider.

## From a record to its analysis

- A record that Knowledge can analyse has a `source_id`. It is the identity that the facts of the service carry, and never an
  identity of Knowledge.
- `GET /v1/library/sources/{family}/{source_id}/analysis` leads from it to the analysis that search shows now. The families are `repository`,
  `social`, `ai_archive_conversation`, `ai_archive_project` and `note`.
- `404 platform.library.source_removed` means that the user deleted the source from the library.
  [library-item-lifecycle.md](library-item-lifecycle.md) says how it comes back.
- Every other `404` means that there is no finished analysis: the record waits, it failed, or it has no text. While a newer version of the source is
  analysed, the answer is the older analysis. After the privacy deletion of an archive the older analysis can hold deleted text, so
  the answer is `404` until the new one is there.

Tests: `ratatoskr-github/services/catalog/tests/repository_reads.rs`,
`ratatoskr-chatgpt/crates/chatgpt-archive/tests/read_routes.rs`,
`ratatoskr-claude/services/claude-archive/tests/read_routes.rs`, `ratatoskr-platform/crates/public-api/tests/library_reader.rs`.
