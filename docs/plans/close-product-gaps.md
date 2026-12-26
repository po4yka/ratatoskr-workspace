# Close the product gaps

## Goal

The owner sends a link, signs in, and reads the analysis and the whole text in Telegram, the web client and the mobile client.
The code for that path, for the integrations and for the clients is on `main` of every repository, and the pins name it. This
page keeps what is left: the host, the releases and the first use of real accounts. The specs and the changesets of 2026-12
say what the code does.

## Decisions of the owner that still apply

- **One owner now, several users later.** Routes check that the object belongs to the caller. Account erasure and user
  management wait, and the contracts for them stay without a consumer.
- **Only the owner changes the host,** with a commit and commands that the owner approved.
- **Releases:** the browser extension, Android (a signed APK) and iOS (TestFlight). The Export Agent gets fixes and no release.
- **PDF and office files in a ChatGPT archive** are not read. The first real export shows how many there are, and the owner
  decides then.
- **A real account is used only by the owner.** No session calls X, Meta, GitHub or a model with a key of the owner.
  The one exception is a test key of OpenRouter with a ceiling of 2 USD, and it gets invented texts only.

## What is left

| Step | Who | Where it is described |
|---|---|---|
| The first deployment, with the smoke test and a second run that changes nothing | the owner | [First deployment](../FIRST_DEPLOYMENT.md) |
| The keys and accounts: domain and bot, model with its real prices, embeddings, GitHub token, two S3 buckets, the age key, X app, Threads app, Telegram API | the owner | sections 1 and 8 of the same page |
| The monitoring stack with alerts to Telegram, right after the main path works on the host | a session, and the owner runs it | [ADR-0015](../adr/0015-the-host-as-it-is.md) |
| The first real exports of ChatGPT, Claude, Instagram and Threads. The report shows the share of unknown records | the owner | the same page; the shapes are in [AI archives](ai-archive-export-shapes.md) and [social posts](social-export-shapes.md) |
| The text of a real post of Instagram, Threads and X with the extension, in Chrome and Firefox | the owner | nowhere yet: click the extension on a post, and look for the text in the web client |
| The release of the extension: the GitHub environment `extension-stores`, its secrets and the store accounts | the owner | `docs/RELEASE.md` of `ratatoskr-browser-extension` |
| The release of the apps: the GitHub environments `android-release` and `ios-release` with a required reviewer, created before the first run and their secrets | the owner | `docs/RELEASE.md` of `ratatoskr-mobile` |
| The first install of the site SDK, with a classic token that has `read:packages` | the owner | `README.md` of `ratatoskr-site-sdk` |
| `assetlinks.json` and `apple-app-site-association` under `/.well-known` of the web host, so that a link opens the app. They need the fingerprint of the Android key and the Apple team id | a session, after the owner has both | nowhere yet |
| A correction of each defect that these steps show | a session | the repository of the defect |

## Check

- On the host, a link sent to the bot comes back as a summary, and the browser opens it after sign-in with a passkey.
- After a reboot, every service is ready again, and an interrupted operation ends in a terminal state.
- One real vault syncs through a real Obsidian Sync account.
- Vault restores one repository from S3 into an empty directory, and `git fsck` passes.
- A revoked GitHub token leads to one Telegram message, not to a message on every retry.
- The extension, the APK and the TestFlight build each pair with the host, capture a link and show its analysis on a real device.
- A test site outside the fleet installs the SDK from GitHub Packages and renders a published note.

Then this page is deleted, and the two pages with the shapes too.
