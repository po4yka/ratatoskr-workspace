# Wave 1: foundations

Nine sessions with no dependency on each other, except the Document IR evidence (rows 1 and 4).
[Program](close-product-gaps.md).

| # | Repository | Work | Starting point |
|---|---|---|---|
| 1 | contracts | **Blocks:** a new ADR that supersedes ADR-0010 and admits `list`, `code`, `quote` and a `table` of plain rows and cells; types, fixtures, generated files. **Runtime:** an ADR and the crate `ratatoskr-service-runtime`: outbox relay, inbox, supervised consumers, readiness, cancel listener. **Cancel:** the contract of `platform.operation.cancel_requested.v1`, which only Platform defines today. **CI:** run `cargo contracts compat` | 23 messaging files with 5,067 lines in 11 repositories |
| 2 | platform | **First pull request:** a stopped projection consumer is logged at once, restarts, and makes Edge unready. **Then sign-in:** a one-time code from Telegram, a browser session in an HttpOnly cookie with CSRF protection, and passkey registration and login | `services/edge/src/main.rs:622`, `crates/public-api/src/sessions.rs:162` |
| 3 | knowledge | Remove the remote-model rule (ready). Internal routes for one analysis and its document text. Russian and English search. Embedding adapters for OpenRouter, OpenAI and Gemini, and a reindex on a change of model. A failing run no longer blocks the indexer (verify). Count the spend of failed and repaired calls (verify), and put prices in the example configuration | `services/knowledge/src/api.rs:55`, `crates/knowledge/src/search.rs:641`, `indexer.rs:134` |
| 4 | extractor | Delete the legacy and shadow code. Decode the declared charset instead of `from_utf8_lossy`. Repair the YouTube caption key against a live response (verify). Remove the debug `eprintln!`. Prepare the conversion of the four block kinds on a branch, as the evidence for row 1, and do not emit them yet | `crates/document-ir/src/lib.rs:155` and `:457`, `crates/youtube/src/player.rs:67`, `services/extractor/src/provider_continuation.rs:76` |
| 5 | github | Delete the legacy import and its plan. Add `connect-pat`, which reads the token from standard input. Consume `cmd.github.sync.requested.v1`. Remove the OAuth revocation code | `crates/catalog/src/legacy.rs:700` |
| 6 | x | Delete the Field Theory migration. Add the live source for `GET /2/users/{id}/bookmarks`, with a daily limit in posts and in money: X bills each post that it returns | `BookmarkPageSource`, which only tests implement |
| 7 | sites | Transliterate a Cyrillic path into the slug, inside the current grammar. A real collision still fails the build | `crates/publications/src/slug.rs` |
| 8 | export-agent | Seek past an acknowledged chunk, so that a resumed upload sends the right bytes. macOS CI proves it | `ResumableArchiveUploader.swift:94` |
| 9 | chatgpt | A script that prints the shape of an export: keys, types, counts and nesting, and no value. The owner reads the output before sharing it. It serves both providers | `parser_registry.rs:140` |

## Order

- Row 1 merges in three pull requests: cancel and CI, blocks, runtime. The blocks wait for the branch of row 4 and for the lines
  in Knowledge that will read them, because ADR-0010 asks for both.
- The runtime crate starts from `platform/crates/eventing` and from the supervisor in
  `knowledge/services/knowledge/src/ingest.rs:287`.
- The coordinator meanwhile corrects the documents of this repository: `THREAT_MODEL.md` (`UMask`, tree modes),
  `ARCHITECTURE.md` (layout), `integration/README.md`, the status of ADR-0010 and ADR-0011, and the boundary in `AGENTS.md` that
  forbids a shared layer. It closes the `serde_json` advisory issue after it confirms that every lock file has the fixed
  version.

## Risks

- A runtime crate in `contracts` changes the boundary of that repository, and each fix of it moves the contracts pin. A separate
  repository would need two pins that always agree.
- Gemini has a trap: `gemini-embedding-2` returns one vector for several inputs, so its adapter sends one text in a call.
- Vectors of two models cannot be compared. A change of provider rebuilds the whole index.

## Check

The gate of each repository passes, and the pins advance. In each changed service, killing its consumer in a test turns
readiness to `503` and leaves a log line. The export upload test compares the received bytes with the file after an
interruption.
