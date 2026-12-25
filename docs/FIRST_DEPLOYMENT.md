# The first deployment

> Status: Proposed. Nobody has run it on the host yet.  
> Owner: `ratatoskr-workspace`

How the owner brings the main path to the host for the first time: Platform, Extractor, Knowledge, Telegram, Notes,
Sites and the web client. `deploy/ansible/` does the work ([README](../deploy/ansible/README.md),
[host-provisioning](specs/host-provisioning.md)). This page has what the playbook does not do: the look before it, the
backup, the bot, the smoke test and the way back.

Every command runs on the machine of the owner, or on the host where the text says so. No session in the cloud reaches
the host.

## 1. What the owner decides and prepares

- **The commit.** The owner approves one commit of this repository. `git submodule status` prints the commit of each
  service that it brings.
- **The freeze.** The approval is a commit that takes the freeze out of `docs/DEPLOYMENT_TARGET.md`. The playbook
  refuses the host before that.
- **Two hostnames.** One is for the web client, and passkeys belong to it for ever. The other is for the bot, because
  the playbook allows no second rule for the first one.
- **The vault file** with the bot token, the keys, the models and the real prices. The README of the playbook has its
  shape in the section Secrets.
- **The tools:** Python 3.11 or later, `ansible-core`, `oras`, and `gh` with a login.

## 2. Look at the host

On the host. Nothing here changes it.

```bash
systemctl list-units 'ratatoskr*' --all --no-pager; sudo docker ps --format '{{.Names}}  {{.Image}}  {{.Status}}'
```

```bash
sudo ss -ltnp; df -h / /mnt/nvme /mnt/backup; free -m; sudo cat /etc/cloudflared/config.yml
```

- The ports of the table in `DEPLOYMENT_TARGET.md` are free, or a Ratatoskr service of August 2026 holds them.
- The file of the tunnel ends with `- service: http_status:404`, and no rule names the port 8183 or 8184 or the
  hostname of the web client.
- When something differs, correct the document or the host first.

## 3. Backup

On the host. The first archive holds secrets, so only root can read it.

```bash
sudo sh -c 'umask 077; tar -C / -czf /mnt/nvme/backups/before-ratatoskr-etc.tar.gz etc'
```

```bash
sudo sh -c 'umask 077; docker exec shared-postgres pg_dumpall -U postgres | gzip > /mnt/nvme/backups/before-ratatoskr.sql.gz'
```

Then run the `borgmatic` command of the crontab of root once, and see that it ends without an error.

## 4. The cluster

On the host:

```bash
sudo docker exec shared-postgres psql -U postgres -XAtc "select current_setting('server_version_num')::int / 10000, exists (select from pg_available_extensions where name = 'vector'), exists (select from pg_database where datname = 'ratatoskr')"
```

The playbook needs `17|t|f`. It asks the same before its first change, and it refuses any other answer.

**The second value is `f`: the image has no pgvector.** Knowledge needs it. Of the tags of `imresamu/postgis`, only
those with `bundle0` have it. Add the package to the image that the host already runs, so that the libraries stay the same:

```bash
printf 'FROM %s\nRUN apt-get update && apt-get install -y --no-install-recommends postgresql-17-pgvector && rm -rf /var/lib/apt/lists/*\n' "$(sudo docker inspect -f '{{.Config.Image}}' shared-postgres)" | sudo docker build -t shared-postgres-pgvector -
```

Write `image: shared-postgres-pgvector` in the compose file of `shared-postgres` and start the container again. The data
directory stays. The package can bring a newer minor version of PostgreSQL 17, which needs no dump.

**The third value is `t`: a database of August 2026 is there.** Edge applies its schema only when it finds none, so the
old schema would stay. Set the database and the store of the bus aside. The store holds commands for operations that the
new database does not know.

```bash
sudo systemctl disable --now ratatoskr-edge ratatoskr-ingest ratatoskr-scheduler
```

```bash
sudo docker exec shared-postgres psql -U postgres -Xc 'alter database ratatoskr rename to ratatoskr_2026_08'
```

```bash
sudo docker stop ratatoskr-nats && sudo docker rm ratatoskr-nats && sudo mv /mnt/nvme/ratatoskr/nats /mnt/nvme/ratatoskr/nats-2026-08
```

## 5. Run the playbook

In a clean checkout of the approved commit:

```bash
git submodule update --init --recursive && ./ws lock check
```

```bash
cd deploy/ansible && RATATOSKR_HOST=<host> ansible-playbook site.yml --ask-vault-pass --ask-become-pass
```

- Preflight pulls and verifies every artifact before the first change on the host.
- A run that stops can start again. It does only what is missing.
- Run it a second time. It must end with `changed=0`.

The DNS record of the web client is one command. `<tunnel>` is the name of the tunnel:

```bash
cloudflared tunnel route dns <tunnel> <hostname of the web client>
```

## 6. Connect the bot

The playbook leaves the bot to the owner. Put this rule into `/etc/cloudflared/config.yml` on the host, as the first
one of `ingress:` and outside the blocks of the playbook:

