# Library search, read state, tags and collections

How a client searches or browses its library, sets the read state and the favorite of an item, and sorts items with
tags and collections. Knowledge owns the data, Platform (Edge) serves the public routes, and Web, sites and Telegram
use only those routes.

## Search

- `GET /v1/library/search` needs a valid session principal. It returns one bounded page of that user's items.
- `q` is optional. A missing or whitespace-only `q` means recency browse. It has at most 512 Unicode scalar
  values.
- `read_state` is optional, and its only values are `read` and `unread`.
- `tag_id` is optional and keeps only the items with this tag. An unknown tag, also one of another user, gives an
  empty page.
- `limit` is 1 to 100 (default 25). `offset` is zero or more (default 0).
- A longer `q`, an unknown `read_state`, a page bound outside its range or any public tenant selector, such as a
  `tenant` parameter, gets the stable invalid-request error. Knowledge is not queried.
- The page records the limit, the offset and `has_more`. The response has `cache-control: no-store`.
- A bad answer from Knowledge gives 502, an unavailable Knowledge 503, and a timeout 504.

## Results

- An item has the accepted analysis id, its document id, a title of at most 256 Unicode scalar values and the
  effective state `read` or `unread`. An accepted analysis without a state row is `unread`.
- A note, a social post, an archived conversation or project and a repository appear once, with the analysis of the current
  version. A web page that is captured again with another text is another item.
- A match can also have a snippet of at most 512 Unicode scalar values and a finite positive relevance score.
- Matches are in descending relevance with a deterministic tie-break. Browse is in deterministic descending
  recency, and it never has a snippet or a score.
- Knowledge applies the `read_state` filter to the tenant's effective states before the order, the offset, the
  page cut and `has_more`. So `read_state=unread&limit=2` gives the first two unread items, not a short page.
- The result shows no count, identifier, title or timing of another tenant. Items, `has_more` and positions are
  the same as if the foreign items did not exist.

## Read state

- `PUT /v1/library/items/{analysis_id}/read-state` takes a body with exactly one field, `read_state`. The
  session principal is the only tenant authority.
- Setting the current value again succeeds and leaves exactly one state record.
- The write keeps favorite, tags, collections, highlights, feedback, analysis evidence and every other field.
- An analysis of another tenant and one that does not exist get the same scoped not-found error, and no state
  changes.
- `PUT /v1/library/items/{analysis_id}/favorite` does the same for the favorite: its body has exactly one field,
  `favorite`, and it changes no read state, tag or collection.

## Tags and collections

- `/v1/library/tags` and `/v1/library/collections` list, create, rename and delete. `PUT` and `DELETE` of
  `/v1/library/items/{analysis_id}/tags/{tag_id}` and of
  `/v1/library/collections/{collection_id}/items/{analysis_id}` place an analysis and take it out.
  `GET /v1/library/collections/{collection_id}` has the name of the collection, the count of all its items, and a page of
  them by position.
- Deleting a tag or a collection never deletes an analysis.
- A name is trimmed and has at most 128 characters for a tag and 256 for a collection. It is unique for its user
  without regard to case. A used name is `409 platform.library.name_taken`, and nothing is merged. The creation has
  no idempotency key: after a lost answer a client gets this conflict and reads the list.
- A user can give an analysis at most 100 tags. One more is `409 platform.library.tag_limit_reached`.
- `PUT` of a collection item takes an optional `position` from 0. It adds the analysis there, or moves it. Without a
  position a new item goes to the end, and an old one stays.
- When search starts to show a newer analysis of the same source, its tags, its favorite and its places in collections move to
  that analysis. The new analysis is unread. A move can give an analysis more than 100 tags.
- When the user deletes an archive and a conversation or project of it is in another archive too, its tags, favorite and
  collection places are not shown until its new analysis is ready. They then come back on the new analysis, and the place in
  the collection keeps its position. When the conversation is in no other archive, they are deleted within about 8 days.
- An object of another user and one that does not exist get the same not-found error.

## Capabilities

- `GET /v1/capabilities` uses the names `library.search` and `library.read_state`. A name appears only when the
  route is implemented, the caller is authorized, and the last bounded observation found the session and
  database path and the Knowledge surface available.
- The routes for tags, collections and one analysis have no name of their own. A client offers them together with
  `library.search`.
- When Knowledge becomes unavailable, both names disappear. A request that races with the failure gets a stable,
  retryable unavailable error, never stale or invented data.

Tests: `crates/public-api/tests/library.rs` and `crates/public-api/tests/library_organize.rs` in `ratatoskr-platform`,
`crates/knowledge/tests/library_follows_source.rs` and `crates/knowledge/tests/waiting_labels.rs` in
`ratatoskr-knowledge`.

## Telegram commands

They work for an authorized user in a private chat, and only through Platform. Telegram never calls Knowledge and
keeps no library projection, search history or read state. Only the rendered reply in the durable outbound queue
holds title and snippet text, until normal outbound retention removes it.

| Command | Effect | Accepted input |
|---|---|---|
| `/search <query>` | the first five matches in any state | 1 to 256 Unicode scalar values after trimming |
| `/unread` | the first five unread items by recency | no argument |
| `/read <token>` | sets one item to `read` | one opaque token of 64 URL-safe characters |

- Any other shape gets bounded usage guidance, and Telegram sends no query and no write.
- The reply is one escaped HTML message below 4096 Unicode scalar values, with at most five results. A title is
  cut at 160 and a snippet at 320 Unicode scalar values, deterministically. A missing snippet or score is left
  out, not invented. Markup in a title or a snippet stays inert.

## Read tokens

- While `library.read_state` is available, each unread result gets a token. Without the capability there is no
  token.
- A token lives 15 minutes, works once and for this purpose only, and is bound to the bot, the Telegram actor,
  the internal user and the private chat.
- A token holds no analysis id, query, title, snippet or tenant data.
- A foreign, malformed, expired or used token does nothing. All get the same safe expired-action guidance, which
  reveals nothing about the target.

## Outcomes that Telegram reports

- Telegram says `read` only after Platform returned the authoritative state. It can repeat the idempotent `PUT`
  within a finite timeout: two attempts in total. One token gives one success reply.
- Scoped absence gives a stable item-unavailable reply. An absent capability or an unavailable upstream gives a
  retryable feature-unavailable reply.
- When an attempt may have reached Platform without an answer and the retry does not settle it, the reply says
  that the outcome is unknown and tells the user to check with `/unread`. It never claims success.
- Query text, titles, snippets, tokens, and Telegram, tenant and analysis identifiers never appear in ordinary
  logs or metric labels.

Tests: `services/webhook/tests/library_commands.rs` in `ratatoskr-telegram`.

## Rollout and the composed profile

- Deploy in the order Knowledge, Platform, Telegram. Roll back in the order Telegram, Platform, Knowledge, and
  keep the valid read-state rows of Knowledge.
- `integration/run-telegram-library.sh` runs real service processes, disposable PostgreSQL data and a synthetic
  Bot API. It proves search, the unread filter, the idempotent read state, the refusal of a token outside its
  scope, and the loss of the capabilities when Knowledge fails.
- With one read and two unread items, one `/read` marks exactly one item. The next `/unread` omits it, and its
  favorite state does not change.

Tests: `integration/tests/telegram_library_profile_test.sh`.
