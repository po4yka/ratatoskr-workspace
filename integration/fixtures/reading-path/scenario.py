"""The checks of the reading path profile. integration/run-reading-path.sh starts it.

Every check is recorded with what it saw, also after an earlier one failed, so that one missing part
of the fleet does not hide the state of the others. The exit code is 0 only when all of them passed.
Nothing here prints or stores a code, a cookie or a secret.
"""
import collections
import contextlib
import datetime
import json
import os
import pathlib
import re
import ssl
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
import uuid

import content

RUNTIME = pathlib.Path(os.environ["RATATOSKR_READING_PATH_RUNTIME_DIR"])
EVIDENCE = pathlib.Path(os.environ["READING_PATH_EVIDENCE_DIR"])
WEB = os.environ["RATATOSKR_READING_PATH_WEB_ORIGIN"]
WEBHOOK = os.environ["READING_PATH_WEBHOOK_URL"]
BOT = os.environ["READING_PATH_BOT_URL"]
MODEL = os.environ["READING_PATH_MODEL_URL"]

OWNER = 900700601
OTHER = 900700602
CODE = re.compile(r"\b[0-9A-HJKMNP-TV-Z]{4}-[0-9A-HJKMNP-TV-Z]{4}-[0-9A-HJKMNP-TV-Z]{4}\b")
ENDED = {"succeeded", "partially_succeeded", "failed", "cancelled"}
BROWSER_CHECKS = ("sign_in_page_comes_first", "code_from_the_bot_signs_in", "same_analysis_opens", "reader_shows_every_block")

# The origin of this run has a certificate of its own, and only that one is trusted.
TLS = ssl.create_default_context(cafile=str(RUNTIME / "tls" / "cert.pem"))
checks = []


class Stop(Exception):
    """The rest of a leg has no meaning without the thing that is missing."""


def check(name, passed, seen):
    checks.append({"check": name, "passed": bool(passed), "seen": seen})
    print(f"{'PASS' if passed else 'FAIL'}  {name}\n      {json.dumps(seen, ensure_ascii=False)[:1500]}", flush=True)
    return bool(passed)


@contextlib.contextmanager
def leg(*names):
    """Records every check of the leg that did not run as failed, with the reason."""
    try:
        yield
        reason = "the leg ended before this check"
    except Stop as stop:
        reason = str(stop)
    except (OSError, ValueError, KeyError, IndexError, TypeError, StopIteration, subprocess.SubprocessError) as error:
        reason = f"{type(error).__name__}: {error}"
    done = {entry["check"] for entry in checks}
    for name in names:
        if name not in done:
            check(name, False, f"not reached: {reason}")


def wait_for(probe, seconds, pause=1.0):
    """The last value of `probe`, which is true when it became true in time."""
    end = time.monotonic() + seconds
    while True:
        value = probe()
        if value or time.monotonic() > end:
            return value
        time.sleep(pause)


def http(method, url, body=None, headers=None):
    data = body if body is None or isinstance(body, bytes) else json.dumps(body, ensure_ascii=False).encode()
    request = urllib.request.Request(url, data=data, method=method, headers={"Content-Type": "application/json", **(headers or {})})
    # No proxy of the machine: every address of the profile is on loopback.
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}), urllib.request.HTTPSHandler(context=TLS))
    try:
        with opener.open(request, timeout=20) as response:
            status, raw, answered = response.status, response.read(), response.headers
    except urllib.error.HTTPError as error:
        status, raw, answered = error.code, error.read(), error.headers
    try:
        return status, json.loads(raw or b"null"), answered
    except json.JSONDecodeError:
        return status, None, answered


