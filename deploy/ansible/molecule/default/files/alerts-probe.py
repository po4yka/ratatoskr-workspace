#!/usr/bin/python3
"""Breaks things on the stand-in host and reads what the owner would get in Telegram.

It shortens the waiting times of the installed rules, breaks and repairs a service and a backup, and
puts the files back. prepare.yml has the stand-in of the Bot API, which writes each message to a file.

Usage: alerts-probe.py RULES ROUTES SCRAPE, the three installed files.
"""

import json
import os
import pathlib
import re
import signal
import subprocess
import sys
import time
import urllib.request

MESSAGES = pathlib.Path("/root/alerts.jsonl")
OUTAGE = pathlib.Path("/run/telegram-is-down")
STAMP = "/var/lib/ratatoskr-monitoring/ratatoskr-backup.service"
QUIET = 6  # Three group intervals as set below, so a second message would have come.
START = time.monotonic()


def run(*command):
    subprocess.run(command, check=True, stdout=subprocess.DEVNULL)


def reload(port):
    request = urllib.request.Request(f"http://127.0.0.1:{port}/-/reload", method="POST")
    urllib.request.urlopen(request, timeout=10).close()


def failed_messages():
    with urllib.request.urlopen("http://127.0.0.1:9093/metrics", timeout=10) as answer:
        text = answer.read().decode()
    pattern = r'^alertmanager_notifications_failed_total\{integration="telegram".*\} (\S+)$'
    return sum(float(value) for value in re.findall(pattern, text, re.M))


def answers(path):
    try:
        with urllib.request.urlopen(f"http://127.0.0.1:{path}", timeout=5) as answer:
            return answer.status == 200
    except OSError:
        return False


def process(container):
    command = ["docker", "inspect", "-f", "{{.State.Pid}}", container]
    return int(subprocess.run(command, check=True, capture_output=True, text=True).stdout)


def kill(container, health):
    """It ends without a warning, as after a crash. Docker has to start it again."""
    before = process(container)
    os.kill(before, signal.SIGKILL)
    wait_for(f"{container} comes back", lambda: process(container) not in (0, before) and answers(health))


def send(over, *alerts):
    """To Alertmanager itself, for alerts that take an hour to come."""
    ends = {"endsAt": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())} if over else {}
    body = json.dumps([{"labels": labels, "annotations": {"summary": "late"}, **ends} for labels in alerts])
    headers = {"Content-Type": "application/json"}
    request = urllib.request.Request("http://127.0.0.1:9093/api/v2/alerts", body.encode(), headers)
    urllib.request.urlopen(request, timeout=10).close()


def messages():
    if not MESSAGES.exists():
        return []
    return [json.loads(line)["text"] for line in MESSAGES.read_text().splitlines()]


def wait_for(what, condition, seconds=90):
    end = time.monotonic() + seconds
    while not condition():
        if time.monotonic() > end:
            sys.exit(f"FAIL: {what}: nothing in {seconds} s. The messages are: {messages()}")
        time.sleep(0.5)


def expect(what, *texts, quiet=QUIET):
    """Exactly these messages since the last call, in this order, and no other one after them."""
    wait_for(what, lambda: len(messages()) >= len(texts))
    time.sleep(quiet)
    found = messages()
    if len(found) != len(texts) or not all(text in one for text, one in zip(texts, found)):
        sys.exit(f"FAIL: {what}: expected {texts}, found {found}")
    MESSAGES.unlink(missing_ok=True)
    print(f"{time.monotonic() - START:4.0f} s ok: {what}", flush=True)


def shorten(rules, routes, scrape):
    """Returns the texts as they were."""
    before = {}

    def edit(path, *changes):
        before[path] = text = path.read_text()
        for pattern, new in changes:
            text, count = re.subn(pattern, new, text)
            if not count:
                sys.exit(f"FAIL: {path} has no {pattern}")
        path.write_text(text)

    waits = r"(alert: (?:RatatoskrServiceNotReady|RatatoskrBackupOverdue)\n.*\n +for:) \w+"
    edit(rules, (r"interval: 30s", "interval: 2s\n    eval_delay: 0s\n    params: {latency_offset: [1s]}"), (waits, r"\1 0m"))
    edit(routes, (r"group_wait: 1m", "group_wait: 1s"), (r"group_interval: 5m", "group_interval: 2s"))
    edit(scrape, (r"scrape_interval: 30s", "scrape_interval: 2s"), (r"scrape_timeout: 10s", "scrape_timeout: 2s"))
    return before


def main():
    paths = [pathlib.Path(path) for path in sys.argv[1:]]
    ports = [8880, 9093, 8428]
    expect("nothing is wrong, so there is no message")
    if "http://127.0.0.1:" not in paths[1].read_text():
        sys.exit("FAIL: the messages do not go to the stand-in")
    before = shorten(*paths)
    try:
        for port in ports:
            reload(port)
        expect("the short waiting times alone are no message")

        kill("ratatoskr-victoriametrics", "8428/health")
        kill("ratatoskr-vmalert", "8880/health")
        kill("ratatoskr-alertmanager", "9093/-/healthy")
        expect("each program that crashed comes back, without a message")

        lag = {"alertname": "RatatoskrKnowledgeConsumerLag", "alertgroup": "ratatoskr-bus"}
        stopped = {"alertname": "RatatoskrServiceNotReady", "service": "knowledge", "look": "x"}
        send(False, stopped, lag)
        expect("a Knowledge that is not ready and late is one message", "🔴 knowledge is not ready\n")
        send(True, lag, stopped)
        expect("and one more when both are over", "✅ Over: knowledge is not ready")

        run("systemctl", "stop", "ratatoskr-x.service")
        expect("a stopped service is one message", "🔴 x is not ready\n")
        run("docker", "restart", "ratatoskr-alertmanager", "ratatoskr-vmalert")
        expect("a restart of the stack does not repeat it", quiet=15)
        run("systemctl", "start", "ratatoskr-x.service")
        expect("its return is one more", "✅ Over: x is not ready")

        three_days_ago = time.time() - 3 * 86400
        os.utime(STAMP, (three_days_ago, three_days_ago))
        expect("an old dump is one message", "🔴 The dump of the database is overdue\n")
        run("systemctl", "start", "ratatoskr-backup.service")
        expect("the next dump is one more", "✅ Over: The dump of the database is overdue")

        failed = failed_messages()
        OUTAGE.touch()
        run("systemctl", "stop", "ratatoskr-x.service")
        wait_for("Telegram takes no message", lambda: failed_messages() > failed)
        # Its state is on the disk, and vmalert sends what still burns.
        run("docker", "restart", "ratatoskr-alertmanager")
        OUTAGE.unlink()
        expect("an outage of Telegram only delays the message", "🔴 x is not ready\n")
        failed = failed_messages()
        OUTAGE.touch()
        run("systemctl", "start", "ratatoskr-x.service")
        wait_for("Telegram takes no message", lambda: failed_messages() > failed)
        OUTAGE.unlink()
        expect("and also the one that it is over", "✅ Over: x is not ready")
    finally:
        OUTAGE.unlink(missing_ok=True)
        run("systemctl", "start", "ratatoskr-x.service")
        for path, port in zip(paths, ports):
            # Written in place: the containers read it through its group.
            path.write_text(before[path])
            reload(port)


if __name__ == "__main__":
    main()
