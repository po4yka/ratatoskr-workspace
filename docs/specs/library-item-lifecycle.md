# The life of a library item after its analysis

How a user deletes an item of the library, has it analysed again and brings it back, and what each service does for it. The rules of
one service are in its own `docs/specs`:

- `library-deletion.md` of `ratatoskr-platform`: the public routes, the retries and the automatic captures.
- `library-removal.md` and `library-reanalysis.md` of `ratatoskr-knowledge`.
- `library-removal.md` of `ratatoskr-extractor`.
- `library-actions.md` and `library-removals.md` of `ratatoskr-telegram`.

## Who does what

- An item is a user, a family and the id that the owner service gives the source. The families are `article`, `repository`, `social`,
  `ai_archive_conversation`, `ai_archive_project` and `note`.
- Edge has the public routes, the operation and the retries. It keeps the request without a title, a text or an address.
- Knowledge has the item. It deletes, refuses later facts, repeats an analysis and lets a source in again.
- The Extractor has the page or the file of an article, and the list of removed addresses.
- An owner service has the original: GitHub, Notes, X, Instagram, Threads, ChatGPT or Claude. It takes no part in a deletion or a repeat,
  and states one source again for a return.
- All calls between them are HTTP on the loopback, from Edge. No event of the bus asks for a deletion, a repeat or a return.

## Deletion

- `DELETE /v1/library/items/{analysis_id}` deletes the item of an analysis, and `DELETE /v1/library/captures/{operation_id}` what an
  ended capture stored, also without an analysis. Both answer with an operation of the kind `library.item.delete`.
- Edge asks Knowledge first, with `POST /internal/library/removals`. The item leaves the library with this answer. For an article Edge
  then asks the Extractor, with the route of the same name, and the operation ends when the files are erased.
- Every request carries `requested_at`. A service deletes only what it had at that time, so Edge can send the request again at any time.
- A deletion never fails and cannot be cancelled. While a service is down, Edge asks again.
- The original stays in the owner service. A synchronization, an import or a changed source does not bring the item back.
- The copies in the outbox of the Extractor and on the bus go with their retention, after 24 hours and 7 days.
  The encrypted backups keep the item for about 90 days.

## What brings an item back

| Source | Way |
|---|---|
| An article or a file | The user sends it again, or captures the entry of a feed with a click |
| A post | The user sends its link again, or the return |
| Every other source | The return |

A feed does not capture a deleted page by itself. Edge asks the Extractor about the address before each automatic capture.

## Return

`POST /v1/library/sources/{family}/{source_id}/return` lets a source in again. Edge first calls `POST /internal/library/returns` of
Knowledge, and then the route below of the owner service. Knowledge gets the source as a fact on the bus, like any other one. The new
analysis is a paid call, and tags, highlights and the favorite do not come back.

Each owner service has `POST /internal/library/restatements` on its domain listener. The body is
`{"owner": "<user id>", "family": "<family>", "source_id": "<id>"}`, and an unknown member is refused.

| Answer | Meaning |
|---|---|
| `200 {"state": "stated"}` | One fact with the present text is in the outbox. It has a new event id, also when nothing changed |
| `200 {"state": "unavailable"}` | The service has the source and cannot state it now |
| `400 <service>.library.invalid_request` | The body, or a family of another service |
| `404 <service>.library.source_not_found` | The source is unknown, of another user, or gone. The answers are equal |
| `503`, retryable | The service cannot answer now, and nothing was stated |

- The route answers only a peer on the loopback. Another peer gets the empty `404` of an unknown route. Edge does not proxy it.
- A `404` without a code that ends with `.library.source_not_found` means that the service has no such route. Then the item appears when
  its content changes.
- Edge cannot tell from the id which service has a `social` source or a conversation. It asks each one of them.
- `unavailable` has these causes:

| Service | Cause |
|---|---|
| GitHub | The user does not track the repository, or it has no metadata yet |
| Notes | The login expired, the folder is excluded, the file is too large, or its bytes are missing |
| X | The account is disconnected, or nobody has read the text of the link |
| Instagram | An import has not published the post yet |
| Threads | An import has not published the post yet, or only a disconnected account has it |
| ChatGPT, Claude | The conversation was never announced for this user, or it is too large for an event |

## A new analysis

- `POST /v1/library/items/{analysis_id}/reanalysis` starts an operation of the kind `library.item.reanalyze`. Edge calls
  `POST /internal/library/reanalyses` of Knowledge. No owner service gets a request or a fact about it.
- Knowledge uses the text that it has. The old analysis stays until the new one is there, and then names it in `newer_analysis_id`. Tags,
  highlights, collections, the favorite and the read state go to the new one.
- It does not wait for a limit or for a provider that refuses. It ends as failed with a code `knowledge.reanalysis.*`.

## What a client shows

- An operation, an operation in a list and an entry of a feed have `item_removed`. The client offers no link to the item then.
- `GET /v1/library/sources/{family}/{source_id}/analysis` is `404 platform.library.source_removed` for a deleted source. The page of the
  source then offers the return. The route does not take the family `article`, which has no return.
- An answer that used a deleted item has the state `withdrawn` and no text.
- `GET /v1/library/removals` lists the captures whose item was deleted, for a client that changes its own messages.
- A client asks for a confirmation before a deletion, and says that a return is a new paid call.

## In the bot

- Every message of the bot that shows an analysis has the buttons "Analyse again" and "Delete…".
- "Delete…" asks first. The question names the title, runs out after 5 minutes and works once.
- "Analyse again" asks for no confirmation, and starts at most one paid call for one analysis until that repeat ends. A new message
  follows the repeat. The old message and the old analysis stay, also when the repeat fails.
- A deletion in any client changes every message of the item in the chat within about a minute, an open question included. The bot reads
  `GET /v1/library/removals` once a minute for it.
- An item without an analysis can be deleted in the web client only.

## Checked

`integration/native/run.sh f9` runs the deletion, the repeat and the return with all these services and the bot together.
