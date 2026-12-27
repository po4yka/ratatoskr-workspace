# ADR-0016: The monitoring stack runs on the host and writes to Telegram

> Status: Accepted  
> Date: 2026-12-27

## Context

The host has no monitoring stack (ADR-0015). A service that is not ready, a full disk or a failed copy of the
database told nobody. The playbook could edit the files of a stack that something else had made, and the host never
had one. The owner wants one message in Telegram when something breaks, another one when it works again, and no dashboard.

## Decision drivers

- One person runs one Raspberry Pi. A message that asks for nothing is soon read by nobody.
- Almost every operator listener is on the loopback of the host.
- A token must not be in a process list, a compose file or a log.
- The disk is shared, and the root filesystem is an SD card.
- A run without the stack stays as it was.

## Considered options

1. **Where:** on the host, on a second machine, or at a provider that gets the metrics.
2. **What:** VictoriaMetrics with vmalert and Alertmanager, Prometheus with Alertmanager, or a script with a timer that calls
   the Bot API.
3. **How the containers reach the services:** the network of the host, or a bridge with each operator listener on `0.0.0.0`.
4. **How a backup says that it worked:** its result in systemd, the age of its files, or a drop-in that records a success.

## Decision

- **On the host, in containers that the playbook makes** from images pinned by digest. A second machine would see that the
  host is down, and there is none. Cloudflare sees it at the tunnel, and its notification takes that part, as the owner chose.
  A service that waits for regular calls would also see a dead stack. The owner decided against one.
- **VictoriaMetrics, vmalert and Alertmanager.** Platform ships its bus rules in the Prometheus format, and a script would have to
  make grouping, repetition and the state after a restart again. VictoriaMetrics has limits for its memory and its series.
- **The network of the host, with listeners on loopback only.** A bridge would open every other operator listener too. The price: these three
  containers can reach every loopback listener, also NATS and PostgreSQL, which both ask for a credential.
- **A drop-in with `ExecStartPost`** touches a file after each success. systemd forgets a result at a reboot, and the copy of
  the dump leaves nothing on the disk. The units of Platform stay byte-identical.
- **The token of the bot in the vault file is the switch.** `ratatoskr_monitoring: false` leaves the stack out in spite of it.
- **The public address of the web client is asked from the host,** instead of the local listener of `cloudflared`, which belongs to
  the owner and can be on one of several ports. The public address also finds a wrong route. Both report an outage of the line.
- **A second bot sends only the alerts,** as the owner chose.
- **The editing of a foreign stack goes away,** with its firewall rules and its bridge.

## Consequences

- The stack goes down with the host. Then only the notification of Cloudflare comes, if the owner has set it.
- **A dead VictoriaMetrics, vmalert or Alertmanager on a living host is silent.** Docker starts a program again that ended, and that
  is the only protection. One that hangs shows as `unhealthy` in `docker ps`, and nobody gets a message. The test alert is the way to look.
- The upgrade of an image is a change of this repository.
- There is no dashboard. `http://127.0.0.1:8428/vmui` answers questions through an SSH tunnel.
- When the token leaves the vault file, a run does not remove a stack that is there. The commands are in
  `docs/FIRST_DEPLOYMENT.md`.

## Security and privacy

The three listeners have no password, and every program on the host can read them and silence an alert. They hold names and
numbers of services, no content and no secret. The containers run as a user of their own, without capabilities, on a
read-only filesystem, and only Alertmanager sees the token. Telegram gets the name of a service, a volume or a backup and a
command. `ratatoskr-readiness` calls the public address through the internet, so its unit
has no filter of addresses. It listens on loopback only.

## Compatibility and migration

A run without the token is unchanged, except that it no longer looks for a stack in the home directory of the owner. No stack
of that kind exists on the host.

## Validation

`vmalert-tool` tests the rules, and `host_monitoring.rs` the readiness program. Molecule stops a service, makes a dump old and
takes Telegram away, and counts the messages. It also kills each of the three programs, and they come back. The delivery by the
real Telegram, the memory with pages of 16 KiB and the notification of Cloudflare are proven only on the host.

## Follow-up

- The restore drill runs on another machine, so nothing here can see that it failed.
