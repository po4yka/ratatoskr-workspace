# Shapes of the Instagram and Threads exports

Key facts for the parsers of the Data Export upload. The owner decided on 2026-12-25 that both archives can be uploaded.
Everything here comes from public sources, read on that day, because no real export may enter this repository. The samples
are synthetic. "Proven" means that a source worked with real exports or that Meta published it.

## Common rules

- Match a file by the end of its path. The folders lie at the root of the ZIP, and a repacked archive has one more folder.
- **Find a link by the shape of its URL, never by a label.** Label and key names depend on the language of the account.
- Text can be damaged: UTF-8 bytes written as Latin-1, so `é` arrives as `\u00c3\u00a9`. Most texts are affected, not all.
  Repair a string only when it decodes cleanly, and the names of the keys too.
- Accept the old and the new shape. Meta gives no date for the change; the first public trace of the new one is of May 2026.
- A large export can come as several ZIP files with the JSON in one of them. An archive without a supported file is
  therefore no error of the user. The names of the parts are not proven.
- The user picks categories, a period and the format. HTML is the default, so the instructions must say JSON. Only the
  category for saved items makes a small file: 383 entries took 922 KB. 858 photos and 30 videos took 617 MB.

## Instagram: `your_instagram_activity/saved/saved_posts.json`

Old shape, proven. A variant has `string_list_data` with `href`, `value` and `timestamp` in place of `string_map_data`.

```json
{"saved_saved_media":[{"title":"<owner>","string_map_data":{"Saved on":{"href":"https://www.instagram.com/p/<code>/","timestamp":1700000000}}}]}
```

New shape, proven. **It holds the caption**, so such a post can be analysed.

```json
[{"timestamp":1700000000,"media":[],"fbid":"<id>","label_values":[
  {"label":"URL","value":"https://www.instagram.com/reel/<code>/","href":"https://www.instagram.com/reel/<code>/"},
  {"label":"Caption","value":"<text>"},{"label":"Title","value":""},
  {"title":"Hashtags","dict":[]},
  {"title":"Owner","dict":[{"title":"","dict":[{"label":"URL","value":""},{"label":"Name","value":"<name>"},{"label":"Username","value":"<owner>"}]}]}]}]
```

`saved_collections.json` lists the collections: in the old shape a flat list under `saved_saved_collections` with a header
entry before its items, in the new one an entry for each collection with `{"title":"Media","dict":[...]}`.

The own posts (`posts_1.json`, `posts.json`) have no permalink and no id, and `posts.json` had wrong dates in a real
export. The API gives the own posts better, so a parser leaves these files out.

## Threads

The export exists in two forms: a folder `your_instagram_activity/threads/` in the export of Instagram, and a ZIP of its own
with `threads/` at the root. Both are proven.

`saved_threads.json`, new shape, proven: a list like the new shape of Instagram, with links of the form
`https://www.threads.com/t/<code>`. The author can be missing. The old shape has one source only, and the place of its link
is not proven: `{"text_post_app_text_post_app_saved_posts":[{"title":"","string_map_data":{...}}]}`.

`threads_and_replies.json`, proven: the text is `media[].title`, also without a picture. **There is no link, no id and no
author**, so an own post of the export cannot be joined with the same post of the API.

```json
{"text_post_app_text_posts":[{"media":[{"uri":"","creation_timestamp":1700000000,"title":"<text>",
  "text_app_post":{"is_reply":false,"reply_control":"everyone"},"cross_post_source":{"source_app":"THREADS"}}]}]}
```

## Sources

- [Schema of the export, published by Meta](https://www.facebook.com/dyi/schema-bundle/?format=ig): files and labels. Meta
  [changes it without compatibility](https://developers.facebook.com/documentation/data-portability/changelog).
- Parsers and notes: [chronicle](https://github.com/chronicle-app/chronicle/tree/HEAD/plugins/instagram),
  [context-use](https://github.com/onfabric/context-use/blob/HEAD/context_use/providers/instagram/saved/pipe.py),
  [Data donation, Utrecht University](https://github.com/d3i-infra/dd-education/blob/HEAD/packages/python/port/platforms/instagram.py),
  [printagram](https://github.com/hanssonfredrik/printagram/blob/HEAD/docs/instagram-access-update-2026-12.md),
  [threads-wrapped](https://github.com/haunchen/threads-wrapped/blob/HEAD/docs/plans/2026-11-30-yearly-wrapped-design.md),
  [threads-cli](https://github.com/zou-handy/threads-cli),
  [lifestream](https://github.com/shlokkhemani/lifestream/blob/HEAD/packages/connect/social/threads/threads.md).
- One more public repository with notes on the format has an export ZIP committed that looks real. Take no fixture from
  public repositories.

A first import of an own export is the proof of both parsers.
