# Wave 4: integrations

Ten sessions that can run beside wave 3. Each service moves to the runtime crate, gets its systemd unit and its entry in
`services.json`, and offers the read routes that wave 5 shows. [Program](close-product-gaps.md).

| # | Repository | Work |
|---|---|---|
| 1 | chatgpt | A parser for the [described shape](ai-archive-export-shapes.md), with synthetic fixtures. Accept nested archives and numbered parts. Read an archive as a stream, not whole into memory (verify). One bad archive does not block the next. Obey a cancel. Read routes for conversations |
| 2 | claude | The same for the Claude export, with projects and artifact versions. Join the ZIP files of one export |
| 3 | github | Read routes for the catalog, the stars and the lists. A notification when the token expires |
| 4 | vault | Execute every reconcile action. Clone over `https`, with the credential helper. Snapshot, restore drill, copy to S3. A notification for a failed snapshot, copy or drill. Read routes for mirrors and drills |
| 5 | x | Run the bookmark sync on a schedule. Read routes. A notification when the token expires or the spending limit is reached |
| 6 | instagram | Read routes for captured posts. Documents state that sync is not offered |
| 7 | threads | The same as row 6 |
| 8 | channel-digests | Turn unready after the MTProto session is revoked (verify), and raise a notification. Shorten a post above 16,384 bytes and say so, instead of dropping it (`src/acquisition.rs:186`) |
| 9 | sites | A notification when a release is published or its build fails. Move to the runtime crate |
| 10 | platform | Public routes and OpenAPI for rows 1 to 7, one pull request for each service, after its read routes merge. The archive limit above 2 GiB |

## Order

- Row 4 follows row 3, because GitHub decides which repositories Vault keeps.
- Row 10 goes last. It is the only writer in Platform during this wave.

## Decisions

- Vault never deletes a mirror because a repository disappeared at the provider. That case is a reason to keep the copy.
- A native Saved state of Instagram or Threads is never claimed, because their API does not give it.
- X charges for each returned post, $0.001 for a bookmark of the owner of the app. An incremental scan stops at the first known
  page, and a full scan runs rarely. The session confirms the price first.
- An unknown record of a real export is kept and reported. It never fails the whole import.

## Check

- The gate of each repository passes, and the full native profile in `integration/native/` starts every service of the fleet.
- Vault restores one repository from S3 into an empty directory, and `git fsck` passes.
- The owner imports a real export of each provider, and the report shows the share of unknown records. No content leaves the
  host in a log.
- A revoked GitHub token leads to one Telegram message, not to a message on every retry.
