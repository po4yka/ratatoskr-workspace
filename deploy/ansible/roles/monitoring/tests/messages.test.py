#!/usr/bin/env python3
"""What the owner reads for each alert. Prints one line for each problem.

Usage: messages.test.py IMAGE, the image of Alertmanager. Needs Docker.
"""

import json
import pathlib
import re
import subprocess
import sys

ROLE = pathlib.Path(__file__).resolve().parents[1]
READY = {"alertname": "RatatoskrServiceNotReady", "alertgroup": "ratatoskr-host"}
LAG = {"alertname": "RatatoskrKnowledgeConsumerLag", "alertgroup": "ratatoskr-bus"}

# The labels, the annotations, whether it is over, and the text.
CASES = [
    ([({**READY, "service": "x", "look": "sudo systemctl status ratatoskr-x"}, {}, False)],
     "🔴 x is not ready\nIt has not passed its readiness check for ten minutes. First: sudo systemctl status ratatoskr-x\n"),
    ([({**READY, "service": "bus"}, {}, True), ({**READY, "service": "public-address"}, {}, True)],
     "✅ Over: The bus is not ready\n✅ Over: The public address of the web client is not ready\n"),
    ([({**READY, "service": name, "look": "l"}, {}, False) for name in ("a", "b", "c", "web-client")],
     "🔴 a is not ready\n🔴 b is not ready\n🔴 c is not ready\n🔴 The web client is not ready\n"
     "Many at once have one cause. First: sudo docker ps -a, for shared-postgres and ratatoskr-nats\n"),
    ([({"alertname": "RatatoskrReadinessUnknown"}, {}, False)],
     "🔴 Nobody checks the services, the volumes and the backups\nratatoskr-readiness has given no answer for ten minutes, "
     "so an outage would raise no alert. First: sudo systemctl status ratatoskr-readiness\n"),
    ([({"alertname": "RatatoskrVolumeAlmostFull", "volume": "/mnt/nvme"}, {"value": "9%"}, False)],
     "🔴 /mnt/nvme is almost full\nOnly 9% of it is free, and PostgreSQL and the bus stop when nothing is. "
     "First: sudo du -xhd2 /mnt/nvme | sort -h | tail\n"),
    ([({"alertname": "RatatoskrBackupOverdue", "unit": "ratatoskr-offhost-files.service"}, {"value": "2d 3h"}, False)],
     "🔴 The copy of the files off the host is overdue\nThe last success is 2d 3h ago. First: sudo journalctl -u "
     "ratatoskr-offhost-files.service -n 30, then sudo systemctl start ratatoskr-offhost-files.service\n"),
    ([({"alertname": "RatatoskrMetricsMissing", "service": "x", "instance": "127.0.0.1:9087"}, {}, False)],
     "🔴 x gives no metrics\nIt is ready, and its metrics could not be read for half an hour, so some alerts cannot see it. "
     "First: curl -sS http://127.0.0.1:9087/metrics | head\n"),
    ([(LAG, {"summary": "Of Platform", "description": "It is late."}, False)],
     "🔴 Of Platform\nIt is late. First: sudo systemctl status ratatoskr-knowledge; "
     "sudo tail -n 20 /mnt/nvme/ratatoskr/logs/knowledge.log\n"),
    ([({"alertname": "Test"}, {"summary": "A test", "description": "Nothing is wrong."}, False)],
     "🔴 A test\nNothing is wrong.\n"),
]


def render(image, alerts):
    status = [{"status": "resolved" if over else "firing", "labels": labels, "annotations": annotations}
              for labels, annotations, over in alerts]
    common = dict(set.intersection(*(set(labels.items()) for labels, _, _ in alerts)))
    data = {"status": status[0]["status"], "alerts": status, "commonLabels": common, "groupLabels": {}, "commonAnnotations": {}}
    command = ["docker", "run", "--rm", "-i", "--network", "none", "-v", f"{ROLE}/files:/files:ro", "--entrypoint", "sh", image, "-c",
               "cat > /tmp/data && amtool template render --template.glob=/files/messages.tmpl --template.data=/tmp/data "
               "--template.text='{{ template \"ratatoskr.message\" . }}'"]
    return subprocess.run(command, input=json.dumps(data), capture_output=True, text=True, check=True).stdout


def main():
    problems = []
    for alerts, expected in CASES:
        found = render(sys.argv[1], alerts)
        if found.rstrip("\n") != expected.rstrip("\n"):
            problems.append(f"expected {expected!r}\n   found {found!r}")
    rules = (ROLE / "files/ratatoskr-host-alerts.rules.yml").read_text()
    tested = {labels["alertname"] for alerts, _ in CASES for labels, _, over in alerts if not over}
    problems += [f"{name} has no case" for name in re.findall(r"alert: (\w+)", rules) if name not in tested]
    print("\n".join(problems) or "the messages: SUCCESS")
    sys.exit(bool(problems))


if __name__ == "__main__":
    main()
