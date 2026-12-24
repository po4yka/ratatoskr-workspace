# Wave 5: clients and releases

Every view shows live data, and three clients are released. It starts when the routes of wave 4 are in the OpenAPI of Platform.
[Program](close-product-gaps.md).

| # | Repository | Work |
|---|---|---|
| 1 | web | Live views for GitHub, Vault, social posts and AI archives. The list of devices with revocation. No page imports a fixture source |
| 2 | mobile | Raise the OpenAPI copy (28 operations against 56 in Platform). Read the analysis and the document. Wire the file upload. Sign in with a pairing code. CI builds a signed APK for GitHub Releases and an iOS build for TestFlight |
| 3 | browser-extension | Register the context menu at every start of the service worker. Remove delivered entries from the queue, which stops at 100. Correct the licence in `store/listing.json` to BSD-3-Clause. Build the store package |
| 4 | obsidian-plugin | One flush at a time, so that two triggers cannot send an entry twice |
| 5 | site-sdk | Rename the package to `@po4yka/ratatoskr-site-sdk` and publish it from CI to GitHub Packages. Update the starter template and its `.npmrc` |

## Decisions

- GitHub Packages accepts only the scope of the owning account, so `@ratatoskr/site-sdk` cannot stay there. An install needs a
  classic token with `read:packages`, although the package is public. npm needs neither, so it remains the way out if this
  hurts.
- A release is a separate step after the merge. The session prepares the package and the checklist, and the owner starts the
  publication.
- The composed proof and the notarized release in [assemble-export-agent-product.md](assemble-export-agent-product.md) wait. The
  coordinator marks that plan as deferred.
- iOS is built only on macOS CI. The cloud session writes the code and reads the result there.

## Order

Rows 3 to 5 do not depend on wave 4 and can start as soon as a slot is free. Rows 1 and 2 follow the OpenAPI.

## Check

- No module of web outside the tests imports a fixture source, and a lint rule keeps it so.
- The extension, the APK and the TestFlight build each pair with the host, capture a link, and show its analysis on a real
  device.
- A test site outside the fleet installs the SDK from GitHub Packages and renders a published note.
- The documents of each client name only what it does, and the program page and its five wave pages are deleted.
