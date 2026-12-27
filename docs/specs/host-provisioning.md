# Host provisioning

How `deploy/ansible/` brings the single Ratatoskr host from a clean install to a running deployment from pinned,
verified sources, in which order, and when it must refuse to run. The operator runs it, and every service
repository that ships deploy files takes part.

## Pinned files

- Each service is installed from the files that its own repository ships at the commit that `workspace.lock` pins:
  the systemd unit, the config example, `deploy/postgres/role.sql` and the release artifact of that commit
  ([release-artifacts](release-artifacts.md)).
- The files are installed unchanged. Only a config file gets host-specific values. Every installed
  `/etc/systemd/system/ratatoskr-*.service` is byte-identical to its pinned source.
- The workspace holds no copy of any of these files. A `.service`, `.target` or `role.sql` file under
  `deploy/ansible/`, or a file with the content of a pinned child deploy file, fails the check. The one exception is
  `ratatoskr-readiness.service` of the role `monitoring`, which starts a program of this workspace. No pinned repository
  ships a deploy file with that name.

## The inventory matches the pinned units

- Every service in `ratatoskr_services` has a unit in its pinned repository, and every `ratatoskr-*.service` that a
  pinned repository ships is in the inventory.
- A template unit (`ratatoskr-*@.service`) is listed in `ratatoskr_template_units`, never in `ratatoskr_services`,
  and the other way round. Each listed template unit ships at its pin. Its `manager` is a user of
  `ratatoskr_users` in `host.yml`.
- Each enrolled service unit has `PartOf=ratatoskr.target` and `WantedBy=ratatoskr.target`.
- A unit that a timer starts is listed in `ratatoskr_timer_units` with its timer, its binary and the enrolled service whose
  user and configuration it uses. It is a oneshot unit without `PartOf=` and `WantedBy=`, because every boot would start
  it otherwise. Provisioning installs the binary, the unit and the timer and starts none of them. The operator enables the
  timer.
- Every account and every path that an installed unit needs to start is one that the playbook creates: `User=`,
  `Group=`, `SupplementaryGroups=`, and each `ReadWritePaths=` or `ReadOnlyPaths=` without a leading `-`. systemd
  ends a unit that misses one before its program runs. The paths of an instance (`%i`) are made by its manager.
- A file below `/etc/ratatoskr` that a command before the start of a unit reads is in `files` of its service. It is
  installed unchanged, and a new content restarts the service.
- The playbook gives each nkey seed to root and to one group, and a service whose config example names a seed has
  that group.
- A failure names the repository or service, the unit, and the missing line, account, path or manager.

Tests: `harness/crates/workspace-core/tests/deploy_inventory.rs`.

## The host before the first change

The first tasks on the host change nothing. A run ends before its first change, and names each problem, when:

- `/mnt/nvme` is on an SD card (`/dev/mmcblk*`). That is also so when nothing is mounted there and the root filesystem
  is on the card: provisioning would create plain directories, and the databases would write to the boot device.
- The host has a part of an installation that this playbook did not make. That is a container with the name or the port of
  PostgreSQL or of the bus while the compose file of the playbook is missing, a cluster in the data directory without
  that file, or a unit `ratatoskr-*.service` that no pinned repository ships. Edge applies its schema only when it finds
  none, so the database of another installation would stay.
- `/etc/resolv.conf` has no name server with an IPv4 address. The extractor and the browser worker have no IPv6 sockets.
- A program other than the browser worker and `containerd` listens on `127.0.0.1` at a port from 32768 to 60999. The
  kernel rules of the worker leave these ports open to it, because Chromium gets its own there.
- The database has another schema than the pinned commits make, for a service that already has its schema there. There
  are no migrations, and no service alters a table that exists. Some services would start on the old tables and fail at
  their first query. The run applies each pinned `schema.sql` to an empty scratch database, compares the two with
  `pg_dump`, and drops the scratch database. So a changed column, constraint, index or function counts, and a
  changed comment does not. The message names the repository and the first lines that differ.
