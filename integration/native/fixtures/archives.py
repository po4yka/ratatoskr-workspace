"""Synthetic ChatGPT and Claude archives for the native smoke. usage: archives.py OUTDIR

All content is invented. Archives are stored (uncompressed) ZIPs with fixed timestamps so digests are stable. Besides the single archives of flow F1 there is a cumulative series per provider (R3-06): export 2 repeats everything export 1 held and adds a conversation, export 3 does the same again, so deleting the oldest export must not make a conversation that a retained export still holds unsearchable. Tenant 2 gets one export per provider with distinct ids and a distinct word, which is how a flow shows that identical bytes of two tenants stay isolated.

`chatgpt-conversations-only.zip` has the publicly described shape of the real ChatGPT export. Every other ChatGPT archive has the synthetic schema, which the service recognizes only by its marker file."""
import hashlib, json, pathlib, sys, zipfile

out = pathlib.Path(sys.argv[1]); out.mkdir(parents=True, exist_ok=True)
STAMP = (2026, 8, 31, 0, 0, 0)

def dump(v): return json.dumps(v, ensure_ascii=True, sort_keys=True, separators=(",", ":")).encode() + b"\n"

def write_zip(name, members):
    with zipfile.ZipFile(out / name, "w", compression=zipfile.ZIP_STORED) as z:
        for n in sorted(members):
            info = zipfile.ZipInfo(n, STAMP); info.compress_type = zipfile.ZIP_STORED; info.create_system = 3
            info.external_attr = 0o100600 << 16
            data = members[n]
            z.writestr(info, data if isinstance(data, bytes) else dump(data))

def conv(tag, word, extra=""):
    return {"id": f"conversation-{tag}", "title": f"{word.capitalize()} planning notes", "mapping": {f"message-{tag}": {
        "id": f"message-{tag}", "parent": None, "message": {"id": f"message-{tag}", "author": {"role": "user"},
        "content": {"parts": [f"We decided to plan the {word} expedition for April. {extra}"]}}}}}

def exported_conv(tag, word, hidden):
    """One conversation in the shape of the real export: a root without a message, a question, a thought that must stay in the archive, and an answer."""
    def node(name, parent, role, content):
        return {"id": name, "parent": parent, "children": [], "message": {"id": f"message-{name}", "author": {"role": role, "name": None, "metadata": {}},
                "create_time": 1787990400.5, "content": content, "metadata": {}, "recipient": "all"}}
    question = node(f"{tag}-1", f"{tag}-0", "user", {"content_type": "text", "parts": [f"We decided to plan the {word} expedition for April."]})
    thought = node(f"{tag}-2", f"{tag}-1", "assistant", {"content_type": "thoughts", "thoughts": [{"summary": "Invented", "content": f"Think about the {hidden} first.", "finished": True}]})
    answer = node(f"{tag}-3", f"{tag}-2", "assistant", {"content_type": "text", "parts": ["April is a good month."]})
    return {"id": f"conversation-{tag}", "conversation_id": f"conversation-{tag}", "title": f"{word.capitalize()} planning notes", "create_time": 1787990400.25, "update_time": 1787994000.0,
            "mapping": {f"{tag}-0": {"id": f"{tag}-0", "parent": None, "children": [], "message": None}, f"{tag}-1": question, f"{tag}-2": thought, f"{tag}-3": answer}, "current_node": f"{tag}-3"}

# The file that only an archive of the synthetic ChatGPT schema has. Without it the service reads the archive as a real export.
MARKER = "ratatoskr-synthetic-export.json"
def write_synthetic_chatgpt(name, members):
    write_zip(name, {**members, MARKER: {}})

def project(tag, word, assets):
    return {"id": f"project-{tag}", "title": f"{word.capitalize()} logistics project", "description": "Invented fixture only",
            "instructions": [{"id": f"instruction-{tag}", "kind": "instruction", "content": "Preserve evidence."}],
            "conversation_ids": [f"conversation-{tag}"], "asset_ids": assets}

NOTE = b"invented note body\n"
def declaration(tag):
    return [{"id": f"asset-{tag}", "kind": "uploaded", "display_name": "note.txt", "archive_path": "assets/note.txt",
             "media_type": "text/plain", "length_bytes": len(NOTE), "sha256": hashlib.sha256(NOTE).hexdigest()}]

