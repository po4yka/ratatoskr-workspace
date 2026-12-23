# Site access to the owner's library

How a site reads the owner's library and knowledge search, and the limits that keep this data inside the owner's
own `site_owner` session. Edge serves both routes from Knowledge.

## Library

- `GET /v1/sites/{site}/library` needs `library.read`. It returns the same items, order, bounds and read state as
  `GET /v1/library/search` for the same user and parameters, for example `q=durable&limit=5&offset=0`.
- The user of the session is the only tenant authority. A tenant selector, such as a `tenant` parameter, fails as
  an invalid request before Knowledge is queried.

## Knowledge search

- `GET /v1/sites/{site}/knowledge/search` needs `knowledge.search`. It searches only content that the session's
  user owns. A better match of another user changes neither the results nor the page facts.
- The query has 1 to 512 Unicode scalar values, and `limit` is 1 to 100.
- An anonymous caller never reaches it, whatever the manifest declares.

When Knowledge does not answer within its budget, both routes give the stable retryable unavailable error and no
partial result.

Tests: `crates/public-api/tests/site_library.rs` in `ratatoskr-platform`, `integration/run-site-owner-editing.sh`
(step `knowledge_search_holds_only_owner_documents`) here.
