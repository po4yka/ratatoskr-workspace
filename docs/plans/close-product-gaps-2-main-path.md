# Wave 2: the main path

A link becomes an analysis that the owner reads. It starts after contracts, Platform sign-in and Knowledge of wave 1 merge.
[Program](close-product-gaps.md).

| # | Repository | Work |
|---|---|---|
| 1 | knowledge | Raise the pin. Read the four new block kinds in the context, the search text and the citations. Move to the runtime crate. Stop a run on a cancel, before the next paid call. Raise a notification when a budget is reached |
| 2 | extractor | After row 1 merges: raise the pin, emit the four kinds, move to the runtime crate, obey a cancel, and run more than one job at a time within a memory limit |
| 3 | platform | Edge routes for one analysis, its document, collections and tags, with the owner check and the OpenAPI description. Check in every site route that the site belongs to the caller. Mark an operation that cannot be cancelled. Raise a notification for a failed or stale operation. Move to the runtime crate |
| 4 | telegram | `/login` sends the one-time code to a linked user. A finished capture sends the summary and an "Open" button. The death of the webhook worker makes the service unready (verify). Move to the runtime crate |
| 5 | web | Sign-in with the code and the passkey, and sign-out that revokes on the server. Live search, reader, collections and tags. A page that creates a pairing code for the extension and the mobile client. Fixtures stay in tests only |

## Order

1. Knowledge accepts the new block kinds before Extractor emits them, because a reader rejects an unknown kind.
2. The routes in Platform follow the internal routes in Knowledge. Telegram and web follow the OpenAPI of Platform.
3. Rollback goes the other way. Extractor first stops emitting the new kinds.

## Decisions

- An analysis names its document by digest, and the reader shows that exact text. A later extraction does not change what an old
  analysis cites.
- A cancel is honest: the operation becomes `cancelled` only after the service confirms it. The cost of a call that already
  started is counted.
- Edge remains the only door. Web, Telegram and mobile read the same route, so the three show the same analysis.
- The cookie needs one origin for web and Edge. The composed profile already runs nginx in that shape, and wave 3 brings it to
  the host.

## Check

A new composed profile, `integration/run-reading-path.sh`, uses a scripted model and the real services. It proves that:

- a page with Cyrillic text in `windows-1251`, a list, a code block and a table reaches the reader without loss;
- a Russian query finds a Russian text by another word form, and an English text by meaning;
- the bot sends the summary, and the browser opens the same analysis after sign-in with a code from the bot;
- a cancel during the analysis ends in `cancelled`, with no further model call;
- another user gets `404` for the analysis, the document and the site.
