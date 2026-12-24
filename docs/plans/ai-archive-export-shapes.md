# Shapes of the ChatGPT and Claude exports

What public sources say about both exports, for rows 1 and 2 of [wave 4](close-product-gaps-4-integrations.md). The parsers
are written from this page, and no file of the owner is needed for that. Neither provider documents its JSON, so each fact is
an observation of other people, read on 2026-12-24. "Verify" marks a point on which the sources disagree or are silent.

## ChatGPT

- **Container:** one ZIP, or an outer ZIP that wraps `Conversations__*.zip` and `Files__*.zip` ([1], [2]). An outer ZIP over
  4 GiB can have wrapped offsets, which common ZIP readers refuse ([2]).
- **Conversations:** `conversations-000.json`, `-001` and so on since February 2026, `conversations.json` before ([1], [3]).
  Each is an array. `export_manifest.json` names the parts in `logical_files` ([4]).
- **Tree:** `mapping` holds nodes with `id`, `message`, `parent`. New exports have no `children` ([1], [4]). Build the tree from
  `parent`; `current_node` marks the shown branch. The root has a null message, and some records have no `mapping`.
- **Message:** `id`, `author` (`role`, `name`), `create_time`, `content` (`content_type`, `parts`), and `metadata` with
  `model_slug`, `attachments` and `content_references`.
- **Content types:** `text`, `multimodal_text`, `code`, `execution_output`, `thoughts`, `reasoning_recap`,
  `user_editable_context`, `tether_quote`, `tether_browsing_display`. The text of `thoughts` and `reasoning_recap` is outside
  `parts`; verify the field.
- **Assets:** `asset_pointer` is `file-service://file-<id>` or `sediment://file_<hex>`, also nested in audio parts. The bytes
  are in `file-<id>.dat`; verify the name for `sediment`. `conversation_asset_file_names.json` gives the original names ([4]).
- **Copies:** a workspace merge repeats conversations under new ids. Message ids stay the same ([4]).
- **Not found:** projects with their names and instructions, and the records of Canvas.

## Claude

- **Container:** several ZIP files, listed in `manifest.json`. Files in different parts can have the same name ([5]). Older
  exports are one ZIP with `conversations.json`, `projects.json` and `users.json`. New ones have `projects/<uuid>.json` ([7]).
- **Conversation:** `uuid`, `name`, `summary`, `created_at`, `updated_at`, `account`, `chat_messages`. Verify `project_uuid`.
- **Message:** `uuid`, `parent_message_uuid`, `sender` (`human`, `assistant`), `created_at`, `text`, `content`, `attachments`,
  `files`. Read `content`, because `text` has a placeholder where a tool or a thinking block was ([8]).
- **Blocks:** `text`, `thinking` (its text is in `thinking`), `tool_use` (`name`, `input`), `tool_result` (`content`,
  `is_error`), `voice_note`, `image`, `document`, `injected_prompt_block` ([6], [9]).
- **Branches:** one source says that edits stay in the array ([10]), another that it is linear ([8]). Follow the parents.
- **Files:** never the uploaded bytes ([5]). `attachments` has `file_name` and `extracted_content` ([9]).
- **Projects:** `uuid`, `name`, `description`, `prompt_template`, and `docs` with `filename` and `content` ([11]).
- **Artifacts:** `tool_use` named `artifacts`, with `command`, `id`, `title`, `type`, `content`, `old_str`, `new_str` ([10]), and
  `<antArtifact>` in the text of older chats ([7]). The list of artifacts has links without their text ([5]).
- **Size:** one account had 452 MB in `conversations.json` and single conversations of 65 MB ([6]).

## What our services do not accept today

- ChatGPT needs `conversations.json` at the root, does not open nested archives, and reads each entry whole into memory.
- Claude reads only the first `.json` entry of an archive, and cannot join the parts of one export.
- Claude parses `created_at` with `WireTimestamp`, which refuses a fraction that ends in 0 (`…00.123450Z`) and an offset
  (`+00:00`). Such a conversation or message is stored without its time, and nothing reports it (`reparse.rs`).
- Platform refuses an archive above 2 GiB (`DEFAULT_MAX_ARCHIVE_BYTES`). One source had a 5 GB ChatGPT export ([2]).

## Rules for the parsers

- Fixtures are written by hand from this page. No sample file of another project is copied.
- An unknown field, block or file is kept and counted, and the import is then reported as incomplete.
- The support claim names its evidence as public, and the specs of the owner fixture in both repositories change with it. The
  first import of the owner is the proof. The shape script in `ratatoskr-chatgpt` helps if that import reports unknown records.

[1]: https://github.com/marelucent/chatgpt-export-reader/issues/3
[2]: https://github.com/temnoon/openai_export_parser
[3]: https://community.openai.com/t/decoding-exported-data-by-parsing-conversations-json-and-or-chat-html/403144?page=2
[4]: https://github.com/bh8121/chatgpt-export-2026
[5]: https://support.claude.com/en/articles/9450526-how-can-i-export-my-claude-data
[6]: https://modelbrain.net/articles/how-to-export-claude-conversations.html
[7]: https://github.com/bighydro/logbook/pull/305
[8]: https://www.evenfall.ai/guides/export-claude-conversations
[9]: https://github.com/osteele/claude-chat-viewer/blob/main/src/schemas/chat.ts
[10]: https://dev.to/ashimanski/reading-claudes-conversationsjson-branches-artifacts-and-a-node-script-to-markdown-5a8d
[11]: https://github.com/tyashin/Claude-export-data-parser