class Person:
    """One Telegram user with the browser session that a code from the bot opened."""

    updates = 5000

    def __init__(self, telegram_id):
        self.telegram_id = telegram_id
        self.cookie = None

    def write(self, text):
        Person.updates += 1
        sender = {"id": self.telegram_id, "is_bot": False, "first_name": "Synthetic"}
        message = {"message_id": Person.updates, "from": sender, "chat": {"id": self.telegram_id, "type": "private", "first_name": "Synthetic"}, "date": int(time.time()), "text": text}
        secret = (RUNTIME / "keys" / "webhook-secret").read_text().strip()
        status, _, _ = http("POST", f"{WEBHOOK}/webhook", {"update_id": Person.updates, "message": message}, {"X-Telegram-Bot-Api-Secret-Token": secret})
        if status != 200:
            raise Stop(f"the webhook answered {status}")

    def messages(self, after=0):
        everything = http("GET", f"{BOT}/messages")[1]
        return [message for message in everything[after:] if int(message["chat_id"]) == self.telegram_id]

    def code(self):
        """A new one-time code. It is a credential: never print it."""
        before = len(http("GET", f"{BOT}/messages")[1])
        self.write("/login")
        found = wait_for(lambda: [match for message in self.messages(before) if (match := CODE.search(message["text"]))], 30)
        if not found:
            raise Stop(f"the bot sent no code after /login; it sent {len(self.messages(before))} message(s)")
        return found[-1].group()

    def sign_in(self):
        status, _, headers = self.call("POST", "/v1/sessions/browser", {"code": self.code()})
        cookie = next((value for value in headers.get_all("Set-Cookie", []) if value.startswith("__Host-ratatoskr-session=")), None)
        if status != 201 or cookie is None:
            raise Stop(f"the sign-in with a code from the bot answered {status}")
        self.cookie = cookie.split(";", 1)[0]

    def call(self, method, path, body=None):
        headers = {"Cookie": self.cookie} if self.cookie else {}
        if method != "GET":
            headers |= {"Origin": WEB, "X-Ratatoskr-Web-Request": "1", "Idempotency-Key": str(uuid.uuid4())}
        return http(method, WEB + path, body, headers)

    def get(self, path):
        status, body, _ = self.call("GET", path)
        return status, body

    def capture(self, page):
        status, body, _ = self.call("POST", "/v1/captures", {"url": page.url})
        if status != 202:
            raise Stop(f"the capture of {page.path} answered {status}")
        return body["operation_id"]

    def operation(self, operation_id):
        status, body = self.get(f"/v1/operations/{operation_id}")
        if status != 200:
            raise Stop(f"the operation answered {status}")
        return body

    def ended(self, operation_id, seconds=120):
        """The operation after it ended, or its last state when it did not end in time."""
        wait_for(lambda: self.operation(operation_id)["status"] in ENDED, seconds)
        return self.operation(operation_id)

    def search(self, query, limit=20):
        status, body = self.get(f"/v1/library/search?q={urllib.request.quote(query)}&limit={limit}")
        if status != 200:
            raise Stop(f"the search answered {status}")
        return body["items"]

    def analysis_of(self, page, seconds=60):
        """The analysis of a page by its title, for a leg that has no other way to know it."""
        found = wait_for(lambda: [item for item in self.search(page.title) if item["title"] == page.title], seconds)
        return found[0]["analysis_id"] if found else None

    def document(self, analysis_id, offset=0):
        """Every block of the document from `offset` on, over all pages."""
        blocks = []
        while offset is not None:
            status, page = self.get(f"/v1/library/items/{analysis_id}/document?offset={offset}")
            if status != 200:
                raise Stop(f"the document answered {status}")
            blocks += page["blocks"]
            offset = page.get("next_offset")
        return blocks


def facts(operation):
    """The parts of an operation that a check talks about."""
    return {key: operation.get(key) for key in ("status", "stage", "results", "result", "errors", "warnings") if operation.get(key)}


def named_analysis(operation):
    """The analysis that the operation itself names as its result."""
    text = json.dumps(operation)
    match = re.search(r"\"analysis:([0-9a-f-]{36})\"", text)
    return match.group(1) if match and "knowledge.analysis" in text else None


def as_written(block):
    """A block of Edge in the form of content.py: only what the page holds."""
    keep = {"heading": ("level", "text"), "paragraph": ("text",), "quote": ("text",), "code": ("language", "text"), "list": ("ordered", "items"), "table": ("header", "rows")}
    return {"kind": block["kind"], **{key: block.get(key) for key in keep.get(block["kind"], ())}}


def difference(expected, actual):
    """What is lost, and what is there instead."""
    return {
        "expected_blocks": len(expected),
        "read_blocks": len(actual),
        "lost": [block for block in expected if block not in actual],
        "not_on_the_page": [block for block in actual if block not in expected],
    }


def model_calls(page):
    return [call for call in http("GET", f"{MODEL}/calls")[1] if call.get("path") == page.path]


def titles(items):
    return [item["title"] for item in items]


