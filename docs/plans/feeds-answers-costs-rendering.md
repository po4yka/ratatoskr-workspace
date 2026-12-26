# Feeds, answers, costs and rendered pages

## Goal

Four additions that need no work on the host to be built. The owner approved them on 2026-12-26.

1. **Rendered pages.** A page that shows nothing without JavaScript is read by the browser worker, which no deployment runs today.
2. **Costs.** The web client shows the owner what the models cost and how much of each limit is used.
3. **Answers.** The user asks the own library a question and gets an answer with citations, in the web client and in the bot.
4. **Feeds.** New entries of RSS and Atom feeds come into the library by themselves.

## Decisions

| Decision | Reason |
|---|---|
| Extractor reads a feed through an internal route. Platform owns the subscriptions, the times, the limits and the captures | Extractor owns safe retrieval. The unit of `ratatoskr-ingest` has no way to the internet on purpose |
| The worker first closes its ways to private addresses, WebSocket included. Rendering stays off until the owner has checked it on the host | The host is in a home network, and no CI runs Chromium on its kernel with 16 KiB pages |
| Every new entry is captured, inside a bound for each feed and for the day. The first read of a feed captures nothing by itself | The owner chose the first part. Each entry costs an analysis |
| One summary message a day, and none for a single entry | The owner chose it |
| A question is answered in the background, and each statement cites a passage that was sent to the model | Edge waits 15 seconds, and an answer without a source is worth nothing here |
| Questions and answers are kept, and the user can delete them. The text of a deleted source leaves them too | The owner chose the history |
| A question uses the limit of new work | The possible spending does not rise without the owner |
| The view of the costs is for the owner of the installation | The ledger names no user |
| No change of the contracts | Every Rust repository would need a new pin |
| The new pins come to `main` only after the main path works on the host | A defect of the first deployment is then corrected without new features beside it |

## Steps

One session writes in each repository. Each change has its changeset, written with the pins.

1. Extractor: the route for feeds, the address policy of the worker, its unit and its artifact.
2. Knowledge: the route for the costs, then the answers.
3. Platform: subscriptions to feeds, then the public routes for the costs and the answers.
4. Web client and Telegram, from the merged OpenAPI document of Platform.
5. This repository: the worker, the new settings and ports in the playbook, the flows of the native smoke, the specs, the pins.

## Check

- The native smoke reads a local feed with two new entries: both are in the library, a second read adds nothing, and one summary
  is sent.
- A question with an answer in a synthetic library cites the right source. One without an answer says so. A source with an
  instruction to the model changes nothing.
- The view of the costs shows the calls that the smoke made.
- A local page that needs JavaScript is captured through the worker, and a page that opens a WebSocket to a private address fails.
- Molecule installs the worker, and a second run changes nothing.

Then this page is deleted.
