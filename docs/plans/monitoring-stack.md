# Monitoring with alerts to Telegram

**Goal.** When something of Ratatoskr on the one host breaks, the owner gets one clear Telegram message, and one more when
it works again. The change comes to `main` only after the main path works on the host.

## Decisions

| Decision | Reason |
|---|---|
| The playbook makes the stack: VictoriaMetrics, vmalert and Alertmanager in one compose project, images pinned by digest. The editing of a foreign stack, its `ufw` rules and `extra_hosts` go away | The host has no such stack and no firewall (ADR-0015) |
| The three containers use the network of the host and listen on `127.0.0.1` only (8428, 8880, 9093) | A collector on a bridge reaches only listeners on `0.0.0.0`, so every other operator port would have to open. The price: these containers can reach every loopback listener. They run as a user of their own, read-only and without capabilities |
| `ratatoskr-readiness` moves to `127.0.0.1`. The three listeners of Platform stay as Platform ships them | Nothing needs 9474 on a bridge any more. The setting of Platform is documented for Tailscale too, and changing it would change a run without the stack |
| One scrape job for each service, made from `services.json` without the services that wait | `RatatoskrUnacknowledgedTombstones` groups by `job`, so a shared job could not name the service |
| Readiness also asks NATS, nginx, `cloudflared` and, when rendering is on, the browser worker | Edge keeps its last bus values when NATS is down. Without the tunnel every service is ready and nothing is reachable |
| A drop-in with `ExecStartPost` records each success of the dump and of the two copies, and the alert is on its age | It finds a failed run and a timer that never ran. The copy of the dump leaves no other lasting trace. The units of Platform stay byte-identical |
| Alerts: service not ready, volume almost full, backup overdue, the six bus rules of Platform unchanged, readiness unknown, a service without metrics | Each asks for an action. Temperature, throttling and memory stay out: their effect is a service that is not ready, and no measurement on the host supports a threshold |
| Alertmanager groups by alert name, repeats once a day, sends plain text and reads the token from a file. Its state is on the NVMe disk | One cause gives one message. Without a `parse_mode` Telegram cannot refuse a text for its markup |
| Retention of 30 days, limits of memory and disk on each container, data in memory for some minutes before a write | The SD card gets no data, and the NVMe disk few writes |
| The stack is an optional part, like the bucket: it is there when the vault file has its value | A run without it stays as it is today |

## Steps

1. The rules with unit tests of `vmalert-tool`, and the readiness program with `host_monitoring.rs`.
2. The role: user, directories, configuration, compose file, drop-ins.
3. Molecule: a stopped service, its return and an old dump each give exactly one message at the stand-in of the Bot API, an
   outage of the Bot API loses none, a second run changes nothing, and no log or command line has the token.
4. Measure memory and writes with the real number of series.
5. ADR-0016, the spec, `DEPLOYMENT_TARGET.md`, `FIRST_DEPLOYMENT.md` with one test alert, the README, `QUALITY_GATES.md`.

## Check

The full gate of `DEVELOPMENT.md` and the job `molecule` pass. The owner sends the test alert on the host.

## What stays open

- The restore drill runs on another machine, so nothing on this host can see that it failed.
- Nothing on the host can report that the host, VictoriaMetrics, vmalert or Alertmanager is down. Only a watchdog outside can.
- Two questions for the owner: which bot sends the alerts, and which watchdog reports that the host is down.