def windows_1251_page(owner):
    page = content.RU_BREAD
    operation = owner.ended(owner.capture(page))
    analysis_id = named_analysis(operation)
    check("operation_ends_with_the_analysis", operation["status"] == "succeeded" and analysis_id, facts(operation))
    analysis_id = analysis_id or owner.analysis_of(page)
    if analysis_id is None:
        raise Stop("no analysis of the page exists")

    blocks = owner.document(analysis_id)
    read = [as_written(block) for block in blocks]
    check("windows_1251_page_loses_no_block", read == page.blocks, difference(page.blocks, read))
    rest = owner.document(analysis_id, 3)
    check("document_pages_continue_at_an_offset", len(blocks) > 3 and rest == blocks[3:], {"all": len(blocks), "from_3": len(rest)})

    status, analysis = owner.get(f"/v1/library/items/{analysis_id}")
    analysis = analysis or {}
    result = analysis.get("result", {})
    expected = {"title": page.title, "summary": page.summary, "key_points": [point.text for point in page.key_points]}
    seen = {
        "title": analysis.get("title"),
        "summary": result.get("summary"),
        "key_points": [point["text"] for point in result.get("key_points", [])],
    }
    check("analysis_holds_the_scripted_summary", status == 200 and seen == expected, {"status": status, **seen})
    check("analysis_names_its_source_address", analysis.get("source_url") == page.url, {"expected": page.url, "source_url": analysis.get("source_url")})

    # The script cites the block that holds a fragment, so a citation must lead to that text again.
    by_id = {block["block_id"]: json.dumps(as_written(block), ensure_ascii=False) for block in blocks}
    cited = {}
    for citation in analysis.get("citations", []):
        cited.setdefault(citation["path"], []).append(by_id.get(citation["block_id"], "unknown block"))
    wrong = [
        {"path": f"/key_points/{number}", "fragment": point.fragment, "cited": cited.get(f"/key_points/{number}", [])}
        for number, point in enumerate(page.key_points)
        if not any(point.fragment in text for text in cited.get(f"/key_points/{number}", []))
    ]
    check("citations_name_blocks_of_the_document", not wrong, {"citations": sum(map(len, cited.values())), "wrong": wrong})


def search(owner):
    russian, english, decoy = content.RU_BREAD, content.EN_SOURDOUGH, content.EN_SATURN
    for page in (english, decoy):
        owner.ended(owner.capture(page))
    for page in (russian, english, decoy):
        if owner.analysis_of(page) is None:
            raise Stop(f"{page.path} is not in the library")

    def ranked():
        items = owner.search(content.QUERY)
        return items if titles(items)[:2] == [russian.title, english.title] and decoy.title in titles(items) else None

    # The vectors follow the analysis in the background. The vector ranking has no threshold, so the
    # decoy is in the answer too, and only the order carries the meaning.
    wait_for(ranked, 60)
    items = owner.search(content.QUERY)
    order = titles(items)
    first = items[0] if items else {}
    marked = re.findall(r"<b>(.*?)</b>", first.get("snippet") or "")
    check(
        "russian_text_is_found_by_another_word_form",
        first.get("title") == russian.title and marked and content.QUERY not in {word.lower() for word in marked},
        {"query": content.QUERY, "first": first.get("title"), "marked": marked},
    )
    check(
        "english_text_is_found_by_meaning",
        english.title in order and decoy.title in order and order.index(english.title) < order.index(decoy.title),
        {"query": content.QUERY, "order": order},
    )

    http("POST", f"{MODEL}/embeddings/fail")
    try:
        without = titles(owner.search(content.QUERY_WITHOUT_EMBEDDINGS))
    finally:
        http("POST", f"{MODEL}/embeddings/work")
    check(
        "meaning_needs_the_embeddings",
        russian.title in without and english.title not in without,
        {"query": content.QUERY_WITHOUT_EMBEDDINGS, "order_without_embeddings": without},
    )


