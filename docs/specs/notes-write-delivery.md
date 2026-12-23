# Notes write delivery

How a write that `ratatoskr-notes` checked reaches the Obsidian vault, how the channel acknowledges or refuses it,
and how notes tells its own echo from a new change. The write itself is in
[notes-write-command](notes-write-command.md).

## Delivery and acknowledgement

- A write goes only through the one channel of its connection. It stays pending until that channel acknowledges it
  with the hash that the file has in the vault after the operation.
- While a device is offline, the operation stays `running` with the stage `awaiting_device`, and it succeeds after
  the device connects and acknowledges. Notes sets no time limit. But when notes reports nothing for the stale window
  of Platform (default 24 hours), Platform ends the operation as `failed` with `platform.operation.stale`, while the
  write stays in the queue of the device.
- When the acknowledged hash differs from the expected one, for example because a plugin formatted the file, the
  acknowledged bytes become current and get one `evt.notes.file.changed.v1`. The expected revision never becomes
  current. The operation succeeds with the acknowledged hash and the warning `notes.write.transformed`.
- When the channel refuses, the previous revision stays current. A base mismatch raises a conflict; any other
  refusal fails the operation with the typed error of the channel.

Tests: `services/notes/tests/delivery_plugin.rs`, `services/notes/tests/echo.rs`,
`services/notes/tests/write_pending.rs` in `ratatoskr-notes`.

## Sync channel

- With write mode on, the Headless client runs in the mode `bidirectional` with the conflict strategy `conflict`.
  With write mode off it runs in the mode `pull-only`. Notes sets this with `ob sync-config`.
- Notes writes a file into the working tree only under a per-file lock, only when the file still has the base hash
  of the write, and only through a temporary file in the same folder and an atomic rename. A reader sees the old
  or the new bytes, never a mix.
- When the file changed before the write, notes does not write it and raises a conflict.
- A symbolic link in the path fails the write with `notes.write.unsafe_path`. A `set_property` on a file that is not
  UTF-8 or has an unterminated frontmatter fails with `notes.write.unsupported`.

Tests: `services/notes/tests/sync_mode.rs`, `services/notes/tests/sync_write.rs` in `ratatoskr-notes`.

## Echo of an own write

- An inbound change with the path and the hash of a pending write that was delivered through the same channel is
  the acknowledgement of that write. There is one revision and one event for it.
- On `sync`, the operation reports `awaiting_obsidian` while it waits for the echo.
- On `sync`, after notes landed the write in the working tree, the next change of its path that the watcher
  reports is the acknowledgement, also with another hash. Those bytes become current with the warning
  `notes.write.transformed`.
- A change of the path with another hash before the write landed fails the write as a conflict.

Tests: `services/notes/tests/echo.rs` in `ratatoskr-notes`.

## Device queue

- Notes holds the writes for a `plugin` or `cli` connection in one ordered queue. The device reads it with
  `GET /v1/notes/connections/{connection_id}/device-operations?after=<cursor>`, at most 256 operations at a time.
- It reports each result with
  `POST /v1/notes/connections/{connection_id}/device-operations/{operation_id}/result`.
- Only the registered device of the connection reads or answers the queue. Any other device gets 404.
- When a result names bytes that notes does not hold, the answer is 409 `notes.channel.bytes_missing` with the
  extension `missing_sha256`. The device uploads those bytes and sends the result again.

Tests: `services/notes/tests/delivery_plugin.rs` in `ratatoskr-notes`.

## Applying on a device

- Before it applies an operation, the plugin or the agent compares the hash of the local file with the base hash.
  When they differ, it does not apply the operation, reports `base_mismatch` with the local hash, and sends the
  local file through its change channel. A write that is already applied, because an earlier result was lost, is
  reported as `applied`.
- For a `rename` and a `move`, the operation lists the linking notes in `rewrites`. The device checks the base hash
  of each one too, and one stale note stops the whole operation. The result names what happened to each note; a note
  that it does not name counts as not applied.
- The plugin renames and moves with Obsidian's `fileManager.renameFile`, so Obsidian updates the links. It
  reports the hash of the renamed file and sends every file whose links changed through the change channel.

| Operation | Export agent |
|---|---|
| `create` | `obsidian create` |
| `rename` | `obsidian rename`, for example `obsidian vault=<name> rename path=Projects/Alpha.md name=Apollo` |
| `move` | `obsidian move` |
| `delete` | `obsidian delete`, never with `permanent`: the file goes to the trash |
| `set_property` | `obsidian property:set` or `property:remove` |
| `update` | an atomic file write |

- When Obsidian does not run or its CLI is not enabled, the agent leaves every operation in the queue and never
  starts Obsidian for a write. The stage stays `awaiting_device`, because notes sees only that the device has not
  reported.

Tests: `tests/apply-operation.test.ts` in `ratatoskr-obsidian-plugin`,
`Tests/AgentCoreTests/ObsidianCliApplyTests.swift` in `ratatoskr-export-agent`.