```yaml
  - hostname: <hostname of the bot>
    path: ^/webhook$
    service: http://127.0.0.1:8182
```

The second line must name the port 8182:

```bash
sudo cloudflared tunnel --config /etc/cloudflared/config.yml ingress validate && sudo cloudflared tunnel --config /etc/cloudflared/config.yml ingress rule https://<hostname of the bot>/webhook
```

```bash
sudo systemctl restart cloudflared && cloudflared tunnel route dns <tunnel> <hostname of the bot>
```

Register the webhook, on the host. The token and the secret go through standard input, so the process list does not show
them. The list of update types is there because Telegram otherwise keeps the one of an earlier registration.

```bash
sudo sh -c 'printf "url = https://api.telegram.org/bot%s/setWebhook\ndata-urlencode = secret_token=%s\n" "$(cat /etc/ratatoskr/secrets/telegram-bot-token)" "$(cat /etc/ratatoskr/secrets/telegram-webhook)"' | curl -sS --config - --data-urlencode 'url=https://<hostname of the bot>/webhook' --data-urlencode 'allowed_updates=["message","edited_message","callback_query"]'
```

A program that still reads this bot with `getUpdates` stops getting messages now.

## 7. Smoke test

| # | Do | Expect |
|---|---|---|
| 1 | `systemctl is-active ratatoskr-edge ratatoskr-ingest ratatoskr-scheduler ratatoskr-extractor ratatoskr-telegram-webhook ratatoskr-telegram-dispatcher ratatoskr-knowledge ratatoskr-notes ratatoskr-sites ratatoskr-sites-gateway nginx` on the host | `active`, eleven times |
| 2 | Open `https://<hostname of the web client>/v1/status` | `degraded`, because Edge has routes to services that are not deployed yet. API, storage and command delivery are operational |
| 3 | Send a link to an article to the bot | A summary comes back |
| 4 | Send `/login` to the bot and sign in to the web client with the code | The library has the same summary |
| 5 | Register a passkey, sign out, and sign in with it | The library again |
| 6 | Compare the call on the activity page of OpenRouter with the vault file | The model is the configured one, and the prices are not above the configured ones |
| 7 | Connect an Obsidian vault made for this test, with writes off | Its notes appear. No run has used a real Obsidian Sync account before this one |
| 8 | Send another link, and `sudo reboot` the host at once | Every service is active again, and the operation ends without help, as done or as failed |

The bot is silent when its rule or the registration is wrong. This says why, on the host:

```bash
sudo sh -c 'printf "url = https://api.telegram.org/bot%s/getWebhookInfo\n" "$(cat /etc/ratatoskr/secrets/telegram-bot-token)"' | curl -sS --config -
```

## 8. After the smoke test

- Install the dump and the off-host copy of Platform: `repos/platform/deploy/backup/README.md`.
- Keep a copy of `/etc/ratatoskr/notes-secrets.key` outside the host. No backup holds it. Without it each Obsidian vault
  has to be connected again.
- Write into `docs/DEPLOYMENT_TARGET.md` what the look of section 2 found to be different, with the date.

## 9. The way back

There is no earlier version to return to, so the way back is to stop everything. Nothing that existed before is lost.

1. Take the webhook away, on the host:

   ```bash
   sudo sh -c 'printf "url = https://api.telegram.org/bot%s/deleteWebhook\n" "$(cat /etc/ratatoskr/secrets/telegram-bot-token)"' | curl -sS --config -
   ```

2. Stop the services. PostgreSQL and NATS stay up, and nothing starts at the next boot:

   ```bash
   sudo systemctl disable --now ratatoskr.target nginx && sudo systemctl stop 'ratatoskr-notes-sync-*@*.service'
   ```

3. Take the rules out of `/etc/cloudflared/config.yml`, or put back the file of the archive from section 3. Then restart
   `cloudflared`.

To try again, correct the cause and start at section 5.

## 10. A later deployment

Check out the new approved commit and do section 5. To go back, check out the earlier commit and run the playbook.

Both ways hold only while no schema changed between the two commits. There are no migrations
(`AGENTS.md`, Development status), so after a change of a `schema.sql` the database has to be made new. Accounts,
passkeys, analyses and vault connections are then gone. Disconnect each Obsidian vault in the web client first, because this also
removes its local copy and its token. Then, on the host:

```bash
sudo systemctl stop ratatoskr.target && sudo docker exec shared-postgres psql -U postgres -Xc 'alter database ratatoskr rename to ratatoskr_before'
```

```bash
sudo docker stop ratatoskr-nats && sudo docker rm ratatoskr-nats && sudo mv /mnt/nvme/ratatoskr/nats /mnt/nvme/ratatoskr/nats-before
```

```bash
sudo sh -c 'rm /var/lib/ratatoskr-deploy/sql/*.sha256'
```

The last command makes the playbook run every SQL file again. Nothing removes the files under
`/mnt/nvme/ratatoskr/blobs`; they only stay behind. Drop `ratatoskr_before` and `nats-before` when the new
deployment works.
