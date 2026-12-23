# Notes link rewrite

Which links in a vault change when a file is renamed or moved through Ratatoskr. `ratatoskr-notes` computes the
rewrite, and the result must equal what Obsidian itself writes.

## Which links change

- A `rename` or a `move` rewrites, in the same write group, every wikilink (`[[name]]`, `[[name|alias]]`,
  `[[name#heading]]`, `[[name#^block]]`), embed (`![[name]]`) and Markdown link that resolved to the old path. Each
  then resolves to the new path.
- A link to another file is also written again when the rename changes what it resolves to, for example because its
  name became ambiguous. It keeps naming the file that it named before.
- A link whose resolution does not change stays as it is. Text in code is not a link and does not change.
- Known limit: links in the frontmatter are not rewritten.

## What stays

- A rewritten link keeps its alias, heading, block reference and display text. No byte outside the link targets
  changes.
- The target is written in Obsidian's default form `shortest`: when a second `Plan.md` exists, `[[Plan]]` becomes
  `[[Archive/Plan]]`.
- Known limit: notes does not read the vault setting `newLinkFormat`. It writes `shortest` also in a vault set to
  `relative` or `absolute`. The fixtures for those two test only the rewrite library.
- One case differs from Obsidian on purpose: a link nested in another link (a wikilink in the text of a Markdown
  link, or a Markdown link in the alias of a wikilink). Notes rewrites the inner link inside the new text of the
  outer one. Obsidian 1.14.4 loses the inner rewrite and corrupts the note, so no fixture records this case.

Tests: `crates/notes-index/tests/rewrite.rs`, `services/notes/tests/link_rewrite_golden.rs` in `ratatoskr-notes`.

## One write group

- The rename and all its rewrites are one group. It waits until it is at the head of the queue of every file that
  it changes.
- When the base check fails for any file, notes delivers nothing and raises one conflict. `path` names the first
  stale file, and `stale_paths` lists every stale file, in the event and in `GET /v1/notes/conflicts/{id}`.
- The result lists each changed path with its new revision hash.
- Each revision becomes current only when the channel acknowledges it. When the channel applied only a part, the
  applied files are current, the others keep their revision, the operation fails with
  `notes.write.partially_applied`, and one conflict names the files that were not applied.

Tests: `services/notes/tests/link_rewrite_atomic.rs` in `ratatoskr-notes`.

## Golden fixtures

- A fixture holds a vault before the operation, the operation, the vault after it, the Obsidian version and the
  vault settings. The real Obsidian app produced the result with `fileManager.renameFile`, the call behind
  `obsidian move` and `obsidian rename`.
- The rewrite must produce the result of every fixture byte for byte. The test names the fixture and the first
  file that differs.
- The corpus covers at least: `shortest` links with and without a name collision, the relative and the absolute
  link setting, aliases, headings, block references, embeds of notes and of attachments, Markdown links with
  encoded spaces, names that differ only in letter case, links in code, and NFD against NFC. A missing case fails
  the suite.
- Only the documented recording script creates a fixture, with a checksum list of the result. A fixture that was
  edited by hand fails the suite.

Tests: `services/notes/tests/link_rewrite_golden.rs` in `ratatoskr-notes`.