def telegram_and_browser(owner):
    page = content.RU_TEA
    before = len(http("GET", f"{BOT}/messages")[1])
    owner.write(page.url)

    def last_text():
        edits = [message for message in owner.messages(before) if message["method"] == "editmessagetext"]
        return edits[-1] if edits and page.summary in edits[-1]["text"] else None

    wait_for(last_text, 120)
    sent = owner.messages(before)
    last = sent[-1] if sent else {}
    text = last.get("text", "")
    check(
        "bot_message_becomes_the_summary",
        last.get("method") == "editmessagetext"
        and last["message_id"] == sent[0]["message_id"]
        and all(part in text for part in [page.title, page.summary, *(point.text for point in page.key_points)]),
        {"calls": [message["method"] for message in sent], "last_text": text},
    )

    analysis_id = owner.analysis_of(page)
    expected = f"{WEB}/documents/{analysis_id}"
    markup = last.get("reply_markup") or {}
    markup = json.loads(markup) if isinstance(markup, str) else markup
    buttons = [button for row in markup.get("inline_keyboard", []) for button in row]
    link = next((button.get("url") for button in buttons if button.get("text") == "Open"), None)
    check("open_button_leads_to_the_analysis", analysis_id and link == expected, {"button": link, "analysis": analysis_id})
    if analysis_id is None:
        raise Stop("no analysis of the page from Telegram exists")

    with tempfile.TemporaryDirectory(dir=RUNTIME) as private:
        plan = pathlib.Path(private) / "plan.json"
        plan.write_text(json.dumps({
            "url": link or expected,
            "path": f"/documents/{analysis_id}",
            "code": owner.code(),
            "certificate": str(RUNTIME / "tls" / "cert.pem"),
            "profile": str(pathlib.Path(private) / "browser"),
            "screenshots": str(EVIDENCE),
            "title": page.title,
            "summary": page.summary,
            "key_points": [point.text for point in page.key_points],
            "blocks": page.blocks,
        }, ensure_ascii=False))
        script = pathlib.Path(__file__).with_name("browser.mjs")
        run = subprocess.run(["node", str(script), str(plan)], capture_output=True, text=True, timeout=180)
    (EVIDENCE / "browser.log").write_text(run.stderr)
    for line in run.stdout.splitlines():
        entry = json.loads(line)
        check(entry["check"], entry["passed"], entry["seen"])
    if run.returncode != 0:
        raise Stop(f"the browser script exited {run.returncode}")


def cancel(owner):
    page, control = content.EN_TIDES, content.EN_LIGHTHOUSE
    # Without a cancel the refused first answer leads to exactly one more call. So the script would see
    # a second call for the cancelled page as well, if the cancel did not stop it.
    owner.ended(owner.capture(control))
    accepted = owner.analysis_of(control)
    calls = len(model_calls(control))
    check("refused_answer_without_a_cancel_is_asked_again", calls == 2 and accepted, {"calls": calls, "analysis": accepted})

    operation_id = owner.capture(page)
    held = wait_for(lambda: [call for call in model_calls(page) if call["held"]], 60)
    if not held:
        raise Stop("the model received no call for the page to cancel")
    try:
        during = owner.operation(operation_id)
        status, _, _ = owner.call("POST", f"/v1/operations/{operation_id}/cancel")
        # Platform confirms no stop, so nothing outside the services shows that the command arrived.
        time.sleep(3)
    finally:
        http("POST", f"{MODEL}/release")
    ended = owner.ended(operation_id, 60)
    seen = {"while_the_model_worked": facts(during), "cancel_answered": status, "after": facts(ended)}
    check("cancelled_capture_ends_cancelled", status == 202 and ended["status"] == "cancelled", seen)
    time.sleep(10)
    calls = len(model_calls(page))
    stored = [item for item in owner.search(page.title) if item["title"] == page.title]
    check("no_model_call_after_the_cancel", calls == 1 and not stored, {"calls": calls, "stored_analyses": len(stored)})


def another_user(owner, other):
    analysis_id = owner.analysis_of(content.RU_BREAD)
    if analysis_id is None:
        raise Stop("the owner has no analysis")
    unknown = str(uuid.uuid4())
    for name, tail in (("analysis", ""), ("document", "/document")):
        refused, body = other.get(f"/v1/library/items/{analysis_id}{tail}")
        missing, _ = other.get(f"/v1/library/items/{unknown}{tail}")
        leaked = [part for part in (content.RU_BREAD.title, content.RU_BREAD.summary) if part in json.dumps(body, ensure_ascii=False)]
        check(f"another_user_gets_404_for_the_{name}", refused == 404 and missing == 404 and not leaked, {"status": refused, "status_of_an_unknown_id": missing, "leaked": leaked})
    allowed = [owner.get(f"/v1/library/items/{analysis_id}{tail}")[0] for tail in ("", "/document")]
    # The other user is signed in, or every 404 above would mean nothing.
    signed_in, found = other.get(f"/v1/library/search?q={urllib.request.quote(content.QUERY)}")
    check(
        "owner_still_reads_what_the_other_user_cannot",
        allowed == [200, 200] and signed_in == 200 and found["items"] == [],
        {"owner": allowed, "search_of_the_other_user": signed_in, "items_of_the_other_user": len((found or {}).get("items", []))},
    )


