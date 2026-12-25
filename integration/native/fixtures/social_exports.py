"""Synthetic Data Exports of Instagram and Threads for the native smoke. usage: social_exports.py OUTDIR

Writes instagram-export.zip and threads-export.zip in the shape that docs/plans/social-export-shapes.md calls new: one list of saved posts whose entries have a timestamp and label_values. All content is invented. Archives have fixed timestamps, so their digests are stable. Each list holds three posts:

  1. the post that flow F5 captures with a text (Csmoketext1), with an older text;
  2. a new post with a text whose UTF-8 bytes are written as Latin-1 characters, as Meta writes most of them;
  3. a new post with an empty caption."""
import json, pathlib, sys, zipfile

STAMP = (2026, 8, 31, 0, 0, 0)
SAVED_AT = 1_750_000_000  # 2025-06-15, before every capture of the flow

def damaged(text): return text.encode("utf-8").decode("latin-1")

def entry(link, caption, saved_at):
    return {"timestamp": saved_at, "media": [], "fbid": "17900000000000001", "label_values": [
        {"label": "URL", "value": link, "href": link},
        {"label": "Caption", "value": caption},
        {"label": "Title", "value": ""},
        {"title": "Hashtags", "dict": []},
        {"title": "Owner", "dict": [{"title": "", "dict": [
            {"label": "URL", "value": ""}, {"label": "Name", "value": "Synthetic Creator"}, {"label": "Username", "value": "synthetic.creator"}]}]}]}

def write_export(path, member, link):
    posts = [entry(link("Csmoketext1"), "An older smokewort caption from the export.", SAVED_AT),
             entry(link("Cexportnew1"), damaged("A smokewort caf\u00e9 that only the export names."), SAVED_AT + 60),
             entry(link("Cexportbare1"), "", SAVED_AT + 120)]
    with zipfile.ZipFile(path, "w", compression=zipfile.ZIP_DEFLATED) as archive:
        info = zipfile.ZipInfo(member, STAMP); info.compress_type = zipfile.ZIP_DEFLATED; info.create_system = 3
        info.external_attr = 0o100600 << 16
        archive.writestr(info, json.dumps(posts, ensure_ascii=True, indent=1).encode())

if __name__ == "__main__":
    out = pathlib.Path(sys.argv[1]); out.mkdir(parents=True, exist_ok=True)
    write_export(out / "instagram-export.zip", "your_instagram_activity/saved/saved_posts.json", lambda code: f"https://www.instagram.com/p/{code}/")
    write_export(out / "threads-export.zip", "threads/saved_threads.json", lambda code: f"https://www.threads.com/t/{code}")