- The cluster has its data and PostgreSQL does not answer, so that the schemas cannot be compared.

`containerd` is allowed by the name of its process. Its CRI plugin runs a streaming server for Kubernetes on `127.0.0.1`, and
the kernel gives it another port at each start (`stream_server_address` and `stream_server_port` in containerd's
[docs/cri/config.md](https://github.com/containerd/containerd/blob/v2.2.0/docs/cri/config.md)). The server has the paths `exec`,
`attach` and `portforward`, and each needs a random token that works once and for one minute. Without a valid one it answers 404
([server.go](https://github.com/containerd/containerd/blob/v2.2.0/internal/cri/streamingserver/server.go),
[request_cache.go](https://github.com/containerd/containerd/blob/v2.2.0/internal/cri/streamingserver/request_cache.go)). Only a client
of containerd's socket, which belongs to root, gets a token, and without Kubernetes nobody asks. The package `containerd.io` of Docker turns
the plugin off, so not every host has this listener. The playbook never changes or restarts `containerd`.

## The cluster

- Provisioning makes the container `shared-postgres`: PostgreSQL 17 with pgvector, from an image that is pinned by its
  digest, with 200 connections and checksums of the pages. It listens on `127.0.0.1:5432` of the host only.
- Every role, the superuser included, has its own password, which is generated on the host. A connection from the host
  with a wrong password is refused.

Tests: `host_before`, `schema_change` and `cluster` in `deploy/ansible/molecule/default/verify.yml`.

## Order

1. Platform's `01-database-and-roles.sql`.
2. Edge starts, and its readiness endpoint answers 200. Edge creates the schemas.
3. Platform's `02-grants.sql`. No service other than Edge starts before it has run.
4. For each other service, its `role.sql`, and then its first start.

When a `role.sql` exits non-zero, provisioning stops before that service starts and reports the repository and the
file. It never edits or retries the file.

The browser worker starts after Edge, which makes its queue, and before the extractor. It has no listener. It is ready
when it waits for work on the bus, which it does only after Chromium has started.

The web client comes after the services: its page reads the API of Edge
([web-client-hosting](web-client-hosting.md)).

## Rendered pages

- The browser worker is installed and runs on every host. The extractor asks it for pages only when
  `ratatoskr_render_pages` is true. It is false by default.
- While it is false, a worker that does not get ready does not end the run. The run goes on and names it at its end.
  While it is true, the run ends there with an error.
- `nftables.service` of Debian stays disabled and stopped: its start removes every rule of the host, those of Docker too.
  The unit of the worker loads only its own table.

Tests: `browser_worker` in `deploy/ansible/molecule/default/verify.yml`.

## Feeds and questions

- The extractor and Edge get one secret for the feed reader, which the host makes. All feeds of a user together begin at most 20
  captures on a day.
- Knowledge takes questions. No time is set after which one is deleted, so only the user deletes them.

Tests: `feed_reader` and `capabilities` in `deploy/ansible/molecule/default/verify.yml`, and
`harness/crates/workspace-core/tests/shared_secrets.rs`.

## Services that wait for the owner

Two things exist only after the owner acted: the owner's user, which Edge makes at the first message to the bot, and
the Telegram session, which the worker of channel-digests makes in its sign-in command.

- An entry of `ratatoskr_services` names what it waits for in `waits_for`, as a value or as a file of the host.
- While one of them is missing, the service is installed, and neither started nor enabled. Its configuration is not
  written when it would need the missing value. All other services start.
- The run ends with success and names each service that waits and what it waits for. The next run that finds them all
  starts the service.
- Every run reads the user of the owner from Platform's database, by the Telegram user id of the vault file. A user that
  is not active counts as missing.
- The archive account of the owner at Claude is the UUIDv5 of that user, made by `to_uuid` of Ansible, and at ChatGPT
  it is `chatgpt-` and the UUID of that user. These rules never change, because the archives that are already imported
  belong to those accounts.

## Running it again

A second run against a converged host changes nothing: zero changed tasks, and every service keeps its start time.
It never generates an existing password, seed or key again, and it restarts a service only when its
binary, unit or config changed.

## Secrets

- Database passwords, nkey seeds, the Telegram assertion key, the secrets that two services share, the signing seed of
  Vault, and the keys that encrypt the stored tokens of GitHub, X and Threads and the Obsidian passwords of notes are
  generated on the host and never leave it.
- Only root reads a secret whose value the playbook copies into a configuration.
- Operator secrets come from an encrypted file outside the repository.
- The same file holds the other operator values: the owner's Telegram user id, the web hostname, and the models and
  token prices of Knowledge for analysis and embeddings. None has a default. While one is missing or not valid, a run
  exits non-zero before its first change and names it.
- Five parts are optional: channel digests (the API id and hash of Telegram), the S3 bucket for the encrypted copy of the
  database with the public age key, the S3 bucket for the second copy of the snapshots of Vault, the Threads app that reads the owner's own posts, and the X app that reads the owner's bookmarks
  and the posts of sent links. The file has all values of such a part or none, for X also its prices and daily limits. A
  run that finds only some of them exits non-zero before its first change.
- A setting without a value is left out of the configuration, so the service sees no part of an unused feature.
- No secret value appears in the repository, the inventory, a command line, the process list or the output, also
  not with verbose output.
- A plain secret or an unencrypted vault file under `deploy/ansible/` fails the pre-commit credential check and
  `deploy_inventory.rs`.

## The freeze

- While `docs/DEPLOYMENT_TARGET.md` in the controller's checkout says that the host is frozen, a run against the
  production inventory exits non-zero before its first change. The message names the freeze and the document.
- Only a target that its inventory marks as a test target, such as the Molecule container, is exempt.

## The backup

- Every run installs the nightly dump of the database, from the files of the pinned Platform, and starts its timer.
- When the vault file has the bucket, the public age key and the two keys of the bucket, a run also installs `age` and the
  AWS CLI, writes `/etc/ratatoskr/offhost-backup.env` for root alone, and starts the timers of the two encrypted copies: of
  the dump, and of the files of eight services.
- A private age key in the place of the public one is refused before the first change.

Tests: `database_backup`, `files_backup` and `operator_values` in `deploy/ansible/molecule/default/verify.yml`.

## The network

- No listener of a service is open to the network of the host, which has no firewall. A service listens on loopback, or
  its unit refuses every address that it does not name.
- The playbook does not touch the tunnel. It prints the two routes that the owner adds in the Cloudflare dashboard.

Tests: `no_listener_is_open_to_the_network_of_the_host` in `harness/crates/workspace-core/tests/deploy_inventory.rs`.

## What a reflash resets

From a clean Debian 13 arm64 install, provisioning recreates every host fact that `docs/DEPLOYMENT_TARGET.md` lists
as reset by a reflash and that Ratatoskr needs: the service users and groups, the NVMe directories and their modes,
the groups that read the blobs of another service, Git and the CA certificates that Vault uses, the log location, and
`ratatoskr.target`. The target ends enabled and active, so `systemctl stop ratatoskr.target` stops every enrolled service.

## Monitoring

With `alerts_bot_token` in the vault file, provisioning installs `ratatoskr-readiness`, VictoriaMetrics, vmalert and
Alertmanager, and the owner gets a message in Telegram when something breaks, and another one when it works again.
Without the token, or with `ratatoskr_monitoring: false`, nothing is installed and nothing is reported.

- One scrape of `ratatoskr-readiness` names every service that the run started, with 1 when its readiness check answers
  200 and 0 otherwise. A service that waits for the owner is not named, so it raises no alert. A service that does not
  answer costs the scrape at most three seconds, also when several of them hang.
- The same scrape has the bus, the web client, its public address `https://<hostname>/v1/status` and, while pages are rendered,
  the browser worker. The public address is asked through the internet, so it covers the route, the tunnel and nginx. It has the size
  and the free space of `/`, `/mnt/nvme` and `/var/log`, and the time of the last success of each backup that runs.
- VictoriaMetrics reads the metrics of every started service that has them. `channel-digests-api` has none.
- Every listener is on `127.0.0.1`, and every image is pinned by its digest.

| Alert | When |
|---|---|
| `RatatoskrServiceNotReady` | A service or one of the others of the scrape was not ready for 10 minutes |
| `RatatoskrReadinessUnknown` | `ratatoskr-readiness` gave no answer for 10 minutes |
| `RatatoskrVolumeAlmostFull` | A volume had less than a tenth of its space left for 15 minutes |
| `RatatoskrBackupOverdue` | The dump or its copy did not succeed for 26 hours, or the copy of the files for 50, and one hour more |
| `RatatoskrMetricsMissing` | A service that is ready gave no metrics for 30 minutes |
| The six alerts of Platform | [Bus observability](fleet-bus-observability.md) |

- One cause is one message. While Knowledge, the bus or Edge is not ready, the lag and the backlog of the consumers of
  Knowledge are silent. While `ratatoskr-readiness` gives no answer, the alerts about services, volumes and backups are
  silent, and for one hour none of them is over only because nobody looks. A service that is not ready raises no alert about its metrics.
- Every text is in `files/messages.tmpl` of the role, except those of the six alerts of Platform, which come from its rule file.
- A message has what is wrong and the first command to run. It has names of services, volumes and units, and never
  content of the owner.
- Alerts with one name are one message, which comes one minute after the first of them. It is repeated once a day while it
  lasts. More than three at once give one common instruction.
- While Telegram takes no message, Alertmanager tries again until it does. A restart of the containers loses no alert that
  still burns and repeats none. When Alertmanager restarts and the cause ends before vmalert has told it again, for example during a
  reboot, the message that it is over does not come. After a loss of power, a message of the last five minutes can come twice.
- After an outage of the line of more than ten minutes, the message about the public address comes with the line, and then the
  one that it is over.
- A reboot or a run of the playbook gives no message when everything is ready within ten minutes.
- Docker starts each of the three programs again when it ends. One that hangs is only marked as unhealthy, and nobody is told.
- A successful run of a backup unit touches its file in `/var/lib/ratatoskr-monitoring`. A run that fails does not, and a
  backup is never stopped by that file. The first run that watches a backup counts as a success, and a later run does not. Without a
  bucket only the dump is watched.
- The token is in a file that only root and the user of the containers read. No command line, container, log, output of a run or
  copy in the bucket has it.
- The rules leave out the temperature, the throttling and the memory of the host. Their effect is a service that is not
  ready, and no measurement on the host gives a threshold.

Tests: `harness/crates/workspace-core/tests/host_monitoring.rs`, `deploy/ansible/roles/monitoring/tests/run.sh` with the unit tests of
the rules and the messages, and the cases `monitoring_stack` of Molecule.

## Template units

- Each unit of `ratatoskr_template_units` is installed byte-identical to its pinned file, and systemd is
  reloaded. Provisioning never starts or enables one.
- One polkit rule lets the listed manager start and stop an instance whose name is a lowercase UUID, and nothing
  else. Another instance name, an unlisted unit, a unit-file change and another user are refused. Today the
  manager of every template unit is `ratatoskr-notes`.

## The Obsidian client `ob`

- `obsidian-headless` and its dependencies are installed from a committed lockfile with a sha512 integrity for each
  package, into `/opt/ratatoskr-ob`, with no lifecycle script. Only root writes that prefix: no file of it belongs
  to another user or is writable by group or other.
- The native module of `better-sqlite3` is the release prebuilt for the Node.js ABI and the host architecture,
  checked against its recorded sha256 before use. npm keeps no prebuilt download in its cache. With no recorded
  prebuilt for the host, provisioning stops before it downloads a native module.
- `/usr/bin/ob` links to the `cli.js` of that prefix.

Tests: the cases of `deploy/ansible/molecule/default/verify.yml`, which run against a PostgreSQL 17 stand-in.
