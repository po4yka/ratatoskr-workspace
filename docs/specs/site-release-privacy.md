# Site release privacy

What a site release must never contain, and how links, embeds, comments, frontmatter and attachments are filtered
before `ratatoskr-sites` renders a page. A release is public: anyone can read everything in it.

## Nothing from an unselected file

- A release holds no data that the builder read from a file that the publication does not select: not its
  content, frontmatter, headings, block ids, tags, title, vault path, slug, digest or size, and not the fact
  that it exists. The rule covers the release document, the pages, the search index and the assets.
- The only text in a release comes from selected files or from the builder itself.

Tests: `crates/release/tests/privacy.rs` with the canary vault `fixtures/privacy-vault/`, in `ratatoskr-sites`.

## Links and embeds

- A link to an unselected note, or to a heading or block of one, is rendered exactly like a link whose target
  does not exist: plain text without a target. The text is the author's alias, or else the link text as written,
  without brackets. Nothing read from the target is added, and the AST and the HTML are byte-identical in the
  two cases.
- An embed (`![[name]]`, `![[name#heading]]`, `![[name#^block]]` or `![alt](path)`) of a note or an attachment
  that the release does not publish is removed without a trace: no placeholder, no alternative text from the
  target, no empty element.

## Comments

- Every Obsidian comment (`%% … %%`, inline or over several lines) and every HTML comment (`<!-- … -->`) is
  removed before the page is parsed. A comment marker in a code span or a fenced code block stays as code.
- A link inside a comment makes no outgoing link and no backlink, also when the notes index lists it.

## Frontmatter

- A page carries only the frontmatter fields on the allowlist of its publication. The default allowlist is
  `title`, `description`, `tags`, `aliases`, `date`, `updated` and `cover`. The owner can add names.
- The builder reads `publish` and `slug` and never publishes them as fields, also when the owner adds the names.
- Tags are published only as the page carries them. A release has no tag list that includes tags of unselected
  files.

## Attachments

- An attachment is in a release only when a page of that release embeds it or links to it after the filters
  above. An attachment under `.obsidian/` or in an excluded folder is never published.
- A page names an asset only as `assets/<sha256 hex>`, never by its vault path.
- Bytes that a selected and an unselected note both use are published once, for the selected note only. The
  asset route answers not-found for an attachment that only an unselected note uses.

## HTML

- The HTML body holds only elements and attributes of a closed allowlist. It never holds a `script`, `style`,
  `iframe`, `object`, `embed` or `form` element, an `on*` attribute, or a URL that is not `https`, `http`,
  `mailto` or a relative reference. Raw HTML in a note passes through the same allowlist.
- A Dataview or other plugin query block is rendered as a code block and never run.

Tests: `crates/release/tests/sanitise.rs`, `crates/release/tests/allowlist.rs` in `ratatoskr-sites`.

## Every build starts again

Each build parses, filters and renders every selected page and reuses no page that an earlier build rendered. It
reads the current revisions of the vault connection, except where [site-publications](site-publications.md) makes
it read the released ones. This is why a page that did not change still loses the
link to a note that left the publication, and the backlink from it. A later change that adds page reuse must keep
both of these true.
