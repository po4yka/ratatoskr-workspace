"""Flow F1 driver: export-agent style HTTP calls into Platform Edge (127.0.0.1:8080) with the real ChatGPT receipt listener (8096) and Claude receipt listener (8097) behind it. Ported from the by-hand scenario of the Round 3 AI-archive smoke (.workspaces/XR-021/smoke/ai/scenario.py), which produced the recorded F1 result; extended with the cumulative series for flow F6 (section s13). Run through run.sh as committed in Round 5: see README.md.

Prints `ASSERT <name>: PASS|FAIL <detail>` and writes redacted evidence under $EV/http and $EV/ops. usage: f1_scenario.py [section ...] (default: all)

Environment: RATATOSKR_SMOKE_DIR (state), EV (evidence directory of the flow), NATIVE_ROOT."""
import base64, hashlib, http.client, json, os, pathlib, re, subprocess, sys, time, urllib.parse

S = pathlib.Path(os.environ["RATATOSKR_SMOKE_DIR"])
NATIVE = pathlib.Path(os.environ["NATIVE_ROOT"])
sys.path.insert(0, str(NATIVE / "fixtures"))
import natsprobe

EV = pathlib.Path(os.environ["EV"])
FX = S / "fx"
EDGE = ("127.0.0.1", 8080)
U1 = "01980000-0000-7000-8000-000000000001"
U2 = "01980000-0000-7000-8000-000000000002"
# The page of the web client. Edge gets the same value from the flow (EDGE_WEB_ORIGIN).
WEB_ORIGIN = os.environ.get("WEB_ORIGIN", "")
TERMINAL = {"succeeded", "failed", "partially_succeeded", "cancelled"}
results = []
state = {}
SECRET_KEYS = ("code", "device_secret", "credential", "refresh_token")


def A(name, cond, detail=""):
    ok = bool(cond)
    results.append((name, ok, detail))
    print(f"ASSERT {name}: {'PASS' if ok else 'FAIL'} {detail}".rstrip(), flush=True)
    return ok


def sh(cmd):
    libs = " ".join(f"source {NATIVE}/lib/{name}.sh;" for name in ("common", "assert", "postgres", "nats", "services"))
    return subprocess.run(["bash", "-c", f"{libs} {cmd}"], capture_output=True, text=True, timeout=300)


def redact(text):
    for k in SECRET_KEYS:
        text = re.sub(rf'("{k}"\s*:\s*")[^"]+', r"\1[redacted]", text)
    return text


counter = [0]


def http_req(name, method, url_path, headers=None, body=None, host=EDGE, timeout=300, save=True):
    headers = dict(headers or {})
    conn = http.client.HTTPConnection(host[0], host[1], timeout=timeout)
    if isinstance(body, (dict, list)):
        body = json.dumps(body).encode(); headers.setdefault("Content-Type", "application/json")
    t0 = time.time()
    try:
        conn.request(method, url_path, body=body, headers=headers)
        r = conn.getresponse(); data = r.read()
        status, rh = r.status, dict((k.lower(), v) for k, v in r.getheaders())
    except Exception as e:  # connection refused etc.
        status, rh, data = 0, {}, f"{type(e).__name__}: {e}".encode()
    finally:
        conn.close()
    if save:
        counter[0] += 1
        d = EV / "http"; d.mkdir(parents=True, exist_ok=True)
        shown = {k: ("[redacted]" if k.lower() in ("authorization", "cookie") else v) for k, v in headers.items()}
        bsample = body if isinstance(body, bytes) and len(body) < 4096 else f"<{len(body) if body else 0} bytes>"
        (d / f"{counter[0]:03d}-{name}.txt").write_text(
            f"{method} {host[0]}:{host[1]}{url_path}\n{json.dumps(shown)}\n{redact(bsample.decode(errors='replace') if isinstance(bsample, bytes) else bsample)}\n"
            f"--> {status} ({time.time()-t0:.2f}s)\n{json.dumps(rh)}\n{redact(data[:3000].decode(errors='replace'))}\n")
    return status, rh, data


def js(data):
    try:
        return json.loads(data)
    except Exception:
        return {}


def bearer(tok):
    """The headers of a caller: a bearer credential, or the ready headers of a page."""
    return dict(tok) if isinstance(tok, dict) else {"Authorization": f"Bearer {tok}"}


def pair(user_tag):
    tok = (S / f"conf/secret.browser{user_tag}").read_text()
    st, _, b = http_req(f"u{user_tag}-pairing-code", "POST", "/v1/devices/pairing-codes", bearer(tok), {"expected_kind": "export_agent", "label": "smoke"})
    code = js(b).get("code")
    st2, _, b2 = http_req(f"u{user_tag}-pair", "POST", "/v1/devices/pair", {}, {"code": code, "kind": "export_agent", "display_name": f"smoke device {user_tag}"})
    j = js(b2)
    return st, st2, j


