#!/usr/bin/python3
"""Answers one scrape: is each enrolled service ready, and how much space do the volumes have.

The collector of the host is a container, so it cannot reach the operator listeners on loopback, and
the node-exporter of the host collects no filesystem series. This program does both and nothing else:
it keeps no state and asks the services only while a scrape waits.

Usage: ratatoskr-readiness.py CONFIG, a JSON file with `listen` ([address, port]), `services`
(name, port, path) and `volumes` (paths).
"""

import concurrent.futures
import http.client
import http.server
import json
import os
import sys

PROBE_SECONDS = 3  # The scrape has five.


def is_ready(service):
    connection = http.client.HTTPConnection("127.0.0.1", service["port"], timeout=PROBE_SECONDS)
    try:
        connection.request("GET", service["path"])
        return connection.getresponse().status == 200
    except (OSError, http.client.HTTPException):
        return False
    finally:
        connection.close()


def metrics(config, pool):
    services = config["services"]
    lines = [
        f'ratatoskr_service_ready{{service="{service["name"]}"}} {int(ready)}'
        for service, ready in zip(services, pool.map(is_ready, services))
    ]
    for volume in config["volumes"]:
        space = os.statvfs(volume)
        lines += [
            f'ratatoskr_volume_size_bytes{{volume="{volume}"}} {space.f_blocks * space.f_frsize}',
            f'ratatoskr_volume_available_bytes{{volume="{volume}"}} {space.f_bavail * space.f_frsize}',
        ]
    return "\n".join(lines) + "\n"


def main():
    with open(sys.argv[1], encoding="utf-8") as file:
        config = json.load(file)
    pool = concurrent.futures.ThreadPoolExecutor(max_workers=max(len(config["services"]), 1))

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
            """A scrape every 15 seconds is not worth a line."""

    server = http.server.ThreadingHTTPServer(tuple(config["listen"]), Scrape)
    print(f"listening on {server.server_address[0]}:{server.server_address[1]}", flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()