def hosting():
    """The site file of the host, which nginx runs here unchanged."""
    status, _, page = http("GET", f"{WEB}/library/some-page?of=the-client")
    policy = page.get("Content-Security-Policy", "")
    seen = {"status": status, "type": page.get_content_type(), "cache": page.get("Cache-Control"), "policy": policy, "frames": page.get("X-Frame-Options")}
    check(
        "pages_carry_the_headers_of_the_client",
        status == 200 and seen["type"] == "text/html" and seen["cache"] == "no-cache, no-transform" and "frame-ancestors 'none'" in policy and seen["frames"] == "DENY",
        seen,
    )
    # Nobody is signed in, so the answer is the refusal of Edge.
    status, answer, api = http("GET", f"{WEB}/v1/capabilities")
    seen = {"status": status, "code": (answer or {}).get("code"), "policy": api.get("Content-Security-Policy")}
    check("the_api_gets_no_header_of_a_page", status == 401 and seen["code"] and seen["policy"] is None, seen)

    # Edge refuses this chunk by its headers alone. A server that answers and closes with unread bytes
    # loses its answer on the way through a proxy, but not every time.
    chunk = f"{WEB}/v1/ai-archives/claude/{uuid.uuid4()}/uploads/{'t' * 43}/chunks/0"
    answers = collections.Counter()
    for _ in range(12):
        try:
            status, answer, _ = http("PUT", chunk, bytes(16 * 1024 * 1024), {"Content-Type": "application/octet-stream", "Origin": WEB, "X-Ratatoskr-Web-Request": "1"})
            answers[f"{status} {(answer or {}).get('code')}"] += 1
        except OSError as error:
            answers[f"no answer: {type(error).__name__}"] += 1
    check("an_early_refusal_of_an_upload_arrives", len(answers) == 1 and bool(re.fullmatch(r"4\d\d platform\..+", next(iter(answers)))), dict(answers))


def main():
    owner, other = Person(OWNER), Person(OTHER)
    with leg("pages_carry_the_headers_of_the_client", "the_api_gets_no_header_of_a_page", "an_early_refusal_of_an_upload_arrives"):
        hosting()
    with leg("both_people_sign_in_with_a_code_from_the_bot"):
        owner.sign_in()
        other.sign_in()
        # Edge offers the library only after it has seen Knowledge.
        ready = wait_for(lambda: owner.get("/v1/library/search?q=ready")[0] == 200, 60)
        check("both_people_sign_in_with_a_code_from_the_bot", ready, {"library_available": bool(ready)})
    with leg(
        "operation_ends_with_the_analysis",
        "windows_1251_page_loses_no_block",
        "document_pages_continue_at_an_offset",
        "analysis_holds_the_scripted_summary",
        "analysis_names_its_source_address",
        "citations_name_blocks_of_the_document",
    ):
        windows_1251_page(owner)
    with leg("russian_text_is_found_by_another_word_form", "english_text_is_found_by_meaning", "meaning_needs_the_embeddings"):
        search(owner)
    with leg("bot_message_becomes_the_summary", "open_button_leads_to_the_analysis", *BROWSER_CHECKS):
        telegram_and_browser(owner)
    with leg("refused_answer_without_a_cancel_is_asked_again", "cancelled_capture_ends_cancelled", "no_model_call_after_the_cancel"):
        cancel(owner)
    with leg("another_user_gets_404_for_the_analysis", "another_user_gets_404_for_the_document", "owner_still_reads_what_the_other_user_cannot"):
        another_user(owner, other)

    failed = [entry["check"] for entry in checks if not entry["passed"]]
    report = {
        "finished_at": datetime.datetime.now(datetime.UTC).isoformat(timespec="seconds"),
        "inputs": (EVIDENCE / "inputs.txt").read_text().splitlines(),
        "fakes": ["web site", "model provider", "embeddings by a concept table", "Telegram Bot API"],
        "failed": failed,
        "checks": checks,
    }
    (EVIDENCE / "checks.json").write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n")
    print(f"{len(checks) - len(failed)} of {len(checks)} checks passed" + (f"; failed: {', '.join(failed)}" if failed else ""))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
