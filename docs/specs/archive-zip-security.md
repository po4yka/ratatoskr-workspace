# Archive ZIP security

How the four archive readers (ChatGPT, Claude, Instagram and Threads) stay on a ZIP library without a known advisory and
keep their bounded reading of each entry.

## The dependency

- Every tracked lock file of the four repositories, the one of a separate fuzz workspace included, resolves `zip` 9.0.0
  or a later reviewed release with the fix. The affected release is 8.6.0.
- The dependency-policy gate (`cargo deny`) passes without an exception for RUSTSEC-2026-0367, RUSTSEC-2026-0368 or
  RUSTSEC-2026-0369.
- The CI of Instagram and its `DEVELOPMENT.md` run `cargo metadata` with `--locked` on `fuzz/Cargo.toml`. This fails when
  the archive dependency or the contracts pin moved and the fuzz lock did not.

## Extraction

- Entry reads are bounded, paths are validated, and content is staged in a private place.
- A reader never uses the bulk extraction of the ZIP library and never restores the Unix permissions that an archive
  supplies.
- Path traversal, special files and archives above the resource limits are refused.

## File names

- An entry whose UTF-8 flag marks bytes that are not valid UTF-8 is refused with the reader's typed archive error,
  before any extracted content is staged. The name is never replaced with a lossy or an empty string.
- ChatGPT and Threads decode a name without the flag as CP437, even when its bytes are also valid UTF-8. The bytes
  C3 A9 become `├⌐`, never `é`.
- A valid Unicode Path extra field supplies the name instead.

Tests: `ratatoskr-chatgpt/crates/chatgpt-archive/tests/archive_intake.rs`,
`ratatoskr-claude/crates/claude-archive/tests/archive_inspection.rs`,
`ratatoskr-instagram/crates/instagram-archive/tests/archive_filenames.rs`,
`ratatoskr-threads/crates/threads-archive/tests/data_export.rs`.
