# Notes vault connections

How an owner connects an Obsidian vault to Ratatoskr and disconnects it, how the Obsidian secrets are kept, and
what other repositories see of a connection. `ratatoskr-notes` owns connections. Every client goes through Edge.

## One vault, one channel

- A connection has exactly one channel: `sync`, `plugin` or `cli`.
- An owner has at most one active connection for one vault key, whatever the channels are. A second connect gets
  409 `notes.connection.vault_already_connected` with the id and the channel of the existing connection, and
  creates nothing.
- The rule is per owner. Two owners can connect the same remote vault.

Tests: `services/notes/tests/connections.rs` in `ratatoskr-notes`.

## Connecting

- `POST /v1/notes/connections` answers 202 with an operation of kind `notes.connection.connect`. Its only allowed
  reporter is `ratatoskr-notes`; Platform rejects a report from any other lane.
- The operation goes through the phases `login`, `setup`, `first_sync` and `indexing`, as far as they apply to the
  channel. It succeeds only after the first full scan of the vault is indexed.
- When notes cannot read the journal of the sync units, a `sync` connect ends `partially_succeeded` with the
  warning `notes.sync.journal_unreadable`.
- A `plugin` or `cli` connect waits 30 minutes for the first manifest of its device. After that it fails with
  `notes.channel.manifest_missing`.
- At most 2 logins run at the same time (`RATATOSKR__CONNECTIONS__MAX_LOGINS`). One more `sync` connect gets 503
  `notes.service.unavailable` and creates nothing. A login that a stop of the service interrupts fails the
  operation with the same code. A connection removed during its login fails it with
  `notes.connection.not_found`.
- Edge forwards the connect body unchanged and adds only the operation id that it mints. It writes no part of the
  body to its database, outbox, idempotency records, audit records or logs.

Tests: `services/notes/tests/connect_operation.rs` in `ratatoskr-notes`; `crates/public-api/tests/notes_connect.rs`,
`crates/public-api/tests/notes_connect_log.rs`, `crates/operations/tests/report_authority.rs` in
`ratatoskr-platform`.

## Secrets

- The secrets are the Obsidian account password, the MFA code and the end-to-end encryption password. None of
  them appears in an event, an operation report, a log line, an error envelope or a metrics label of notes.
- `notes.connection_secrets` holds the two passwords only as ciphertext with a nonce. Without the key file they
  cannot be decrypted. The MFA code is never stored.
- The login and the cleanup run as the oneshot units `ratatoskr-notes-login@<connection id>.service` and
  `ratatoskr-notes-cleanup@<connection id>.service`.
- The two passwords reach the login unit only through `LoadCredential=`, from files that only the notes service
  user can read and that are gone after the unit stops. They never appear in a command line. Only the one-time
  MFA code may.

| Login failure | Code |
|---|---|
| an MFA code is needed | `notes.sync.mfa_required` |
| wrong end-to-end password | `notes.sync.e2e_password_wrong` |
| no such remote vault | `notes.sync.vault_not_found` |
| any other failure, for example a wrong password or MFA code | `notes.sync.login_failed` |

A failed login has exactly one of these codes, and no connection becomes active.

Tests: `services/notes/tests/secret_custody.rs` in `ratatoskr-notes`.

## The sync channel

- The host is a device named `ratatoskr-<connection id>` in the Obsidian Sync history.
- While the write mode is off, the client runs in the mode `pull-only`: it never uploads a local edit, and the next
  pull restores the remote bytes. The mode with writes on is in
  [notes-write-delivery](notes-write-delivery.md).
- The `.obsidian` configuration of the vault is never synced (`ob sync-config --configs ""`).
- When the client logs `Failed to authenticate:` for 5 minutes, notes stops the sync unit, marks the
  connection `login_expired` with the code `notes.sync.login_expired`, and waits for the owner. It never starts a
  new login by itself.

Tests: `services/notes/tests/sync_supervisor.rs` in `ratatoskr-notes`.

## Disconnecting and events

- `DELETE /v1/notes/connections/{id}` stops the sync unit, lets the cleanup unit delete the working tree and the
  client state, and deletes the ciphertext. When the cleanup fails, nothing is committed, and the owner can send
  the request again.
- `evt.notes.vault.connected.v1` goes out once when a connection becomes active, and
  `evt.notes.vault.disconnected.v1` once when it is removed.
- Both carry `tenant_id` `user:<id>`, the connection id, the channel and the display name of the vault, and
  nothing else about it. The contract refuses an unknown field.

Tests: `services/notes/tests/connections.rs` in `ratatoskr-notes`, `tools/contractsc/tests/fixtures.rs` in
`ratatoskr-contracts`.
