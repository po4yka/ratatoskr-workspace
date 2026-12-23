# Site live events

What the event stream of a site sends, to whom, in which shape, and how a client resumes it.
`GET /v1/sites/{site}/events` is a server-sent event stream of Edge. Its events follow the contract
`sites/site-event.v1`, and it needs the site capability `live.release`.

## Events

| Event | Audience | Payload |
|---|---|---|
| `release.published` | every caller | exactly the release id and the publication time |
| `draft.changed` | `site_owner` sessions of the site | the `source_ref`, the revision hash, and the slug when the note is released |
| `edit.completed` | `site_owner` sessions of the site | the operation id, the `source_ref` and the new revision hash |
| `edit.conflicted` | `site_owner` sessions of the site | the operation id, the conflict id and the `source_ref` |
| `resync` | every caller | the client fetches its state again |

- `release.published` never carries a list of pages, slugs or titles, a source reference, a vault path or draft
  content. A site that gets it fetches the navigation again. The contract refuses an event with a page list.
- Edge consumes `evt.sites.release.published.v1` and `evt.sites.draft.changed.v1` through the durable
  `platform_site_events`. The sites service sends the second one for a file change of a note in scope, in either
  release mode, and never for another note.

## Resuming

- Each event has an id that increases within a site.
- With `Last-Event-ID` inside the retained window, the stream first sends, in order, every later event that the
  caller may see, and then new events, with no `resync`.
- With an id that is unknown or outside the window, the first event is `resync`. An id from before a restart of
  Edge is unknown.
- The window of a site holds the last 256 events or the last 24 hours, whichever is smaller.

## Bounds

- The stream sends a keep-alive comment at least every 15 seconds.
- On each site, anonymous connections are bounded for each client (default 4) and in total (default 64). The client is the
  value of `X-Ratatoskr-Client-IP` that the gateway sets. A connection above a bound gets the retryable 503
  `platform.limit.overloaded`.
- Connections of `site_owner` sessions count against neither bound. They have their own bound of 16 for each site.
- Opening a stream takes a token of the public rate limit ([site-content-delivery](site-content-delivery.md)).
- An owner connection ends with its session: at the expiry or idle limit, and within 60 seconds after a revocation.

Tests: `crates/public-api/tests/site_events.rs` in `ratatoskr-platform`,
`crates/sites-contracts/tests/site_event.rs` in `ratatoskr-contracts`, `services/sites/tests/draft_events.rs` in
`ratatoskr-sites`.
