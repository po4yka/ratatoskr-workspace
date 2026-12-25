"""LOOPBACK FAKE of the GitHub REST and GraphQL API for flow F7 (GitHub: RATATOSKR__PROVIDER__BASE_URL). Labelled in every result.txt: everything it returns is FAKED provider content.

usage: fake_github.py PORT LOGFILE RUNDIR

Without a token it serves GET /repos/{owner}/{name} (the fields the catalog parses: id, full_name, description, language, stargazers_count, forks_count, topics, default_branch, pushed_at, with an ETag so an unchanged poll answers 304) and GET /repos/{owner}/{name}/readme (raw text).

With a token it is the account "smoke" (id 4242) of a fine-grained token, so no answer has x-oauth-scopes: GET /user; GET /user/starred, newest star first as GitHub orders it, by page and per_page, with starred_at only for the star+json media type; GET /user/repos (no private repository); POST /graphql for the two list documents of the catalog, the count of the lists and their listing by cursor. The account stars synthetic/star-001 to star-101, one more than a page of 100, and has one list of two of them. Like GitHub it refuses a request without a User-Agent (403) and answers 401 to a request for the account without a token.

Control files under RUNDIR change its behaviour while a flow runs: github-description holds the description of a repository outside the account (a change is what makes the observer queue a second analysis request); github-stall makes every answer wait 20 seconds (a stalled provider, to show that the catalog's calls are bounded); github-new-stars holds the number of stars that the account gave after the first 101 (star-102 and so on); github-refused-tokens holds the sha256 of each token that GitHub no longer accepts, one a line, and every request with such a token gets 401. Every request is appended to LOGFILE as one JSON line without credentials: token is the start of the sha256 of the token, which tells two synthetic tokens apart."""
import datetime
import hashlib
import http.server
import json
import os
import re
import sys
import time
import urllib.parse

PORT, LOG, RUNDIR = int(sys.argv[1]), sys.argv[2], sys.argv[3]

FIRST_STARS = 101
FIRST_STAR_AT = datetime.datetime(2026, 1, 1, tzinfo=datetime.timezone.utc)
# (node id, name, numbers of the stars in it); the cursor of a list is its position, as opaque to the client as GitHub's.
LISTS = [("UL_smoke_reading", "Smoke reading", [1, 101])]
RATE_LIMIT = 5000


def control(name: str, default: str = "") -> str:
    try:
        return open(os.path.join(RUNDIR, name), encoding="utf-8").read().strip()
    except OSError:
        return default


def repository(full_name: str, description: str) -> dict:
    return {
        "id": 42 if full_name == "owner/repository" else 1000000 + int(hashlib.sha256(full_name.encode()).hexdigest()[:6], 16),
        "full_name": full_name,
        "description": description,
        "language": "Rust",
        "stargazers_count": 7,
        "forks_count": 2,
        "topics": ["smoke"],
        "default_branch": "main",
        "pushed_at": "2026-08-01T00:00:00Z",
    }


def star(number: int) -> dict:
    """The star with this number: one a minute, so a higher number is a newer star."""
    at = FIRST_STAR_AT + datetime.timedelta(minutes=number)
    return {"starred_at": at.strftime("%Y-%m-%dT%H:%M:%SZ"), "repo": repository(f"synthetic/star-{number:03d}", f"Synthetic starred repository {number}")}


def listing(after: str | None) -> dict:
    """The page of the lists after a cursor. The page behind the last list is empty and has no cursor."""
    start = int(after.removeprefix("cursor:")) if after else 0
    edges = []
    for node_id, name, numbers in LISTS[start:]:
        items = [{"node": {"databaseId": star(n)["repo"]["id"], "nameWithOwner": star(n)["repo"]["full_name"]}} for n in numbers]
        edges.append({"node": {"id": node_id, "name": name, "items": {"pageInfo": {"hasNextPage": False}, "edges": items}}})
    return {"pageInfo": {"hasNextPage": False, "endCursor": f"cursor:{start + len(edges)}" if edges else None}, "edges": edges}


