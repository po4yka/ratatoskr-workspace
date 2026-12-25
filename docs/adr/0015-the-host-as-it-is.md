# ADR-0015: The playbook fits the host as it is

> Status: Accepted  
> Date: 2026-12-25

## Context

The documents described a host of August 2026: Debian 12, a PostgreSQL that several tenants shared, a disk at
`/mnt/nvme`, a second disk with Borg, a tunnel with a local file, a firewall and a monitoring stack. The owner
read the host on 2026-12-25. It has Debian 13, one NVMe disk at `/srv` that Docker and other services use, a
tunnel that takes its routes from the Cloudflare dashboard, and none of the rest. It also has an installation
of Ratatoskr of 27 September 2026 with an empty database, which this repository did not make.

## Decision drivers

- The databases must not write to the SD card that holds the root filesystem.
- A run must not mix with an installation that it does not know.
- A copy of the database has to leave the machine.
- The units of eight repositories name `/mnt/nvme`.

## Considered options

1. **PostgreSQL:** the container of the installation that is there, or one that the playbook makes.
2. **Storage:** another path in every unit, the whole disk at `/mnt/nvme`, or one directory of it by a bind mount.
3. **Tunnel:** a file on the host, the API of Cloudflare with a token of the owner, or the dashboard by hand.
4. **Copy of the database:** Borg on a second disk and S3, or S3 alone.

## Decision

- **The playbook makes the PostgreSQL container** from a pinned image. No other tenant is left, and the version,
  the extension, the number of connections and the checksums are then in this repository. The name
  `shared-postgres` and its path stay, because the dump of Platform and the runbooks use them.
- **One directory of the disk appears at `/mnt/nvme`** by a bind mount that the owner makes once. The whole disk there
  would show the directory of September as `/mnt/nvme/ratatoskr`.
- **The owner adds the routes of the tunnel by hand,** as the owner chose. There are two, and they change rarely. A token
  that changes the tunnel could also take away the route to SSH.
- **S3 alone, encrypted with age,** as the owner chose. A second disk in the same machine would not survive its loss.
- **The installation of September is set aside by hand,** and nothing of it is deleted. A run refuses the host before.

## Consequences

- The playbook cannot see a route that is missing or wrong. It prints them, and the smoke test finds the rest.
- An upgrade of the image of PostgreSQL is a change of this repository. Another major version needs a dump and a restore.
- The other services of the owner share the disk with Ratatoskr, so its free space is not for Ratatoskr alone.
- The host has no firewall, so each unit or its bind address has to close a listener. A test checks it.
- Until the monitoring stack comes, a failed backup or a full disk tells nobody.

## Security and privacy

The bucket gets only ciphertext, and the private key never comes to the host. A compromised host has the keys that write
to the bucket, and it could replace a copy, or delete one where a key that writes also deletes. A lock of the bucket for
80 days prevents both. The owner sets it at the provider, and nothing on the host can see whether it is there.

## Compatibility and migration

Nothing runs on the host from this repository yet, so there is no data to move.

## Validation

Molecule converges a Debian 13 container, with the cluster, the refusals and the backup up to the bucket. The restore
commands of `docs/FIRST_DEPLOYMENT.md` ran against a dump of the pinned schema of Platform. The mount, the tunnel and a
real bucket are proven only on the host.

## Follow-up

- The monitoring stack with alerts to Telegram, right after the first run.