# ChatGPT
write_zip("chatgpt-conversations-only.zip", {"conversations-000.json": [exported_conv("cgonly", "marmot", "walrus")], "user.json": {"id": "user-invented"}, "chat.html": b"<html></html>\n"})
write_synthetic_chatgpt("chatgpt-full.zip", {
    "conversations.json": [conv("cgfull", "quokka")],
    "projects.json": [project("cgfull", "quokka", ["asset-cgfull"])],
    "canvas.json": [{"id": "canvas-cgfull", "project_id": "project-cgfull", "conversation_id": "conversation-cgfull",
                     "content": ["# Inert Canvas", {"kind": "code", "text": "never execute"}]}],
    "assets.json": declaration("cgfull"), "assets/note.txt": NOTE})
write_synthetic_chatgpt("chatgpt-asset-missing.zip", {
    "conversations.json": [conv("cgmiss", "zanzibar")],
    "projects.json": [project("cgmiss", "zanzibar", ["asset-cgmiss"])],
    "assets.json": declaration("cgmiss")})
# multi-chunk: > 2 chunks at the 65536 minimum chunk size (padding lives in an inert asset)
pad = (b"padding-line-for-a-multi-chunk-upload\n" * 6000)
big_decl = [{"id": "asset-cgbig", "kind": "uploaded", "display_name": "pad.txt", "archive_path": "assets/pad.txt",
             "media_type": "text/plain", "length_bytes": len(pad), "sha256": hashlib.sha256(pad).hexdigest()}]
write_synthetic_chatgpt("chatgpt-multichunk.zip", {
    "conversations.json": [conv("cgbig", "narwhal")],
    "projects.json": [project("cgbig", "narwhal", ["asset-cgbig"])],
    "assets.json": big_decl, "assets/pad.txt": pad})

# Claude (a ZIP holding one synthetic consumer export JSON)
KB = b"garden plan"
def claude_export(tag, word, knowledge):
    return {"schema": "claude-export-2026-08-synthetic",
            "projects": [{"id": f"project-{tag}", "name": f"{word.capitalize()} plans", "description": "Seasonal notes",
                          "instructions": "Use metric units.", "knowledge_files": knowledge}],
            "conversations": [{"id": f"conversation-{tag}", "project_id": f"project-{tag}", "title": f"{word.capitalize()} calendar",
                               "created_at": "2026-08-01T08:00:00Z",
                               "messages": [{"id": f"message-{tag}-1", "role": "user",
                                             "content": [{"type": "text", "text": f"When should the {word} be planted?"}]},
                                            {"id": f"message-{tag}-2", "parent_id": f"message-{tag}-1", "role": "assistant", "model": "claude-synthetic",
                                             "content": [{"type": "text", "text": "After the last frost."}]}]}]}
good_kb = [{"id": "knowledge-ok", "filename": "garden-plan.txt", "media_type": "text/plain",
            "sha256": hashlib.sha256(KB).hexdigest(), "bytes": list(KB)}]
write_zip("claude-complete.zip", {"export.json": claude_export("clcomp", "basil", good_kb)})
write_zip("claude-nofiles.zip", {"export.json": claude_export("clnone", "thyme", [])})
write_zip("claude-reference-only.zip", {"export.json": claude_export("clref", "sage", [
    {"id": "knowledge-ref", "filename": "seasonal-source.pdf", "media_type": "application/pdf"}])})
# A knowledge file whose declared digest does not match its bytes (R4-02: kept as a quarantined blob, never reported as backed up).
bad_kb = [{"id": "knowledge-bad", "filename": "mismatched.txt", "media_type": "text/plain",
           "sha256": hashlib.sha256(b"some other bytes").hexdigest(), "bytes": list(KB)}]
write_zip("claude-badkb.zip", {"export.json": claude_export("clbad", "rosemary", bad_kb)})
# not a zip, not an archive at all (importer must fail it permanently)
(out / "corrupt.zip").write_bytes(b"this is not a zip archive\n" * 40)

# Cumulative series (tenant 1) and the one export of tenant 2, for each provider.
def series_conv(tag, word):
    return conv(tag, word, extra="Series fixture.")

def chatgpt_series(n, words):
    convs = [series_conv(f"s{i}", words[i]) for i in range(n)]
    projects = [project(f"s{i}", words[i], []) for i in range(n)]
    return {"conversations.json": convs, "projects.json": projects, "canvas.json": []}

