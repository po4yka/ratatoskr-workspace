#!/usr/bin/python3
"""Answers one scrape: what is ready, how much space the volumes have, and when a backup last worked.

VictoriaMetrics reads the metrics of the services itself. This program gives what no service says about
itself, in one place and under one name. It keeps no state and asks only while a scrape waits.

Usage: ratatoskr-readiness.py CONFIG, a JSON file with
- `listen`: [address, port];
- `services`: name, `look` (the command that a person starts with), and one of `port` with `path`,
  `port` with `consumer` (the durable of a service without a listener, at the monitoring port of NATS),
  and `url`, an address outside of the host;
- `volumes`: paths;
- `backups`: unit and `max_age_seconds`;
- `stamps`: the directory with a file for each of these units, which each success touches.
"""

import concurrent.futures
import http.client
import http.server
import json
import os
import sys
import urllib.parse

PROBE_SECONDS = 3
ANSWER_SECONDS = 4  # The scrape has ten. A lookup of a name has no deadline of its own.


def waits_for_work(jetstream, consumer):
    """Whether the durable has a request for work. The browser worker sends one only while Chromium runs."""
    return any(
        detail["name"] == consumer and detail.get("num_waiting", 0) > 0
        for account in jetstream.get("account_details") or []
        for stream in account.get("stream_detail") or []
        for detail in stream.get("consumer_detail") or []
    )


def is_ready(service):
    if "url" in service:
        url = urllib.parse.urlsplit(service["url"])
        kind = http.client.HTTPSConnection if url.scheme == "https" else http.client.HTTPConnection
        connection, path = kind(url.netloc, timeout=PROBE_SECONDS), url.path
    else:
        connection = http.client.HTTPConnection("127.0.0.1", service["port"], timeout=PROBE_SECONDS)
        path = service.get("path", "/jsz?streams=true&consumers=true")
    try:
        connection.request("GET", path, headers={"User-Agent": "ratatoskr-readiness"})
        answer = connection.getresponse()
        if answer.status != 200 or "consumer" not in service:
            return answer.status == 200
        return waits_for_work(json.load(answer), service["consumer"])
    except (OSError, http.client.HTTPException, ValueError):
        return False
    finally:
        connection.close()


def last_success(stamp):
    """The time of the stamp, or 0 without one, so that a lost stamp is as bad as an old backup."""
    try:
        return int(os.stat(stamp).st_mtime)
    except FileNotFoundError:
        return 0


def metrics(config, pool):
    asked = [(service, pool.submit(is_ready, service)) for service in config["services"]]
    done = concurrent.futures.wait([answer for _, answer in asked], timeout=ANSWER_SECONDS).done
    lines = [
        f'ratatoskr_service_ready{{service="{service["name"]}",look="{service["look"]}"}} '
        f"{int(answer in done and answer.result())}"
        for service, answer in asked
    ]
    for volume in config["volumes"]:
        space = os.statvfs(volume)
        lines += [
            f'ratatoskr_volume_size_bytes{{volume="{volume}"}} {space.f_blocks * space.f_frsize}',
            f'ratatoskr_volume_available_bytes{{volume="{volume}"}} {space.f_bavail * space.f_frsize}',
        ]
    for backup in config["backups"]:
        labels = f'{{unit="{backup["unit"]}"}}'
        lines += [
            f"ratatoskr_backup_last_success_timestamp_seconds{labels} {last_success(os.path.join(config['stamps'], backup['unit']))}",
            f"ratatoskr_backup_max_age_seconds{labels} {backup['max_age_seconds']}",
        ]
    return "\n".join(lines) + "\n"


def main():
    with open(sys.argv[1], encoding="utf-8") as file:
        config = json.load(file)
    pool = concurrent.futures.ThreadPoolExecutor(max_workers=2 * len(config["services"]) + 1)

    class Scrape(http.server.BaseHTTPRequestHandler):
        timeout = 5

        def do_GET(self):
            if self.path != "/metrics":
                self.send_error(404)
                return
            body = metrics(config, pool).encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/plain; version=0.0.4")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, *_):
            """A scrape every 30 seconds is not worth a line."""

    server = http.server.ThreadingHTTPServer(tuple(config["listen"]), Scrape)
    print(f"listening on {server.server_address[0]}:{server.server_address[1]}", flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()
