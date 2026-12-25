# Close the product gaps

## Goal

The owner sends a link, signs in, and reads the analysis and the whole text in Telegram, the web client and the mobile client.
After that path works, it runs on the host, and the integrations and the clients follow. Each wave has its own page:

- [Wave 1: foundations](close-product-gaps-1-foundations.md)
- [Wave 2: the main path](close-product-gaps-2-main-path.md)
- [Wave 3: deployment](close-product-gaps-3-deployment.md)
- [Wave 4: integrations](close-product-gaps-4-integrations.md)
- [Wave 5: clients and releases](close-product-gaps-5-clients.md)

## Decisions of the owner, 2026-12-24

- **One owner now, several users later.** Routes check that the object belongs to the caller. Account erasure and user
  management wait.
- **21 repositories stay, with one shared runtime crate** for the outbox, the inbox and the supervision of consumers.
- **No limit on what goes to a remote model.** Private conversations are analyzed like every other source.
- **The legacy import goes.** No old data is left, so GitHub, X and Extractor lose the import, shadow and cutover code.
- **Sign-in:** a one-time code from the bot, and a passkey. The browser holds an HttpOnly cookie. nginx on the host serves the
  web bundle and proxies Edge, so that both have one origin.
- **Text:** the Document IR gets `list`, `code`, `quote` and `table`. Search uses Russian and English dictionaries, and
  embeddings come from OpenRouter, OpenAI or Gemini directly.
- **Integrations:** a fine-grained PAT for GitHub, without OAuth. Vault keeps local snapshots and an S3 copy. X syncs bookmarks,
  and Instagram and Threads stay at capture by link. The AI archive parsers follow the
  [public descriptions](ai-archive-export-shapes.md) of the exports. The decisions of 2026-12-25 below change this for the
  social services.
- **Behaviour:** Extractor, Knowledge and the archive importers obey a cancel. Slugs are transliterated. The bot reports a
  failed background job, a failed backup, a reached LLM budget and a published site.
- **Clients:** every web view gets live data. The extension, Android (a signed APK) and iOS (TestFlight) are released. The
  Export Agent gets its fixes and no release. The site SDK goes to GitHub Packages.
- **The host stays frozen** until wave 2 is proven.

## Decisions of the owner, 2026-12-25

- **Posts of Instagram and Threads:** the browser extension takes the text of a post when the owner clicks it. A link that
  comes from the bot or a phone is saved without a request to Meta and without an analysis. The Data Export of both can be
  uploaded, in the [shapes](social-export-shapes.md) that public sources describe.
- **Own posts:** Threads reads them through its API, connected by an operator command. Instagram does not, because the account
  is a personal one and Meta offers no API for that. Its sync code goes.
- **Posts of X:** the extension takes the text on a click, without a paid request. A link from the bot or a phone is read
  through the paid API within the daily limit.
- **GitHub:** the owner can remove a star and stop to watch a repository. A star needs its own confirmation.
- **AI archives:** the text of attachments goes to the analysis with the messages. The reasoning of the model and the output of
  tools stay in the archive.
- **Spending:** the analysis of archives has its own limit on top of the shared one, by default 2 USD a day and 20 USD a month.
- **Mobile:** the builds take their JDK from Azul Zulu, because Adoptium is offline during the investigation of its
  compromise. The privacy statement of the iOS app stays at "no data collected": the app sends only to the paired server.
- **Site SDK:** version 0.1.0 is published now.
- **Wave 3:** its code is written now. The host stays untouched until the owner approves the exact commands.

## Consequences that this plan proposes

The owner did not choose these. They follow from the decisions, and approving the plan accepts them.

- The runtime crate lives in `ratatoskr-contracts`. It uses the envelope types, and Cargo gives one type only when both come from
  one revision. 15 repositories already pin that revision. An ADR there changes the boundary of that repository, which
  excludes storage adapters and general helpers today.
- One embedding provider is active at a time, because vectors of two models cannot be compared.
- The site SDK becomes `@po4yka/ratatoskr-site-sdk`, because GitHub Packages accepts only the scope of the owning account.
- The contracts of the account erasure stay in place without a consumer, for the time of several users.

## How the sessions run

- One session changes one repository, in the cloud environment of that repository. At most 8 run at once, and a wider wave
  queues.
- This session coordinates. It starts each child with its row, the decisions above and the links to the specs. The child writes
  a failing test first, runs the gate of its repository, pushes a `claude/` branch and opens a pull request. It never merges.
- The coordinator reads the diff and merges it when the required checks are green. Contracts merge first, then consumers, then
  producers, then clients. A finding marked "verify" is confirmed in the code before it is fixed.
- The coordinator writes one changeset for each cross-repository change, and raises the pins at the end of a wave.
- One approval of this plan starts every wave. The coordinator stops and asks before it touches the host, publishes a release,
  uses a paid account, or meets a decision that this page does not answer.

## What only the owner can do

| Before | Action |
|---|---|
| Wave 3 | Unfreeze the host, choose the public domain (a passkey is bound to it), and give the OpenRouter, OpenAI or Gemini key |
| Wave 4 | Create the GitHub PAT, the S3 bucket and keys, and the X app with a spending limit |
| Wave 5 | Give the extension store account, the Android keystore and the Apple Developer account; accept each release |

## Check

Each wave page ends with its own check. The program is done when all five pass, the pins of `main` name the proven commits,
every changeset is `complete`, and these seven pages are deleted.
