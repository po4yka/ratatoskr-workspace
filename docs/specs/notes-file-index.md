# Notes file index

What the index of a connected vault holds, how its links resolve, and how a client reads files and the index
through Edge. The rules copy Obsidian.

## Content

The index of a current Markdown file holds:

- the frontmatter as JSON, and the `aliases` values;
- the tags of the text and of the `tags` key;
- the headings with their levels, and the block ids;
- every outgoing link and embed, with its target, heading or block: `[[name]]`, `[[name|alias]]`,
  `[[name#heading]]`, `[[name#^block]]`, `![[embed]]` and Markdown links to relative paths.

Code spans, fenced, tilde and indented code blocks, HTML comments and `$$` math give no tags and no links. Links
and tags inside `%% comments %%` are indexed, because Obsidian indexes and rewrites them.

Tests: `crates/notes-index/tests/parse.rs` in `ratatoskr-notes`.

## Link resolution

A target resolves to the first of these that matches, without regard to letter case:

1. the exact vault path;
2. a file with that name in the folder of the linking file;
3. the only file with that name;
4. the shortest path among the files with that name.

- For example, with `A/Note.md` and `B/C/Note.md`, `[[Note]]` in `Root.md` means `A/Note.md`, and in
  `B/C/Other.md` it means `B/C/Note.md`.
- A link without a match is recorded as unresolved. An alias never resolves a target.
- For every fixture vault under `crates/notes-index/tests/fixtures/obsidian-<version>/`, the links, backlinks,
  tags and properties equal the metadata cache of that Obsidian version (`metadata.json`).

Tests: `crates/notes-index/tests/resolve.rs`, `crates/notes-index/tests/golden.rs` in `ratatoskr-notes`.

## Reading

Clients read only through Edge on `/v1/notes`, and each route returns only data of the authenticated owner:

- the connections of the owner with their status;
- the current files of a connection with paths and revisions;
- the bytes of a file at the current or a named revision;
- the index of a file with its backlinks.

A connection of another owner answers 404. The file routes are read-only: `PUT` and `DELETE` get 405 and create no
revision. A change goes through the [write command](notes-write-command.md).

Tests: `services/notes/tests/read_api.rs` in `ratatoskr-notes`.