CG_WORDS = ["aardvark", "bobcat", "civet"]
for n in (1, 2, 3):
    write_synthetic_chatgpt(f"chatgpt-series-{n}.zip", chatgpt_series(n, CG_WORDS))
write_synthetic_chatgpt("chatgpt-u2.zip", {"conversations.json": [conv("u2cg", "tapir")], "projects.json": [project("u2cg", "tapir", [])], "canvas.json": []})
# One more export per provider for the in-flight deletion leg of F6 (R6-03): a conversation no earlier flow has imported.
write_synthetic_chatgpt("chatgpt-inflight.zip", {"conversations.json": [conv("ifcg", "quokka")], "projects.json": [project("ifcg", "quokka", [])], "canvas.json": []})

CL_WORDS = ["fennel", "garlic", "hyssop"]
for n in (1, 2, 3):
    exports = claude_export(f"cs{n}", CL_WORDS[n - 1], [])
    exports["projects"] = [claude_export(f"cs{i}", CL_WORDS[i], [])["projects"][0] for i in range(n)]
    exports["conversations"] = [claude_export(f"cs{i}", CL_WORDS[i], [])["conversations"][0] for i in range(n)]
    write_zip(f"claude-series-{n}.zip", {"export.json": exports})
write_zip("claude-u2.zip", {"export.json": claude_export("u2cl", "okapi", [])})
write_zip("claude-inflight.zip", {"export.json": claude_export("ifcl", "rowan", [])})
# The archive that a page of the web client sends in F1.
write_synthetic_chatgpt("chatgpt-browser.zip", {"conversations.json": [conv("webcg", "wombat")], "projects.json": [], "canvas.json": []})
# The archive of F9 has another word in the project than in its conversation, so that a search finds only one of them.
library = claude_export("libcl", "bracken", [])
library["projects"][0]["name"] = "Teasel plans"
write_zip("claude-library.zip", {"export.json": library})
write_zip("claude-browser.zip", {"export.json": claude_export("webcl", "yarrow", [])})
# An edited series per provider for flow F6. Export 2 changes the first message of a conversation and adds a second one. Export 3 shows the conversation as export 1 did, and the archive service keeps a message that a later export lacks, so it announces the message of export 2 under export 3. After the deletion of export 2 the service states the conversation again under export 1, the earliest archive that shows what is left. The harbour conversation changes only in export 4, which the user uploads after the deletion. The quay conversation starts in export 2 with the message that only export 2 has, so no analysis has seen the text that is left of it.
def edited_series(provider, words):
    earlier, deleted, kept, added, late = words
    def talk(tag, title, texts):
        texts = [f"We decided to follow the {text} along the coast." for text in texts]
        if provider == "chatgpt":
            nodes = {}
            for n, text in enumerate(texts, 1):
                name = f"message-edcg-{tag}-{n}"
                nodes[name] = {"id": name, "parent": f"message-edcg-{tag}-{n - 1}" if n > 1 else None, "message": {"id": name, "author": {"role": "user"}, "content": {"parts": [text]}}}
            return {"id": f"conversation-edcg-{tag}", "title": title, "mapping": nodes}
        messages = [{"id": f"message-edcl-{tag}-{n}", "role": "user", "content": [{"type": "text", "text": text}], **({"parent_id": f"message-edcl-{tag}-{n - 1}"} if n > 1 else {})} for n, text in enumerate(texts, 1)]
        return {"id": f"conversation-edcl-{tag}", "title": title, "created_at": "2026-08-01T08:00:00Z", "messages": messages}
    for n in (1, 2, 3, 4):
        talks = [talk("atlas", "Atlas notes", [f"{earlier} and the reef", deleted] if n == 2 else [earlier]),
                 talk("harbour", "Harbour notes", [f"{kept} and the {added}" if n == 4 else kept])]
        if n > 1:
            talks.append(talk("quay", "Quay notes", [late, deleted] if n == 2 else [late]))
        if provider == "chatgpt":
            write_synthetic_chatgpt(f"chatgpt-edited-{n}.zip", {"conversations.json": talks, "projects.json": [], "canvas.json": []})
        else:
            write_zip(f"claude-edited-{n}.zip", {"export.json": {"schema": "claude-export-2026-08-synthetic", "projects": [], "conversations": talks}})
edited_series("chatgpt", ("lynx", "ibex", "puffin", "kestrel", "ferry"))
edited_series("claude", ("stoat", "heron", "linnet", "plover", "barge"))
print(sorted(p.name for p in out.iterdir()))
