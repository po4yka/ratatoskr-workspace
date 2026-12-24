"""The three fakes of the reading path profile: the web site, the model provider and the Bot API.

usage: fakes.py pages PORT | model PORT | bot PORT

- `pages` serves the synthetic pages of content.py. It has a container of its own.
- `model` answers `/chat/completions` from the script in content.py and `/embeddings` from its concept
  table. `GET /calls` lists the calls it has received, `POST /release` ends a held call, and
  `POST /embeddings/fail` and `/embeddings/work` switch the embeddings.
- `bot` records `sendMessage` and `editMessageText` and lists them at `GET /messages`. A recorded message
  can hold a sign-in code, so the list lives in memory only and nothing of it is logged.

Nothing here is Telegram, a language model or an embedding model.
"""
import json
import math
import re
import sys
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import content

DIMENSIONS = 1536
HOLD_SECONDS = 90
BOT = {
    "id": 700100200,
    "is_bot": True,
    "first_name": "Ratatoskr",
    "username": "ratatoskr_test_bot",
    "can_join_groups": True,
    "can_read_all_group_messages": False,
    "supports_inline_queries": False,
    "can_connect_to_business": False,
    "has_main_web_app": False,
}


def meaning(text):
    """A unit vector with one axis for each concept, and a small common axis that gives any text a direction."""
    words = re.findall(r"\w+", text.lower())
    vector = [0.0] * DIMENSIONS
    vector[-1] = 0.1
    for axis, stems in enumerate(content.CONCEPTS):
        vector[axis] = float(sum(word.startswith(stems) for word in words))
    length = math.hypot(*vector)
    return [value / length for value in vector]


def answer(prompt, page):
    """The scripted analysis of `page`, and the fragments whose block the prompt does not hold."""
    blocks = [(int(number), line) for number, line in re.findall(r"^block (\d+) (.*)$", prompt, re.M)]
    points, missing = [], []
    for point in page.key_points:
        escaped = json.dumps(point.fragment, ensure_ascii=False)[1:-1]
        cited = [number for number, line in blocks if point.fragment in line or escaped in line]
        if not cited:
            missing.append(point.fragment)
        points.append({"text": point.text, "source_block_indexes": cited[:1] or [blocks[0][0]]})
    return {"summary": page.summary, "key_points": points}, missing


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *_):
        pass

    def reply(self, status, body, media_type="application/json"):
        data = body if isinstance(body, bytes) else json.dumps(body, ensure_ascii=False).encode()
        self.send_response(status)
        self.send_header("Content-Type", media_type)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def request_json(self):
        raw = self.rfile.read(int(self.headers.get("Content-Length", 0)))
        return json.loads(raw or b"{}")

    def do_GET(self):
        if self.path == "/health":
            return self.reply(200, {"ok": True})
        return self.get()

    def get(self):
        self.reply(404, {"error": "not found"})


class Pages(Handler):
    def get(self):
        page = next((page for page in content.PAGES if page.path == self.path), None)
        if page is None:
            return self.reply(404, b"not found", "text/plain")
        # No charset in the header: the page declares its own, as an old site does.
        return self.reply(200, page.html(), "text/html")


class Model(Handler):
    lock = threading.Lock()
    calls = []
    release = threading.Event()
    embeddings_work = True

    def get(self):
        if self.path == "/calls":
            with self.lock:
                return self.reply(200, list(self.calls))
        return self.reply(404, {"error": "not found"})

    def record(self, **call):
        with self.lock:
            call["sequence"] = len(self.calls) + 1
            self.calls.append(call)
        return call

    def do_POST(self):
        request = self.request_json()
        if self.path == "/release":
            self.release.set()
            return self.reply(200, {})
        if self.path in ("/embeddings/fail", "/embeddings/work"):
            Model.embeddings_work = self.path.endswith("work")
            return self.reply(200, {})
        if self.path == "/v1/embeddings":
            return self.embeddings(request)
        if self.path == "/v1/chat/completions":
            return self.completion(request)
        return self.reply(404, {"error": "not found"})

    def embeddings(self, request):
        texts = request["input"]
        texts = [texts] if isinstance(texts, str) else texts
        self.record(kind="embeddings", texts=len(texts), answered=self.embeddings_work)
        if not self.embeddings_work:
            return self.reply(400, {"error": {"message": "the fake embeddings are switched off"}})
        rows = [{"object": "embedding", "index": index, "embedding": meaning(text)} for index, text in enumerate(texts)]
        return self.reply(200, {"object": "list", "data": rows, "model": request.get("model"), "usage": {"prompt_tokens": 8, "total_tokens": 8}})

    def completion(self, request):
        prompt = str(request["messages"][-1]["content"])
        page = next((page for page in content.PAGES if json.dumps(page.title, ensure_ascii=False) in prompt), None)
        if page is None:
            self.record(kind="completion", path=None)
            return self.reply(400, {"error": {"message": "no scripted answer for this document"}})
        with self.lock:
            first = not any(call.get("path") == page.path for call in self.calls)
        scripted, missing = answer(prompt, page)
        call = self.record(kind="completion", path=page.path, missing=missing, held=page.hold and first)
        if call["held"]:
            self.release.wait(HOLD_SECONDS)
            call["held"] = False
        if page.refuse_first and first:
            scripted = {"summary": page.summary, "key_points": []}
        self.reply(200, {
            "id": f"scripted-{call['sequence']}",
            "model": request.get("model"),
            "choices": [{"index": 0, "finish_reason": "stop", "message": {"role": "assistant", "content": json.dumps(scripted, ensure_ascii=False)}}],
            "usage": {"prompt_tokens": 200, "completion_tokens": 60, "total_tokens": 260},
        })


class Bot(Handler):
    lock = threading.Lock()
    messages = []
    next_id = 1000

    def get(self):
        if self.path == "/messages":
            with self.lock:
                return self.reply(200, list(self.messages))
        return self.call(self.path.rsplit("/", 1)[-1], {})

    def do_POST(self):
        self.call(self.path.rsplit("/", 1)[-1], self.request_json())

    def call(self, method, request):
        method = method.lower()
        if method == "getme":
            return self.reply(200, {"ok": True, "result": BOT})
        if method not in ("sendmessage", "editmessagetext"):
            return self.reply(200, {"ok": True, "result": True})
        with self.lock:
            if method == "sendmessage":
                Bot.next_id += 1
            message_id = int(request.get("message_id", Bot.next_id))
            self.messages.append({"method": method, "message_id": message_id, **request})
        chat = {"id": int(request["chat_id"]), "type": "private", "first_name": "Synthetic"}
        return self.reply(200, {"ok": True, "result": {"message_id": message_id, "from": BOT, "date": 1787904000, "chat": chat, "text": str(request.get("text", ""))}})


if __name__ == "__main__":
    role = {"pages": Pages, "model": Model, "bot": Bot}[sys.argv[1]]
    ThreadingHTTPServer(("0.0.0.0", int(sys.argv[2])), role).serve_forever()