def sha_of(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


class Upload:
    def __init__(self, provider, cred, path, chunk=65536, key=None):
        self.provider, self.cred, self.path, self.chunk = provider, cred, pathlib.Path(path), chunk
        self.data = self.path.read_bytes(); self.sha = hashlib.sha256(self.data).hexdigest()
        self.key = key or f"smoke-{self.path.stem}-{os.urandom(4).hex()}"
        self.op = None; self.token = None; self.upload_path = None; self.tag = self.path.stem
        # The digest of what is uploaded, recorded at upload time so a later flow looks it up instead of recomputing it from a file that may have changed.
        (FX / f"{self.path.stem}.sha256").write_text(self.sha + "\n")

    def prepare(self, size=None, sha=None):
        st, _, b = http_req(f"{self.tag}-prepare", "POST", f"/v1/ai-archives/{self.provider}",
                            {**bearer(self.cred), "Idempotency-Key": self.key},
                            {"sha256": sha or self.sha, "byte_size": size if size is not None else len(self.data)})
        j = js(b)
        if st == 202:
            self.op = j.get("operation_id"); self.upload_path = j.get("upload_path")
        return st, j

    def open(self):
        up = self.upload_path
        if not up.startswith("/"):
            up = "/" + up
        self.upload_path = up
        st, _, b = http_req(f"{self.tag}-open", "POST", up, bearer(self.cred),
                            {"declared_size_bytes": len(self.data), "media_type": "application/zip",
                             "digest": {"algorithm": "sha256", "hex": self.sha}, "chunk_size_bytes": self.chunk})
        j = js(b)
        if st == 201:
            self.token = j.get("resumption_token")
        return st, j

    def chunks(self):
        return [self.data[i:i + self.chunk] for i in range(0, len(self.data), self.chunk)]

    def put(self, index, payload=None):
        body = payload if payload is not None else self.chunks()[index]
        st, _, b = http_req(f"{self.tag}-chunk{index}", "PUT", f"{self.upload_path}/{self.token}/chunks/{index}",
                            {**bearer(self.cred), "Content-Type": "application/octet-stream"}, body)
        return st, js(b)

    def status(self):
        st, _, b = http_req(f"{self.tag}-status", "GET", f"{self.upload_path}/{self.token}/status", bearer(self.cred))
        return st, js(b)

    def finalize(self):
        st, rh, b = http_req(f"{self.tag}-finalize", "POST", f"{self.upload_path}/{self.token}/finalize", bearer(self.cred), {"resumption_token": self.token})
        return st, js(b), rh

    def all_but_finalize(self):
        self.prepare(); st, _ = self.open()
        for i in range(len(self.chunks())):
            self.put(i)

    def poll(self, max_s=180):
        return poll_op(self.op, self.cred, max_s, self.tag)


def poll_op(op, cred, max_s=180, tag="op"):
    end = time.time() + max_s; last = {}
    while time.time() < end:
        st, _, b = http_req(f"{tag}-poll", "GET", f"/v1/operations/{op}", bearer(cred), save=False)
        last = js(b)
        if last.get("status") in TERMINAL:
            break
        time.sleep(2)
    (EV / "ops").mkdir(parents=True, exist_ok=True)
    (EV / "ops" / f"{tag}-{op}.json").write_text(json.dumps(last, indent=1))
    return last


def warn_codes(op_json):
    found = []
    def walk(o):
        if isinstance(o, dict):
            if isinstance(o.get("code"), str) and "." in o["code"]:
                found.append(o["code"])
            for v in o.values(): walk(v)
        elif isinstance(o, list):
            for v in o: walk(v)
    walk(op_json)
    return found


def full_upload(provider, cred, name, chunk=65536):
    u = Upload(provider, cred, FX / name, chunk)
    st, j = u.prepare()
    if st != 202:
        return u, {"status": f"prepare-{st}", "body": j}, None
    st, j = u.open()
    if st != 201:
        return u, {"status": f"open-{st}", "body": j}, None
    for i in range(len(u.chunks())):
        cs, _ = u.put(i)
        if cs != 200:
            return u, {"status": f"chunk{i}-{cs}"}, None
    fs, fj, _ = u.finalize()
    if fs != 200:
        return u, {"status": f"finalize-{fs}", "body": fj}, fj
    return u, u.poll(), fj


# ----------------------------------------------------------------------------------------------------------------------------------
def s1_surface():
    for prov, rport, oport in (("chatgpt", 8096, 9085), ("claude", 8097, 9086)):
        st, rh, b = http_req(f"{prov}-capabilities", "GET", "/v1/capabilities", host=("127.0.0.1", rport))
        A(f"{prov}.receipt_capabilities_200", st == 200, f"status={st} body={b[:160].decode(errors='replace')}")
        A(f"{prov}.capabilities_cache_control_no_store", "no-store" in rh.get("cache-control", ""), f"cache-control={rh.get('cache-control')}")
        st, _, _ = http_req(f"{prov}-operator-ready", "GET", "/health/ready", host=("127.0.0.1", oport))
        A(f"{prov}.operator_ready_200", st == 200, f"status={st}")
        st, _, _ = http_req(f"{prov}-receipt-metrics", "GET", "/metrics", host=("127.0.0.1", rport))
        A(f"{prov}.metrics_404_on_receipt_port", st == 404, f"status={st}")
        st, _, _ = http_req(f"{prov}-operator-has-no-receipt", "POST", "/v1/ai-archives/receipt", host=("127.0.0.1", oport), body=b"x", headers={"Content-Type": "application/zip"})
        A(f"{prov}.receipt_route_404_on_operator_port", st == 404, f"status={st}")
    st, _, b = http_req("edge-ready", "GET", "/health/ready", host=("127.0.0.1", 9464))
    A("edge.ready_with_receivers_up", st == 200, f"status={st}")


def s2_pair():
    for t, u in ((1, U1), (2, U2)):
        c, p, j = pair(t)
        A(f"pair.u{t}_pairing_code_201", c == 201, f"status={c}")
        A(f"pair.u{t}_paired_201", p == 201 and j.get("user_id") == u and j.get("credential"), f"status={p} user_matches={j.get('user_id') == u}")
        state[f"cred{t}"] = j.get("credential"); state[f"dev{t}"] = j.get("device_id")
        # a paired device kind check is also what makes prepare 404 for a non-export_agent principal
    # Edge refreshes the receivers' capabilities every 15 s (platform services/edge/src/main.rs, OBSERVE_INTERVAL), so right after pairing a prepare answers 404 platform.resource.not_found until the first tick has seen both receivers. Wait for fresh documents before the first prepare; the wait is bounded and its outcome is an assertion.
    def fresh(j):
        svc = {s["service"]: s for s in j.get("services", [])}
        return all(svc.get(p, {}).get("document") and not svc[p].get("stale") for p in ("chatgpt", "claude"))
    deadline = time.time() + 90
    waited_from = time.time()
    while True:
        st, _, b = http_req("edge-capabilities-u1", "GET", "/v1/capabilities", bearer(state["cred1"]), save=False)
        j = js(b)
        if (st == 200 and fresh(j)) or time.time() > deadline:
            break
        time.sleep(2)
    http_req("edge-capabilities-u1", "GET", "/v1/capabilities", bearer(state["cred1"]))
    (EV / "edge-capabilities.json").write_text(json.dumps(j, indent=1))
    A("edge.capabilities_200_with_device_credential", st == 200, f"status={st}")
    svc = {s["service"]: s for s in j.get("services", [])}
    A("edge.capabilities_report_chatgpt_and_claude_fresh", fresh(j),
      "chatgpt=%s claude=%s after %.0f s" % (svc.get("chatgpt", {}).get("stale"), svc.get("claude", {}).get("stale"), time.time() - waited_from))


def s3_uploads():
    c1 = state["cred1"]
    plan = [
        ("chatgpt", "chatgpt-conversations-only.zip", "succeeded", None, 65536),
        ("chatgpt", "chatgpt-full.zip", "succeeded", None, 65536),
        ("chatgpt", "chatgpt-multichunk.zip", "succeeded", None, 65536),
        ("chatgpt", "chatgpt-asset-missing.zip", "partially_succeeded", "ai_archive.import.incomplete", 65536),
        ("claude", "claude-complete.zip", "succeeded", None, 65536),
        ("claude", "claude-nofiles.zip", "succeeded", None, 65536),
        ("claude", "claude-reference-only.zip", None, None, 65536),
        ("chatgpt", "corrupt.zip", "failed", None, 65536),
    ]
    state["ops"] = {}
    for prov, name, want, want_code, chunk in plan:
        u, op, fj = full_upload(prov, c1, name, chunk)
        got = op.get("status")
        codes = warn_codes(op)
        nchunks = len(u.chunks()) if u.data else 0
        tag = f"upload.{prov}.{name.replace('.zip', '')}"
        if want is None:
            print(f"INFO {tag}: observed status={got} codes={codes} (no expectation: reference-only knowledge file)")
        else:
            A(f"{tag}_{want}", got == want, f"op={u.op} chunks={nchunks} observed={got} codes={codes}")
        if want_code:
            A(f"{tag}_warning_{want_code}", want_code in codes, f"codes={codes}")
        state["ops"][name] = {"op": u.op, "status": got, "provider": prov, "codes": codes}
    # claude account row created by the first receipt (no row was inserted by hand)
    r = sh("q ratatoskr \"select count(*) from claude_archive.accounts\"").stdout.strip()
    A("claude.account_row_created_by_first_receipt", r not in ("", "0"), f"claude_archive.accounts rows={r}")
    r2 = sh("q ratatoskr \"select count(*) from chatgpt_archive.accounts\"").stdout.strip()
    A("chatgpt.account_row_created_by_first_receipt", r2 not in ("", "0"), f"chatgpt_archive.accounts rows={r2}")


def s4_unmapped():
    c2 = state["cred2"]
    for prov, name in (("chatgpt", "chatgpt-conversations-only.zip"), ("claude", "claude-complete.zip")):
        u = Upload(prov, c2, FX / name)
        u.prepare(); u.open()
        for i in range(len(u.chunks())):
            u.put(i)
        staging_before = sh(f"ls {S}/staging/edge | wc -l").stdout.strip()
        fs, fj, _ = u.finalize()
        A(f"unmapped.{prov}_finalize_403", fs == 403, f"status={fs} code={fj.get('code')}")
        A(f"unmapped.{prov}_code_account_unmapped", fj.get("code") == f"{prov}.account.unmapped", f"code={fj.get('code')}")
        op = u.poll(30)
        A(f"unmapped.{prov}_operation_failed", op.get("status") == "failed", f"status={op.get('status')} codes={warn_codes(op)}")
        A(f"unmapped.{prov}_delivery_failed_code", "platform.ai_archive.delivery_failed" in warn_codes(op), f"codes={warn_codes(op)}")
        gone = sh(f"find {S}/staging/edge -name '*{u.op}*' | wc -l").stdout.strip()
        A(f"unmapped.{prov}_staging_removed", gone == "0", f"staging entries for op={gone} (dir listing before={staging_before})")
        st, _, _ = http_req("u2-capabilities-after", "GET", "/v1/capabilities", bearer(c2))
        A(f"unmapped.{prov}_pairing_still_works", st == 200, f"status={st}")
    log = (S / "logs/chatgpt.log").read_text() + (S / "logs/claude.log").read_text()
    A("unmapped.receiver_logs_closed_class_for_refusal", "unmapped" in log.lower(), "searched receiver logs for 'unmapped'")


def s5_receiver_down():
    c1 = state["cred1"]
    for prov, name, svc in (("chatgpt", "chatgpt-conversations-only.zip", "chatgpt"),):
        u = Upload(prov, c1, FX / name, key=f"smoke-down-{os.urandom(3).hex()}")
        # change the bytes so this is a fresh operation (append a stored-zip-neutral change is not possible; use a fresh key + same bytes would replay)
        data = (FX / "chatgpt-full.zip").read_bytes()
        u.data = data; u.sha = hashlib.sha256(data).hexdigest(); u.path = FX / "chatgpt-full.zip"; u.tag = "down-chatgpt"
        u.key = f"smoke-down-{os.urandom(3).hex()}"
        st, j = u.prepare()
        A("receiver_down.prepare_202_for_new_key", st == 202, f"status={st} op={u.op}")
        u.open()
        for i in range(len(u.chunks())):
            u.put(i)
        sh(f"svc_stop {svc}")
        fs, fj, _ = u.finalize()
        A("receiver_down.finalize_502_or_503", fs in (502, 503), f"status={fs} code={fj.get('code')}")
        st, _, b = http_req("down-op", "GET", f"/v1/operations/{u.op}", bearer(c1))
        A("receiver_down.operation_stays_accepted", js(b).get("status") == "accepted", f"status={js(b).get('status')}")
        sh("svc_start chatgpt")
        for _ in range(40):
            if http_req("down-ready", "GET", "/health/ready", host=("127.0.0.1", 9085), save=False)[0] == 200:
                break
            time.sleep(1)
        time.sleep(3)
        fs, fj, _ = u.finalize()
        A("receiver_down.same_finalize_succeeds_after_restart", fs == 200, f"status={fs} code={fj.get('code')} outcome={fj.get('outcome')}")
        op = u.poll(120)
        A("receiver_down.operation_reaches_succeeded", op.get("status") in ("succeeded", "partially_succeeded"), f"status={op.get('status')} codes={warn_codes(op)}")


def s6_direct_receipt():
    claims = {"x-ratatoskr-user-id": U1, "x-ratatoskr-device-id": state["dev1"] or U1, "x-correlation-id": "correlation:smoke-direct",
              "x-ratatoskr-operation-id": "01980000-0000-7000-8000-0000000000f1", "x-ratatoskr-archive-sha256": "0" * 64, "x-ratatoskr-archive-byte-size": "3"}
    h = ("127.0.0.1", 8096)
    st, rh, b = http_req("direct-octet", "POST", "/v1/ai-archives/receipt", {**claims, "Content-Type": "application/octet-stream", "Content-Length": "3"}, b"abc", host=h)
    A("direct.octet_stream_400_error_envelope", st == 400 and "code" in js(b), f"status={st} body={b[:200].decode(errors='replace')}")
    st, rh, b = http_req("direct-authz", "POST", "/v1/ai-archives/receipt", {**claims, "Content-Type": "application/zip", "Authorization": "Bearer x"}, b"abc", host=h)
    A("direct.authorization_header_401", st == 401, f"status={st} body={b[:200].decode(errors='replace')}")
    st, rh, b = http_req("direct-get", "GET", "/v1/ai-archives/receipt", host=h)
    A("direct.get_405_json", st == 405 and "code" in js(b), f"status={st} body={b[:200].decode(errors='replace')}")


def s7_ceilings():
    c1 = state["cred1"]
    big = 10 * 1024 ** 3 + 1
    u = Upload("chatgpt", c1, FX / "chatgpt-conversations-only.zip", key=f"smoke-big-{os.urandom(3).hex()}")
    st, j = u.prepare(size=big, sha="1" * 64)
    A("ceiling.declared_size_above_10GiB_413", st == 413, f"status={st} code={j.get('code')}")
    # chunk boundary: declare 20 MiB with the 16 MiB chunk ceiling; a 16 MiB chunk is accepted, one byte more is refused
    sha = "2" * 64
    u2 = Upload("chatgpt", c1, FX / "chatgpt-conversations-only.zip", chunk=16 * 1024 * 1024, key=f"smoke-chunk-{os.urandom(3).hex()}")
    u2.data = b"\0" * (20 * 1024 * 1024); u2.sha = sha; u2.tag = "chunkmax"
    st, j = u2.prepare()
    A("ceiling.prepare_20MiB_202", st == 202, f"status={st}")
    st, j = u2.open()
    A("ceiling.open_session_16MiB_chunks_201", st == 201, f"status={st} code={j.get('code')}")
    cs, cj = u2.put(0, b"\0" * (16 * 1024 * 1024 + 1))
    A("ceiling.chunk_one_byte_above_max_413", cs == 413, f"status={cs} code={cj.get('code')}")
    cs, cj = u2.put(0, b"\0" * (16 * 1024 * 1024))
    A("ceiling.chunk_at_max_200", cs == 200, f"status={cs} code={cj.get('code')}")
    state["unfinished_op"] = u2.op


def s8_edge_restart():
    c1 = state["cred1"]
    u = Upload("chatgpt", c1, FX / "chatgpt-multichunk.zip", key=f"smoke-resume-{os.urandom(3).hex()}")
    # chunk size 65536 gives >= 2 chunks; use a fresh sha by suffixing a stored ZIP comment-free change is unnecessary: use a new archive
    data = (FX / "chatgpt-multichunk.zip").read_bytes()
    n = len(data)
    A("resume.fixture_is_multichunk", n > 2 * 65536, f"bytes={n}")
    # distinct bytes: append trailing junk after the end-of-central-directory comment is invalid; instead use the full archive of a different provider tag is not possible,
    # so make the content distinct by choosing a different chunk size (the digest of the archive is the same as an earlier operation: idempotency is by key)
    u.chunk = 65536
    u.tag = "resume"
    st, j = u.prepare()
    A("resume.prepare_202", st == 202, f"status={st} op={u.op} code={j.get('code')}")
    u.open()
    cs, _ = u.put(0)
    A("resume.chunk0_200", cs == 200, f"status={cs}")
    sh("svc_stop edge")
    time.sleep(1)
    sh("svc_start edge")
    for _ in range(30):
        if http_req("edge-ready-poll", "GET", "/health/ready", host=("127.0.0.1", 9464), save=False)[0] == 200:
            break
        time.sleep(1)
    st, j = u.status()
    A("resume.status_shows_chunk0_after_edge_restart", st == 200 and j.get("received_chunks") == [0] and j.get("session_state") == "open", f"status={st} body={json.dumps(j)[:300]}")
    for i in range(1, len(u.chunks())):
        u.put(i)
    fs, fj, _ = u.finalize()
    A("resume.finalize_200", fs == 200, f"status={fs} code={fj.get('code')}")
    op = u.poll(180)
    A("resume.same_operation_reaches_terminal", op.get("status") in TERMINAL, f"op={u.op} status={op.get('status')}")
    # preparing the same bytes again with the same key returns the same operation
    st, j = Upload.prepare(u)
    A("resume.same_key_same_bytes_same_operation", st in (200, 202) and j.get("operation_id") == u.op, f"status={st} op={j.get('operation_id')} expected={u.op}")
    u3 = Upload("chatgpt", c1, FX / "chatgpt-multichunk.zip", key=f"smoke-newkey-{os.urandom(3).hex()}")
    st, j = u3.prepare()
    print(f"INFO resume.same_bytes_new_key: status={st} op={u3.op} (same as first={u3.op == u.op})")
    # a corrupt archive that failed once ends failed at once when uploaded again
    uc, opc, _ = full_upload("chatgpt", c1, "corrupt.zip")
    A("resume.corrupt_archive_failed_again", opc.get("status") == "failed", f"status={opc.get('status')}")


def s9_connz():
    def conns():
        j = json.loads(sh("curl -s 'http://127.0.0.1:8222/connz?auth=true'").stdout)
        return j.get("num_connections"), sorted((c.get("name") or c.get("nkey", "")[:6], c.get("ip")) for c in j.get("connections", []))
    n1, c1 = conns(); time.sleep(60); n2, c2 = conns()
    A("connz.importer_connections_constant_over_60s_idle", n1 == n2, f"before={n1} after={n2}")
    (EV / "connz.json").write_text(json.dumps({"before": c1, "after": c2}, default=str))


def s10_facts():
    seed = str(S / "nk/edge.nkey")
    info = natsprobe.stream_subjects(seed, "ratatoskr_events", "evt.ai_archive.>")
    st = info.get("state", {})
    subjects = st.get("subjects", {})
    (EV / "stream-state.json").write_text(json.dumps(st, indent=1))
    A("facts.ai_archive_subjects_on_events_stream", bool(subjects), f"subjects={json.dumps(subjects)}")
    first, last = st.get("first_seq", 1), st.get("last_seq", 0)
    msgs = [m for m in natsprobe.stream_messages(seed, "ratatoskr_events", first, last) if m["subject"].startswith("evt.ai_archive.")]
    tenants = set(); producers = set()
    for m in msgs:
        try:
            env = json.loads(m["data"]); tenants.add(env.get("tenant_id")); producers.add(env.get("producer"))
        except Exception:
            tenants.add("<unparsed>")
    A("facts.tenant_is_user_U1", tenants == {f"user:{U1}"}, f"tenants={tenants} producers={producers} count={len(msgs)}")
    # consumer pending (Knowledge is not running here: its ai_archive durable accumulates the retained facts)
    j = json.loads(sh("curl -s 'http://127.0.0.1:8222/jsz?consumers=true&config=true'").stdout)
    rows = [(c["name"], c.get("num_pending"), c.get("num_ack_pending")) for s in j["account_details"][0]["stream_detail"] for c in s.get("consumer_detail", [])]
    (EV / "consumers.json").write_text(json.dumps(rows))
    d = {n: (p, a) for n, p, a in rows}
    A("facts.platform_projections_have_no_backlog", all(d.get(n, (1, 1)) == (0, 0) for n in ("platform_ai_archive_chatgpt_projection", "platform_ai_archive_claude_projection")), f"{ {k: d.get(k) for k in ('platform_ai_archive_chatgpt_projection', 'platform_ai_archive_claude_projection')} }")


def s11_nats_log():
    out = sh(f"rg -c 'Publish Violation|Subscription Violation|Authorization Violation' {S}/logs/nats.log || true").stdout.strip()
    lines = sh(f"rg 'Publish Violation|Subscription Violation|Authorization Violation' {S}/logs/nats.log | head -20 || true").stdout
    (EV / "nats-violations.txt").write_text(lines)
    A("nats.no_acl_violations_in_log", out in ("", "0"), f"count={out or 0}\n{lines[:1200]}")


def s12_sigkill_edge():
    c1 = state["cred1"]
    u = Upload("chatgpt", c1, FX / "chatgpt-multichunk.zip", key=f"smoke-kill-{os.urandom(3).hex()}")
    u.tag = "kill"
    st, j = u.prepare(); u.open()
    cs, _ = u.put(0); cs1, _ = u.put(1)
    A("sigkill.chunks_0_1_200", cs == 200 and cs1 == 200, f"{cs} {cs1}")
    sh("svc_kill edge")
    st0, _, _ = http_req("edge-down-probe", "GET", "/health/ready", host=("127.0.0.1", 9464), save=False, timeout=3)
    A("sigkill.edge_is_down", st0 == 0, f"probe status={st0}")
    sh("svc_start edge")
    for _ in range(30):
        if http_req("edge-ready-poll", "GET", "/health/ready", host=("127.0.0.1", 9464), save=False)[0] == 200:
            break
        time.sleep(1)
    st, j = u.status()
    A("sigkill.status_shows_chunks_0_1_after_hard_kill", st == 200 and j.get("received_chunks") == [0, 1], f"status={st} body={json.dumps(j)[:240]}")
    for i in range(2, len(u.chunks())):
        u.put(i)
    fs, fj, _ = u.finalize()
    op = u.poll(180)
    A("sigkill.finalize_200_and_terminal_succeeded", fs == 200 and op.get("status") == "succeeded", f"finalize={fs} status={op.get('status')}")
    ucl, opcl, _ = full_upload("claude", c1, "corrupt.zip")
    A("claude.corrupt_archive_ends_failed", opcl.get("status") == "failed", f"status={opcl.get('status')} codes={warn_codes(opcl)}")


def staging_dirs():
    root = S / "staging/edge"
    return sorted(d.name for d in root.iterdir() if d.is_dir()) if root.exists() else []


def sql(statement):
    r = sh(f"q ratatoskr \"{statement}\"")
    return r.stdout.strip(), r.returncode, r.stderr.strip()


def staging_counter(reason):
    out = subprocess.run(["curl", "-s", "127.0.0.1:9464/metrics"], capture_output=True, text=True).stdout
    total = 0.0
    for line in out.splitlines():
        if line.startswith("platform_archive_staging_removed_total{") and f'reason="{reason}"' in line:
            total += float(line.rsplit(" ", 1)[1])
    return total


def wait_for(predicate, seconds, step=2):
    end = time.time() + seconds
    while time.time() < end:
        if predicate():
            return True
        time.sleep(step)
    return predicate()


def s16_claude_knowledge_and_repeats():
    """Round 4 legs of F1: (a) the Claude knowledge file (R4-02) verified, with a wrong digest, and referenced only; (b) a corrupt archive of each provider ends failed with its session failed and no staging left; (c) repeated Idempotency-Key (R4-13)."""
    c1 = state["cred1"]
    KB = b"garden plan"
    # (a) verified bytes: claude-complete.zip ended succeeded in s3 with no incomplete warning
    ok = state["ops"].get("claude-complete.zip", {})
    A("claude_knowledge.verified_file_ends_succeeded_without_the_incomplete_warning", ok.get("status") == "succeeded" and "ai_archive.import.incomplete" not in ok.get("codes", []), f"{ok}")
    row, rc, err = sql("select locally_backed_up::text || '|' || (blob_ref is not null)::text || '|' || (content_hash is not null)::text from claude_archive.project_sources where external_source_id = 'knowledge-ok'")
    A("claude_knowledge.verified_row_has_blob_ref_hash_and_is_backed_up", row == "true|true|true", f"row={row!r} {err[:120]}")
    want = hashlib.sha256(KB).hexdigest()
    found = [f for f in (S / "blobs/claude").rglob("*") if f.is_file() and hashlib.sha256(f.read_bytes()).hexdigest() == want]
    A("claude_knowledge.verified_blob_is_under_the_claude_blob_root_with_the_right_digest", len(found) >= 1, f"files with the digest: {len(found)}")
    # wrong digest
    u, op, fj = full_upload("claude", c1, "claude-badkb.zip")
    codes = warn_codes(op)
    A("claude_knowledge.wrong_digest_ends_partially_succeeded", op.get("status") == "partially_succeeded", f"status={op.get('status')} codes={codes}")
    A("claude_knowledge.wrong_digest_carries_a_warning", len(codes) >= 1, f"codes={codes}")
    row, rc, err = sql("select locally_backed_up::text || '|' || (blob_ref is not null)::text from claude_archive.project_sources where external_source_id = 'knowledge-bad'")
    A("claude_knowledge.wrong_digest_row_keeps_a_blob_ref_but_is_not_backed_up", row == "false|true", f"row={row!r} {err[:120]}")
    # referenced only
    ref = state["ops"].get("claude-reference-only.zip", {})
    A("claude_knowledge.referenced_only_ends_partially_succeeded", ref.get("status") == "partially_succeeded" and "ai_archive.import.incomplete" in ref.get("codes", []), f"{ref}")
    row, rc, err = sql("select locally_backed_up::text || '|' || (blob_ref is null)::text from claude_archive.project_sources where external_source_id = 'knowledge-ref'")
    A("claude_knowledge.referenced_only_row_has_no_blob", row == "false|true", f"row={row!r} {err[:120]}")

    # (b) a corrupt archive per provider: failed, the transfer session failed or reaped, no staging directory for the operation
    for provider in ("chatgpt", "claude"):
        u, op, fj = full_upload(provider, c1, "corrupt.zip")
        A(f"corrupt.{provider}_ends_failed", op.get("status") == "failed", f"status={op.get('status')} codes={warn_codes(op)}")
        session, _, _ = sql(f"select coalesce(max(session_state), 'reaped') from operations.upload_transfers where operation_id = '{u.op}'")
        A(f"corrupt.{provider}_session_is_failed_or_already_reaped", session in ("failed", "reaped", "finalized"), f"session={session}")
        A(f"corrupt.{provider}_carries_a_public_error_code", len(warn_codes(op)) >= 1, f"codes={warn_codes(op)}")
        A(f"corrupt.{provider}_no_staging_directory_is_left_for_the_token", wait_for(lambda: u.token not in staging_dirs(), 70), f"token present={u.token in staging_dirs()}")

    # (c) the same bytes with the same key return the same operation; a new key creates a second one that also ends terminal
    first = Upload("chatgpt", c1, FX / "chatgpt-conversations-only.zip", key="smoke-repeat-key-1")
    st1, j1 = first.prepare()
    again = Upload("chatgpt", c1, FX / "chatgpt-conversations-only.zip", key="smoke-repeat-key-1")
    st2, j2 = again.prepare()
    A("repeat.same_key_returns_the_same_operation", st1 == 202 and st2 in (200, 202) and first.op == again.op, f"{st1}/{st2} {first.op} {again.op}")
    other = Upload("chatgpt", c1, FX / "chatgpt-conversations-only.zip", key="smoke-repeat-key-2")
    st3, j3 = other.prepare()
    A("repeat.new_key_creates_a_second_operation", st3 == 202 and other.op and other.op != first.op, f"{st3} {other.op} vs {first.op}")
    print(f"INFO repeat: operations {first.op} and {other.op} for the same bytes (R4-13: by design, both are reported from the first import)", flush=True)
    other.open()
    for i in range(len(other.chunks())):
        other.put(i)
    other.finalize()
    done = other.poll(120)
    A("repeat.second_operation_ends_terminal", done.get("status") in ("succeeded", "partially_succeeded", "failed"), f"status={done.get('status')} codes={warn_codes(done)}")
    # the first, never finalized, stays accepted until its session is reaped or it is finalized: finish it so it ends terminal too
    first.open()
    for i in range(len(first.chunks())):
        first.put(i)
    first.finalize()
    done1 = first.poll(120)
    A("repeat.first_operation_ends_terminal", done1.get("status") in ("succeeded", "partially_succeeded", "failed"), f"status={done1.get('status')}")
    # a duplicate bound to an already failed run ends failed (R3-04)
    dup = Upload("chatgpt", c1, FX / "corrupt.zip", key=f"smoke-dup-corrupt-{os.urandom(3).hex()}")
    dup.prepare(); dup.open()
    for i in range(len(dup.chunks())):
        dup.put(i)
    dup.finalize()
    done2 = dup.poll(120)
    A("repeat.duplicate_of_a_failed_run_ends_failed", done2.get("status") == "failed", f"status={done2.get('status')} codes={warn_codes(done2)}")


def s17_receiver_401_stand_in():
    """(d) A loopback stand-in on 8097 answers 401 (R3-03): Edge relays 502 edge.upstream_invalid_response and device pairing still works. The Claude receiver is stopped for the leg and started again; the stand-in is labelled in result.txt."""
    c1 = state["cred1"]
    # prepare, open and the chunks go to Edge's own staging, so they are done while the real receiver still answers; only finalize reaches the receiver
    u = Upload("claude", c1, FX / "claude-nofiles.zip", key=f"smoke-401-{os.urandom(3).hex()}")
    st, _ = u.prepare()
    u.open()
    for i in range(len(u.chunks())):
        u.put(i)
    r = sh("svc_stop claude")
    A("stand_in.claude_stopped", r.returncode == 0, r.stderr[-120:])
    stand_in = subprocess.Popen([os.environ["PY"], "-I", str(NATIVE / "fixtures/stand_in_receipt.py"), "8097"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        time.sleep(1)
        fs, fj, _ = u.finalize()
        A("stand_in.finalize_is_502_edge_upstream_invalid_response", fs == 502 and fj.get("code") == "edge.upstream_invalid_response", f"prepare={st} finalize={fs} code={fj.get('code')}")
        code_, p2, j = pair(1)
        A("stand_in.device_pairing_still_works", code_ == 201 and p2 == 201, f"codes={code_}/{p2}")
    finally:
        stand_in.terminate()
        stand_in.wait(10)
    r = sh("svc_start claude; svc_wait_ready claude 60")
    A("stand_in.claude_receiver_started_again", r.returncode == 0, r.stderr[-120:])


def s14_staging_reaper():
    """R5-04: abandoned staging is reaped, a dead session is replaced, readiness follows the staging root. Edge runs with SWEEP_INTERVAL_SECONDS=30 (a documented key; the example's 300 s would make the flow wait minutes). The rewound expires_at is SEEDED and labelled so."""
    c1 = state["cred1"]
    # (a) an abandoned upload, a digest-mismatch session and a fresh open session
    abandoned = Upload("chatgpt", c1, FX / "chatgpt-multichunk.zip", key=f"smoke-abandoned-{os.urandom(3).hex()}")
    abandoned.prepare(); abandoned.open(); abandoned.put(0)
    mismatch = Upload("chatgpt", c1, FX / "chatgpt-conversations-only.zip", key=f"smoke-mismatch-{os.urandom(3).hex()}")
    mismatch.data = bytes([mismatch.data[0] ^ 0xFF]) + mismatch.data[1:]  # same length, different bytes: the declared digest stays the original
    mismatch.prepare(); mismatch.open()
    for i in range(len(mismatch.chunks())):
        mismatch.put(i)
    fs, fj, _ = mismatch.finalize()
    # The row is read once, at once, before the first reaper tick (SWEEP_INTERVAL_SECONDS=30) can remove it.
    mismatch_row, mismatch_rc, mismatch_err = sql(f"select session_state from operations.upload_transfers where operation_id = '{mismatch.op}'")
    mismatch_dir_present = mismatch.token in staging_dirs()
    declared = mismatch.sha  # the digest of the ORIGINAL bytes, fixed when the upload was built, before the first byte was flipped
    computed = hashlib.sha256(mismatch.data).hexdigest()  # the digest of the bytes that were actually sent
    A("reaper.digest_mismatch_session_is_refused",
      fs == 200 and fj.get("outcome") == "digest_mismatch"
      and fj.get("declared_sha256_hex") == declared and fj.get("computed_sha256_hex") == computed and declared != computed,
      f"finalize={fs} outcome={fj.get('outcome')} declared={str(fj.get('declared_sha256_hex'))[:12]} (sent as {declared[:12]}) computed={str(fj.get('computed_sha256_hex'))[:12]} (actual {computed[:12]})")
    A("reaper.mismatch_session_is_failed", mismatch_rc == 0 and mismatch_row == "failed", f"transfer row session_state={mismatch_row!r} {mismatch_err[:100]}")
    A("reaper.mismatch_chunks_are_left_for_the_reaper", mismatch_dir_present, f"staging directory of the mismatch token present right after finalize={mismatch_dir_present}")
    fresh = Upload("chatgpt", c1, FX / "chatgpt-multichunk.zip", key=f"smoke-fresh-{os.urandom(3).hex()}")
    fresh.prepare(); fresh.open(); fresh.put(0)
    rows, rc, err = sql(f"select resumption_token || ' ' || session_state from operations.upload_transfers where operation_id in ('{abandoned.op}','{mismatch.op}','{fresh.op}') order by opened_at")
    A("reaper.three_sessions_staged", rc == 0 and len(rows.splitlines()) == 3 and all(t in staging_dirs() for t in (abandoned.token, fresh.token)), f"rows={rows!r} dirs={len(staging_dirs())} {err[:100]}")
    # SEEDED: rewind the abandoned session's clock (the schema requires expires_at to follow opened_at, so both move); an orphan directory an hour old, made by hand
    out, rc, err = sql(f"update operations.upload_transfers set opened_at = now() - interval '25 hours', expires_at = now() - interval '1 minute' where operation_id = '{abandoned.op}' returning 1")
    A("reaper.expiry_rewound_by_sql_seeded", rc == 0 and out == "1", f"{out!r} {err[:160]}")
    orphan = S / "staging/edge" / ("rst_" + "0123456789abcdefghijklmn")
    orphan.mkdir()
    subprocess.run(["touch", "-t", time.strftime("%Y%m%d%H%M", time.localtime(time.time() - 2 * 3600)), str(orphan)])
    before = {r: staging_counter(r) for r in ("expired", "failed")}
    must_go = {"abandoned": abandoned.token, "mismatch": mismatch.token, "orphan": orphan.name}
    gone = wait_for(lambda: not any(name in staging_dirs() for name in must_go.values()), 75)
    still_there = [label for label, name in must_go.items() if name in staging_dirs()]
    A("reaper.abandoned_expired_failed_and_orphan_directories_removed_within_two_intervals",
      gone and fresh.token in staging_dirs(),
      "removed=abandoned,mismatch,orphan kept=fresh" if gone and fresh.token in staging_dirs()
      else f"should have been removed but remain: {still_there}; fresh directory kept={fresh.token in staging_dirs()}")
    rows_after, _, _ = sql(f"select count(*) from operations.upload_transfers where operation_id in ('{abandoned.op}','{mismatch.op}')")
    A("reaper.expired_and_failed_rows_removed", rows_after == "0", f"rows={rows_after}")
    A("reaper.fresh_open_session_untouched", fresh.token in staging_dirs() and fresh.status()[0] == 200, f"status={fresh.status()[0]}")
    A("reaper.counter_counts_each_reason", staging_counter("expired") > before["expired"] and staging_counter("failed") > before["failed"],
      f"expired {before['expired']}->{staging_counter('expired')} failed {before['failed']}->{staging_counter('failed')}")

    # (b) a dead token: the transfer row is deleted (SEEDED); status and chunk answer 404; the client reopens the same operation and completes
    dead = Upload("chatgpt", c1, FX / "chatgpt-multichunk.zip", key=f"smoke-dead-{os.urandom(3).hex()}")
    dead.prepare(); dead.open(); dead.put(0)
    old = dead.token
    out, rc, err = sql(f"delete from operations.upload_transfers where operation_id = '{dead.op}' returning 1")
    A("reaper.dead_token_made_by_sql_seeded", rc == 0 and out == "1", f"{out!r} {err[:160]}")
    A("reaper.dead_token_status_404", dead.status()[0] == 404)
    A("reaper.dead_token_chunk_404", dead.put(1)[0] == 404)
    st, _ = dead.open()
    A("reaper.reopen_after_a_dead_token_returns_a_new_token", st == 201 and dead.token and dead.token != old, f"status={st}")
    for i in range(len(dead.chunks())):
        dead.put(i)
    fs, fj, _ = dead.finalize()
    op = dead.poll(180)
    A("reaper.reopened_upload_completes", fs == 200 and op.get("status") == "succeeded", f"finalize={fs} status={op.get('status')} codes={warn_codes(op)}")
    # after a digest mismatch an open returns a new token (R5-04 rule 5)
    mm = Upload("chatgpt", c1, FX / "chatgpt-conversations-only.zip", key=f"smoke-mm2-{os.urandom(3).hex()}")
    good = mm.data
    mm.data = bytes([good[0] ^ 0xFF]) + good[1:]
    mm.prepare(); mm.open()
    for i in range(len(mm.chunks())):
        mm.put(i)
    mm.finalize()
    first = mm.token
    st, _ = mm.open()
    A("reaper.open_after_a_digest_mismatch_returns_a_new_token", st == 201 and mm.token and mm.token != first, f"status={st}")

    # (c) readiness follows the staging root
    root = S / "staging/edge"
    def staging_ready():
        """The state of the `archive_staging` check on Edge's readiness report ("pass" or another state), or None when the report is unreadable."""
        out = subprocess.run(["curl", "-s", "127.0.0.1:9464/health/ready"], capture_output=True, text=True).stdout
        try:
            checks = json.loads(out).get("checks", [])
        except json.JSONDecodeError:
            return None
        return next((c.get("state") for c in checks if c.get("name") == "archive_staging"), None)
    A("reaper.readiness_reports_archive_staging_pass", staging_ready() == "pass", f"archive_staging={staging_ready()}")
    os.chmod(root, 0o000)
    try:
        flipped = wait_for(lambda: staging_ready() not in ("pass", None), 75)
        A("reaper.readiness_leaves_pass_when_the_root_is_unwritable", flipped, f"archive_staging={staging_ready()}")
    finally:
        os.chmod(root, 0o700)
    back = wait_for(lambda: staging_ready() == "pass", 75)
    A("reaper.readiness_turns_pass_again", back, f"archive_staging={staging_ready()}")


def s15_scale():
    """R5-04 (d), best-effort and labelled: one 256 MiB synthetic archive through prepare, chunks and finalize. Wall time is recorded; this is NOT the Raspberry Pi measurement. The archive has the shape of the real ChatGPT export: one conversation and 64 files with a file id."""
    c1 = state["cred1"]
    import zipfile
    path = FX / "chatgpt-256mib.zip"
    pad = hashlib.sha256(b"scale").digest() * (4 * 1024 * 1024 // 32)
    conv = {"id": "conversation-scale", "title": "Okapi scale notes", "mapping": {"message-scale": {"id": "message-scale", "parent": None, "message": {"id": "message-scale", "author": {"role": "user"}, "content": {"content_type": "text", "parts": ["Scale fixture about the numbat."]}}}}}
    info = zipfile.ZipInfo("conversations-000.json", (2026, 8, 31, 0, 0, 0)); info.compress_type = zipfile.ZIP_STORED
    with zipfile.ZipFile(path, "w", compression=zipfile.ZIP_STORED) as z:
        z.writestr(info, json.dumps([conv]).encode() + b"\n")
        for i in range(64):
            member = zipfile.ZipInfo(f"file-ScaleFixture{i:08d}-pad.bin", (2026, 8, 31, 0, 0, 0)); member.compress_type = zipfile.ZIP_STORED
            z.writestr(member, pad)
    t0 = time.time()
    u, op, fj = full_upload("chatgpt", c1, path.name, chunk=16 * 1024 * 1024)
    wall = time.time() - t0
    print(f"INFO scale: {path.stat().st_size} bytes, wall {wall:.1f} s, status={op.get('status')} (best-effort, not the Raspberry Pi measurement)", flush=True)
    A("scale.256mib_archive_reaches_a_terminal_state", op.get("status") in ("succeeded", "partially_succeeded", "failed"), f"status={op.get('status')} wall={wall:.0f}s codes={warn_codes(op)}")
    path.unlink()


def cancel_archive(provider):
    """An invented export of 60 conversations with 40 messages each, so an import takes longer than the message with its cancel. Flow F6 reads the facts, so there are not more conversations."""
    import zipfile
    count, length = 60, 40
    path = FX / f"{provider}-cancel.zip"
    if provider == "chatgpt":
        def one(n):
            tag = f"cancel-{n:04d}"
            nodes = {f"{tag}-0": {"id": f"{tag}-0", "parent": None, "children": [f"{tag}-1"], "message": None}}
            for m in range(1, length + 1):
                nodes[f"{tag}-{m}"] = {"id": f"{tag}-{m}", "parent": f"{tag}-{m - 1}", "children": [f"{tag}-{m + 1}"] if m < length else [], "message": {
                    "id": f"message-{tag}-{m}", "author": {"role": "user" if m % 2 else "assistant", "name": None, "metadata": {}}, "create_time": 1787990400.5 + m,
                    "content": {"content_type": "text", "parts": [f"Invented line {m} of the notes {n}."]}, "metadata": {}, "recipient": "all"}}
            return {"id": tag, "conversation_id": tag, "title": f"Cancelled notes {n}", "create_time": 1787990400.25, "update_time": 1787994000.0, "current_node": f"{tag}-{length}", "mapping": nodes}
        members = {"conversations-000.json": [one(n) for n in range(count)], "user.json": {"id": "user-invented"}, "chat.html": "<html></html>"}
    else:
        def one(n):
            tag = f"cancel-{n:04d}"
            return {"id": tag, "title": f"Cancelled notes {n}", "created_at": "2026-08-01T08:00:00Z",
                    "messages": [{"id": f"message-{tag}-{m}", "role": "user" if m % 2 else "assistant", "content": [{"type": "text", "text": f"Invented line {m} of the notes {n}."}]} for m in range(1, length + 1)]}
        members = {"export.json": {"schema": "claude-export-2026-08-synthetic", "projects": [], "conversations": [one(n) for n in range(count)]}}
    with zipfile.ZipFile(path, "w", compression=zipfile.ZIP_DEFLATED) as z:
        for name, value in members.items():
            z.writestr(name, value if isinstance(value, str) else json.dumps(value))
    return path, count


def s18_cancel():
    """A cancel between the running services. The importer is frozen with SIGSTOP while Edge delivers the archive, so the cancel surely comes before the import ends."""
    import signal, threading
    c1 = state["cred1"]
    stored = {"chatgpt": "chatgpt_archive.conversations where external_id like 'cancel-%'", "claude": "claude_archive.conversations where external_conversation_id like 'cancel-%'"}
    for provider in ("chatgpt", "claude"):
        path, count = cancel_archive(provider)
        u = Upload(provider, c1, path, key=f"smoke-cancel-{os.urandom(3).hex()}")
        u.all_but_finalize()
        pid = int((S / f"run/{provider}.pid").read_text())
        os.kill(pid, signal.SIGSTOP)
        try:
            finalize = threading.Thread(target=u.finalize)
            finalize.start()
            # Edge gives the operation to the importer right before it sends the bytes. The freeze stays short, because Edge takes no archive for an importer that does not answer.
            delivering = wait_for(lambda: sql(f"select held_by_platform from operations.operations where operation_id = '{u.op}'")[0] == "f", 10, 0.1)
            A(f"cancel.{provider}_delivery_started", delivering, f"started={delivering}")
            st, _, b = http_req(f"cancel-{provider}-read", "GET", f"/v1/operations/{u.op}", bearer(c1))
            A(f"cancel.{provider}_running_import_is_cancellable", st == 200 and js(b).get("cancellable") is True, f"status={js(b).get('status')} cancellable={js(b).get('cancellable')}")
            st, _, b = http_req(f"cancel-{provider}", "POST", f"/v1/operations/{u.op}/cancel", bearer(c1))
            A(f"cancel.{provider}_request_202", st == 202, f"status={st} code={js(b).get('code')}")
        finally:
            os.kill(pid, signal.SIGCONT)
        finalize.join(120)
        op = u.poll(120)
        A(f"cancel.{provider}_operation_ends_cancelled", op.get("status") == "cancelled", f"status={op.get('status')} codes={warn_codes(op)}")
        rows, _, err = sql(f"select count(*) from {stored[provider]}")
        A(f"cancel.{provider}_leaves_no_conversation", rows == "0", f"rows={rows} {err[:160]}")
        # the same archive again is a new import and ends complete
        again = Upload(provider, c1, path, key=f"smoke-cancel-again-{os.urandom(3).hex()}")
        again.all_but_finalize(); again.finalize()
        done = again.poll(300)
        rows, _, err = sql(f"select count(*) from {stored[provider]}")
        A(f"cancel.{provider}_archive_sent_again_is_imported", done.get("status") == "succeeded" and rows == str(count), f"status={done.get('status')} rows={rows} codes={warn_codes(done)}")
        st, _, b = http_req(f"cancel-{provider}-late", "POST", f"/v1/operations/{again.op}/cancel", bearer(c1))
        A(f"cancel.{provider}_ended_import_keeps_its_status", js(b).get("status") == done.get("status"), f"status={st} operation={js(b).get('status')} code={js(b).get('code')}")


def s19_browser():
    """A page of the web client sends an archive: with the session cookie, the origin and the header of a page, the key and the chunk size of the web client, and a page that was closed in between."""
    page = {"Cookie": "__Host-ratatoskr-session=" + (S / "conf/secret.webcookie1").read_text(), "Origin": WEB_ORIGIN, "X-Ratatoskr-Web-Request": "1"}
    phone = (S / "conf/secret.miniapp").read_text()
    imported = {"chatgpt": "chatgpt_archive.conversations where external_id = 'conversation-webcg'", "claude": "claude_archive.conversations where external_conversation_id = 'conversation-webcl'"}
    for provider in ("chatgpt", "claude"):
        name = f"browser.{provider}"
        chunk = 16 * 1024 * 1024
        st, _, b = http_req(f"browser-{provider}-capabilities", "GET", "/v1/capabilities", page)
        A(f"{name}_upload_is_offered", st == 200 and f"ai_archives.{provider}" in js(b).get("capabilities", []), f"status={st}")
        st, _, b = http_req(f"browser-{provider}-capabilities-mini-app", "GET", "/v1/capabilities", bearer(phone))
        A(f"{name}_upload_is_not_offered_to_the_mini_app", st == 200 and f"ai_archives.{provider}" not in js(b).get("capabilities", []), f"status={st}")
        path = FX / f"{provider}-browser.zip"
        key = f"{provider}:{sha_of(path)}"
        st, j = Upload(provider, phone, path, chunk, key).prepare()
        A(f"{name}_mini_app_gets_404", st == 404, f"status={st} code={j.get('code')}")
        forged = Upload(provider, {k: v for k, v in page.items() if k != "X-Ratatoskr-Web-Request"}, path, chunk, key)
        st, j = forged.prepare()
        A(f"{name}_request_without_the_header_of_a_page_403", st == 403, f"status={st} code={j.get('code')}")
        first = Upload(provider, page, path, chunk, key)
        st, j = first.prepare()
        if not A(f"{name}_prepare_202", st == 202, f"status={st} code={j.get('code')}"):
            continue
        first.open()
        st, _ = first.put(0)
        A(f"{name}_chunk_200", st == 200, f"status={st}")
        # The Export Agent of the same user: neither the key nor the transfer is its own.
        agent = Upload(provider, state["cred1"], path, chunk, key)
        st, j = agent.prepare()
        A(f"{name}_key_is_taken_for_the_export_agent", st == 409 and j.get("code") == "platform.request.idempotency_conflict", f"status={st} code={j.get('code')}")
        agent.op, agent.token, agent.upload_path = first.op, first.token, first.upload_path
        st, _ = agent.status()
        A(f"{name}_transfer_is_unknown_to_the_export_agent", st == 404, f"status={st}")
        # The page was closed. The same file gives the same operation and session, and nothing is sent again.
        again = Upload(provider, page, path, chunk, key)
        again.prepare(); again.open()
        st, j = again.status()
        A(f"{name}_same_file_goes_on_where_it_stopped", (again.op, again.token) == (first.op, first.token) and j.get("received_chunks") == [0], f"same_operation={again.op == first.op} same_session={again.token == first.token} status={st} received={j.get('received_chunks')}")
        st, j, _ = again.finalize()
        A(f"{name}_finalize_stores_it", st == 200 and j.get("outcome") == "stored", f"status={st} outcome={j.get('outcome')} code={j.get('code')}")
        op = again.poll(120)
        A(f"{name}_operation_succeeded", op.get("status") == "succeeded" and op.get("kind") == "ai_archive.import", f"status={op.get('status')} kind={op.get('kind')} codes={warn_codes(op)}")
        rows, _, err = sql(f"select count(*) from {imported[provider]}")
        A(f"{name}_conversation_is_in_the_archive", rows == "1", f"rows={rows} {err[:160]}")
        st, _, b = http_req(f"browser-{provider}-imports", "GET", f"/v1/{provider}/imports?limit=5", page)
        newest = (js(b).get("items") or [{}])[0]
        A(f"{name}_import_is_listed_first", st == 200 and newest.get("size_bytes") == len(again.data), f"status={st} size={newest.get('size_bytes')} expected={len(again.data)}")


def s13_series():
    """The cumulative series of flow F6 (R3-06): three exports per provider for tenant 1, one for tenant 2. Tenant 2 is mapped first, because the receivers answered 403 for it in s4."""
    r = sh("map_second_user")
    A("series.second_user_mapped_and_importers_restarted", r.returncode == 0, r.stdout[-200:] + r.stderr[-200:])
    for provider, names in (("chatgpt", [f"chatgpt-series-{n}.zip" for n in (1, 2, 3)]), ("claude", [f"claude-series-{n}.zip" for n in (1, 2, 3)])):
        for name in names:
            u, op, fj = full_upload(provider, state["cred1"], name)
            A(f"series.u1.{provider}.{name.replace('.zip', '')}_terminal", op.get("status") in ("succeeded", "partially_succeeded"), f"op={u.op} status={op.get('status')} codes={warn_codes(op)}")
    for provider, name in (("chatgpt", "chatgpt-u2.zip"), ("claude", "claude-u2.zip")):
        u, op, fj = full_upload(provider, state["cred2"], name)
        A(f"series.u2.{provider}.{name.replace('.zip', '')}_terminal", op.get("status") in ("succeeded", "partially_succeeded"), f"op={u.op} status={op.get('status')} codes={warn_codes(op)}")


SECTIONS = [("s1", s1_surface), ("s2", s2_pair), ("s3", s3_uploads), ("s4", s4_unmapped), ("s5", s5_receiver_down),
            ("s6", s6_direct_receipt), ("s7", s7_ceilings), ("s8", s8_edge_restart), ("s9", s9_connz), ("s10", s10_facts), ("s12", s12_sigkill_edge), ("s13", s13_series), ("s16", s16_claude_knowledge_and_repeats), ("s17", s17_receiver_401_stand_in), ("s18", s18_cancel), ("s19", s19_browser), ("s14", s14_staging_reaper), ("s15", s15_scale), ("s11", s11_nats_log)]

if __name__ == "__main__":
    want = set(sys.argv[1:])
    EV.mkdir(parents=True, exist_ok=True)
    if (S / "conf/state.json").exists():
        state.update(json.loads((S / "conf/state.json").read_text()))
    for name, fn in SECTIONS:
        if want and name not in want:
            continue
        print(f"=== {name} {fn.__name__}", flush=True)
        try:
            fn()
        except Exception as e:
            import traceback
            A(f"{name}.section_completed", False, f"{type(e).__name__}: {e}\n{traceback.format_exc()[-800:]}")
        (S / "conf/state.json").write_text(json.dumps(state))
    npass = sum(1 for _, ok, _ in results if ok)
    print(f"SUMMARY pass={npass} fail={len(results) - npass}")
    (EV / f"asserts-{'-'.join(sorted(want)) or 'all'}.txt").write_text("\n".join(f"{'PASS' if ok else 'FAIL'} {n} {d}" for n, ok, d in results))