class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def record(self, entry: dict) -> None:
        with open(LOG, "a", encoding="utf-8") as handle:
            handle.write(json.dumps({"t": time.time()} | entry) + "\n")

    def reply(self, status: int, body: bytes, content_type: str, etag: str | None = None) -> None:
        self.record({"answer": status, "path": self.path, "etag": etag})
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        if etag:
            self.send_header("ETag", etag)
        if self.token:
            self.send_header("X-RateLimit-Limit", str(RATE_LIMIT))
            self.send_header("X-RateLimit-Remaining", str(RATE_LIMIT - 10))
            self.send_header("X-RateLimit-Reset", str(int(time.time()) + 3600))
        self.end_headers()
        self.wfile.write(body)

    def reply_json(self, status: int, body: object) -> None:
        self.reply(status, json.dumps(body).encode(), "application/json")

    def refused(self, document: str | None = None) -> bool:
        """Records the request and answers it when it goes no further: a stall, no User-Agent, a refused token."""
        self.token = self.headers.get("authorization", "").removeprefix("Bearer ")
        digest = hashlib.sha256(self.token.encode()).hexdigest() if self.token else ""
        self.record({"method": self.command, "path": self.path, "document": document, "auth": "present" if self.token else "absent", "token": digest[:12], "accept": self.headers.get("accept"), "if_none_match": self.headers.get("if-none-match")})
        if os.path.exists(os.path.join(RUNDIR, "github-stall")):  # existence, not content: the flow creates the file empty
            time.sleep(20)
        if not self.headers.get("user-agent"):
            self.reply(403, b"Request forbidden by administrative rules. Please make sure your request has a User-Agent header", "text/html")
            return True
        if digest and digest in control("github-refused-tokens").split():
            self.reply_json(401, {"message": "Bad credentials", "status": "401"})
            return True
        return False

    def do_GET(self):
        if self.refused():
            return None
        url = urllib.parse.urlsplit(self.path)
        if url.path in ("/user", "/user/starred", "/user/repos"):
            return self.account(url.path, dict(urllib.parse.parse_qsl(url.query)))
        match = re.fullmatch(r"/repos/([^/]+/[^/]+)(/readme)?", url.path)
        if not match:
            return self.reply_json(404, {"message": "Not Found"})
        full_name, readme = match.groups()
        description = control("github-description", "A synthetic repository served by the loopback fake GitHub API")
        if readme:
            body, content_type = f"# {full_name.split('/')[1]}\n\n{description}\n\nSynthetic README text from the loopback fake GitHub API.\n".encode(), "text/plain"
        else:
            body, content_type = json.dumps(repository(full_name, description)).encode(), "application/json"
        etag = '"' + hashlib.sha256(body).hexdigest()[:16] + '"'
        if self.headers.get("if-none-match") == etag:
            return self.reply(304, b"", content_type, etag)
        return self.reply(200, body, content_type, etag)

    def account(self, path: str, query: dict) -> None:
        if not self.token:
            return self.reply_json(401, {"message": "Requires authentication", "status": "401"})
        if path == "/user":
            return self.reply_json(200, {"login": "smoke", "id": 4242})
        if path == "/user/repos":
            return self.reply_json(200, [])
        page, size = int(query.get("page", "1")), int(query.get("per_page", "30"))
        newest = FIRST_STARS + int(control("github-new-stars", "0"))
        stars = [star(number) for number in range(newest, 0, -1)][(page - 1) * size:page * size]
        if self.headers.get("accept") != "application/vnd.github.star+json":
            stars = [entry["repo"] for entry in stars]
        return self.reply_json(200, stars)

    def do_POST(self):
        request = json.loads(self.rfile.read(int(self.headers.get("content-length", 0))) or b"{}")
        query = request.get("query", "")
        document = "lists_count" if "totalCount" in query else "lists" if "lists(first: 100, after: $after)" in query else "unknown"
        if self.refused(document):
            return None
        if self.path != "/graphql":
            return self.reply_json(404, {"message": "Not Found"})
        if not self.token:
            return self.reply_json(401, {"message": "Requires authentication", "status": "401"})
        if document == "lists_count":
            return self.reply_json(200, {"data": {"viewer": {"lists": {"totalCount": len(LISTS)}}}})
        if document == "unknown":
            return self.reply_json(200, {"data": None, "errors": [{"message": "The fake does not know this document"}]})
        reset = datetime.datetime.now(datetime.timezone.utc) + datetime.timedelta(hours=1)
        rate = {"cost": 1, "remaining": RATE_LIMIT - 10, "resetAt": reset.strftime("%Y-%m-%dT%H:%M:%SZ")}
        return self.reply_json(200, {"data": {"viewer": {"lists": listing((request.get("variables") or {}).get("after"))}, "rateLimit": rate}})


http.server.ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
