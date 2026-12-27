# The first deployment

> Status: Proposed. Nobody has run it on the host yet.  
> Owner: `ratatoskr-workspace`

How the owner brings Ratatoskr to the host for the first time: Platform, Extractor, Knowledge, Telegram, Notes, Sites, the
web client, and the integrations GitHub, Vault, X, Instagram, Threads, ChatGPT, Claude and channel digests.
`deploy/ansible/` does the work ([README](../deploy/ansible/README.md),
[host-provisioning](specs/host-provisioning.md)). This page has what the playbook does not do: the copy of the
installation of September 2026 and its place aside, the disk, the tunnel, the bot, the accounts, the smoke test and the
way back.

Every command runs on the machine of the owner, or on the host where the text says so. No session in the cloud reaches
the host.

## 1. What the owner decides and prepares

- **The commit.** The owner approves one commit of this repository. `git submodule status` prints the commit of each
  service that it brings.
- **The freeze.** The approval is a commit that takes the freeze out of `docs/DEPLOYMENT_TARGET.md`. The playbook
  refuses the host before that.
- **Two hostnames** below a domain at Cloudflare. One is for the web client, and passkeys belong to it for ever. The other
  is for the bot.
- **The vault file** with the bot token, the keys, the models and the real prices. The README of the playbook has its
  shape in the section Secrets.
- **The optional parts** of the same file: the encrypted copies of the database and of the files, channel digests, the S3 copy of Vault, the
  own posts at Threads, and the paid reads at X. Each can come with a later run. Without the X part, a link to a post of X
  is saved without its text. The alerts of section 15 are one more such part.
- **The bucket for the database and the files**, private and apart from the one of Vault, with keys that read and write only
  there. It holds about three copies of each file, because a file goes again after 30 days. Give it a rule that deletes an object below `ratatoskr-platform/` after 90 days. Cloudflare R2 has no key that writes and cannot
  delete, so add a [bucket lock](https://developers.cloudflare.com/r2/buckets/bucket-locks/) of 80 days for the same prefix:
  a key that was stolen from the host then cannot delete or replace a copy.
- **The age key.** On the own computer, `age-keygen -o ratatoskr-backup.agekey` makes the file and prints the public key.
  The public key goes into the vault file. The file never goes to the host, and it needs a second place: without it no copy
  can be read.
- **The exports.** Meta, Anthropic and OpenAI prepare an export for hours or days, so ask for them now. At Meta, set the
  language of the Instagram and Threads account to English first, and choose "Saved" and the format JSON: the services
  know the labels of the English export.
- **The tools:** Python 3.11 or later, `ansible-core` in the version that `.github/workflows/ci.yml` installs, `oras`, and `gh`
  with a login. `ssh <host>` from the same computer must work without a question. Section 10 also needs Docker, `age` and
  the AWS CLI.

## 2. Look at the host

On the host. Nothing here changes it. The owner looked at it on 2026-12-25 and 2026-12-26, and this page is written for what was there:
Debian 13, the NVMe disk at `/srv`, and an installation of Ratatoskr of 27 September 2026.

```bash
systemctl list-units 'ratatoskr*' --all --no-pager; sudo docker ps -a --format '{{.Names}}  {{.Image}}  {{.Status}}'
```

```bash
sudo ss -ltnp; findmnt /srv; df -h / /srv; free -m
```

- `/srv` is on `/dev/nvme0n1p1`.
- Nothing but `containerd` listens on `127.0.0.1` or on every address at a port from 32768 to 60999. The browser worker may reach these,
  so the playbook refuses the host for every other program. It lets `containerd` be (`specs/host-provisioning.md`), so do not change or restart it. `cat /etc/resolv.conf` shows a name server with an IPv4 address.
- The ports of the table in `DEPLOYMENT_TARGET.md` are free, or a service of September holds them.
- When something differs, correct the document or the host first.

The host also has a copy job of the owner, `raspi-backup.timer`, which does not belong to Ratatoskr. This shows what it copies:

```bash
systemctl cat raspi-backup.service raspi-backup.timer --no-pager; sudo cat /usr/local/sbin/raspi-backup
```

It dumps the database of the container `ratatoskr-postgres`, then copies the data of another service, and stops at the first
error. It does not read the directories of Ratatoskr below `/srv`. Section 4 gives that container another name, so the job
changes first.

## 3. Copy the installation of September

On the host. Its database has no rows and its bus never had a message, so this is only for the way back. The directory
holds secrets, so only root can read it.

```bash
sudo mkdir -m 0700 /srv/ratatoskr-2026-09 && sudo sh -c 'umask 077; tar -C / -czf /srv/ratatoskr-2026-09/etc.tar.gz etc'
```

```bash
sudo sh -c 'umask 077; docker exec ratatoskr-postgres pg_dumpall -U postgres | gzip > /srv/ratatoskr-2026-09/cluster.sql.gz' && sudo zcat /srv/ratatoskr-2026-09/cluster.sql.gz | tail -3
```

The last lines must say `PostgreSQL database cluster dump complete`.

## 4. Set it aside, and make the place of the data

On the host. Nothing is deleted: the units, the programs, the configuration and the data move into one directory, and the
two containers stay, stopped and with other names. The playbook refuses a host where one of them is still in its place.

Take the old database out of the copy job of the owner. Otherwise the job fails each night from now on, and the data of the
other service has no copy either. The new database has its own copy (section 10):

```bash
sudo cp -p /usr/local/sbin/raspi-backup /srv/ratatoskr-2026-09/raspi-backup && sudo sed -i '/^\/usr\/bin\/docker exec ratatoskr-postgres /d' /usr/local/sbin/raspi-backup && sudo diff /srv/ratatoskr-2026-09/raspi-backup /usr/local/sbin/raspi-backup
```

It must print one deleted line. Then run the job once, and look at its result:

```bash
sudo systemctl start raspi-backup.service; systemctl show raspi-backup.service -p Result -p ExecMainStatus; sudo ls -lt /var/backups/raspi | head -4
```

It must print `Result=success`, and the newest copy must not end in `.tmp`. A file that changes while the job reads it also
fails the job, with `file changed as we read it` in its journal, and has nothing to do with this change.

Stop the installation, and keep it from starting at the next boot:

```bash
sudo systemctl disable --now $(systemctl list-unit-files 'ratatoskr-*.service' --no-legend | awk '{print $1}')
```

```bash
for c in postgres nats; do sudo docker update --restart=no ratatoskr-$c && sudo docker stop ratatoskr-$c && sudo docker rename ratatoskr-$c ratatoskr-$c-2026-09; done
```

Move its files:

```bash
sudo sh -c 'cd /srv/ratatoskr-2026-09 && mkdir units bin && mv /etc/systemd/system/ratatoskr-*.service units/ && mv /usr/local/bin/ratatoskr-* bin/ && mv /etc/ratatoskr etc-ratatoskr && mv /srv/ratatoskr data && systemctl daemon-reload && ls -A . units bin'
```

Make the directory of the new data on the NVMe disk, and show it at `/mnt/nvme`:

```bash
sudo mkdir /srv/ratatoskr-data /mnt/nvme && echo '/srv/ratatoskr-data /mnt/nvme none bind,x-systemd.requires-mounts-for=/srv 0 0' | sudo tee -a /etc/fstab
```

```bash
sudo systemctl daemon-reload && sudo mount /mnt/nvme && findmnt -no SOURCE /mnt/nvme && systemctl list-units --all --no-legend 'ratatoskr*'
```

It must print `/dev/nvme0n1p1[/ratatoskr-data]`, and no unit that is `loaded`. `ratatoskr-infra.service not-found` can stay,
because `raspi-backup.service` names it in `After=`, and it does nothing.

## 5. Run the playbook

In a clean checkout of the approved commit:

```bash
git submodule update --init --recursive && ./ws lock check
```

```bash
cd deploy/ansible && RATATOSKR_HOST=<host> ansible-playbook site.yml --ask-vault-pass --ask-become-pass
```

- Preflight pulls and verifies every artifact before the first change on the host. Then the first tasks on the host only
  read, and they name what still belongs to another installation.
- A run that stops can start again. It does only what is missing.
- It ends with the routes of the tunnel, and with the names of three services that wait for the owner: `chatgpt`, `claude`
  and `channel-digests-worker`. Section 7 starts them.
- It can also say that `browser-worker` does not run. Nothing needs it while rendering is off, so go on. Section 13 finds the reason.
- Run it a second time. It must end with `changed=0`.

## 6. Connect the tunnel and the bot

The tunnel takes its routes from the Cloudflare dashboard. Open [the dashboard](https://dash.cloudflare.com), then
**Networking > Tunnels**, the tunnel of the host, **Routes**, **Add route**, **Published application**. Add two:

| Hostname | Service |
|---|---|
| the one of the web client | `http://127.0.0.1:8184` |
| the one of the bot | `http://127.0.0.1:8182` |

- Leave the path empty. The listener of the bot answers one path only, and nginx divides the pages from the API itself.
- Cloudflare makes the DNS records.
- Do not change the route that is there already: it leads to SSH.

Look at both from any computer. The first command must print `200`, and the second `401`, because the request has no secret:

```bash
curl -sS -o /dev/null -w '%{http_code}\n' https://<hostname of the web client>/v1/status
```

```bash
curl -sS -o /dev/null -w '%{http_code}\n' -H 'content-type: application/json' -d '{}' https://<hostname of the bot>/webhook
```

Register the webhook, on the host. The token and the secret go through standard input, so the process list does not show
them. The list of update types is there because Telegram otherwise keeps the one of an earlier registration.

```bash
sudo sh -c 'printf "url = https://api.telegram.org/bot%s/setWebhook\ndata-urlencode = secret_token=%s\n" "$(cat /etc/ratatoskr/secrets/telegram-bot-token)" "$(cat /etc/ratatoskr/secrets/telegram-webhook)"' | curl -sS --config - --data-urlencode 'url=https://<hostname of the bot>/webhook' --data-urlencode 'allowed_updates=["message","edited_message","callback_query"]'
```

A program that still reads this bot with `getUpdates` stops getting messages now.

## 7. The second run

Send `/start` to the bot. Edge now makes the user of the owner, and the next run of the playbook finds it:

```bash
cd deploy/ansible && RATATOSKR_HOST=<host> ansible-playbook site.yml --ask-vault-pass --ask-become-pass
```

`ratatoskr-chatgpt` and `ratatoskr-claude` run after it. The archives that they import belong to an account that is made
from the UUID of this user. When Platform's database is made new, the user gets another UUID, and an archive uploaded
then goes to a new empty account.

Give this user the right of the owner of the installation. The page of the model costs, the pages under "Operations" and the
management of sites refuse everyone else, and the playbook does not give the right. On the host:

```bash
sudo sh -c 'docker exec -i shared-postgres psql -XAtq -U postgres -d ratatoskr -v ON_ERROR_STOP=1 -v id="$(sed -n s/^RATATOSKR__ACCESS__OWNER_TELEGRAM_USER_ID=//p /etc/ratatoskr/telegram-webhook.conf)"' <<'SQL'
with owner as (
  select user_id from identity.identities join identity.users using (user_id)
  where provider = 'telegram' and external_id = :'id' and status = 'active'
), given as (
  insert into identity.grants (grant_id, user_id, capability, granted_at)
  select gen_random_uuid(), user_id, 'platform.owner', now() from owner
  on conflict do nothing returning user_id
)
select case when not exists (select from owner) then 'no user yet, send /start to the bot first'
            when exists (select from given) then 'the owner has the right now'
            else 'the owner had the right already' end;
SQL
```

It prints `the owner has the right now`. It changes nothing when it runs again.

**Channel digests**, when the vault file has the API id and hash. The run wrote the configuration of the worker, and it
waits only for the Telegram session. The sign-in asks for the phone number, the code and the two-step password. On the
host:

```bash
sudo systemd-run --pty --wait --collect --uid=ratatoskr-channel-digests -p EnvironmentFile=/etc/ratatoskr/channel-digests-worker.conf -p StateDirectory=ratatoskr-channel-digests -p StateDirectoryMode=0700 /usr/local/bin/ratatoskr-channel-digests-worker login
```

Run the playbook once more, and it starts the worker. Never copy the two files of the session in
`/var/lib/ratatoskr-channel-digests`: together they are the Telegram account of the owner. To end the session, use
"Devices" in the settings of Telegram.

## 8. Connect the accounts

On the host. The commands need the UUID of the user, which this one prints:

```bash
sudo docker exec shared-postgres psql -U postgres -d ratatoskr -XAtc "select user_id from identity.identities where provider = 'telegram'"
```

**GitHub.** Create a fine-grained token for the own account. "Starring: read and write" is enough for the stars and
public repositories; private ones need "Contents: read" too. The command prints which permissions are missing. The token
goes through standard input, so neither the history of the shell nor the process list has it:

```bash
read -rsp 'Token: ' token && printf '%s' "$token" | sudo systemd-run --pipe --wait --collect --quiet --uid=ratatoskr-github -p EnvironmentFile=/etc/ratatoskr/github.conf /usr/local/bin/ratatoskr-github-catalog connect-pat <uuid>; unset token
```

The service then asks Platform for two schedules, and it gets no answer. This must show both as enabled (`t`) after a few
seconds. No row means that Platform does not know the UUID:

```bash
sudo docker exec shared-postgres psql -U postgres -d ratatoskr -XAtc "select name, enabled, next_due_at from operations.schedule_status where service_name = 'ratatoskr-github'"
```

Every repository with a star is then mirrored daily, up to the limits of Vault. A private one also needs
`vault_github_token` in the vault file.

**The own posts at Threads**, when the vault file has the app. The account must be a tester of the app, and its profile
public. The command prints an address, and it takes the address to which the browser is sent back:

```bash
sudo systemd-run --pty --wait --collect --uid=ratatoskr-threads -p EnvironmentFile=/etc/ratatoskr/threads.conf /usr/local/bin/ratatoskr-threads-archive connect <uuid>
```

**The bookmarks at X**, when the vault file has the app. The app belongs to the account whose bookmarks are read. The
command prints an address, and it takes the address to which the browser is sent back. That page does not load, because
nothing listens there:

```bash
sudo systemd-run --pty --wait --collect --uid=ratatoskr-x -p EnvironmentFile=/etc/ratatoskr/x.conf /usr/local/bin/ratatoskr-x-bookmarks connect <uuid>
```

Each run costs money, so the playbook installs the timer and does not start it. This starts one run each day, late in the
evening UTC:

```bash
sudo systemctl enable --now ratatoskr-x-bookmarks.timer
```

**Exports of Instagram, Threads, ChatGPT and Claude** need no connection. Upload each one in the web client. An export of
ChatGPT or Claude can have up to 10 GiB, and needs twice its size and 1 GiB free on the volume of the staging. Its
analysis has a daily limit of its own, so a large archive takes days or longer.

## 9. Smoke test

| # | Do | Expect |
|---|---|---|
| 1 | `systemctl list-units --type=service 'ratatoskr-*' nginx.service --no-pager` on the host | Every unit is `active running`: nineteen of Ratatoskr, or twenty with the worker of channel digests, and nginx. The last run of the playbook ended only after each of them had said that it is ready. Only `ratatoskr-browser-worker` may be missing (section 5) |
| 2 | Open `https://<hostname of the web client>/v1/status` | `operational` for the whole and for each component |
| 3 | Send a link to an article to the bot | A summary comes back |
| 4 | Send `/login` to the bot and sign in to the web client with the code | The library has the same summary |
| 5 | Register a passkey, sign out, and sign in with it | The library again |
| 6 | Compare the call on the activity page of OpenRouter with the vault file | The model is the configured one, and the prices are not above the configured ones |
| 7 | Connect an Obsidian vault made for this test, with writes off | Its notes appear. No run has used a real Obsidian Sync account before this one |
| 8 | Star a small repository at GitHub, and look at the web client an hour later | The repository is in the catalog, and Vault has a snapshot of it |
| 9 | Upload one export of Claude, and one of ChatGPT | The conversations appear, and their analyses follow within the limit for archives |
| 10 | Send another link, and `sudo reboot` the host at once | Every service is active again, and the operation ends without help, as done or as failed |
| 11 | Subscribe to one feed in the web client | It is read within a minute. Its present entries are listed and not captured. A later entry comes into the library by itself, and all feeds together begin at most 20 captures a day |
| 12 | Ask a question whose answer is in the library, in the web client or with `/ask` in the bot | The answer names the right source |
| 13 | Open the page of the model costs, in the menu "Operations" | It shows the calls of the rows before. Without that menu, the right of section 7 is missing |

The bot is silent when its route or the registration is wrong. This says why, on the host:

```bash
sudo sh -c 'printf "url = https://api.telegram.org/bot%s/getWebhookInfo\n" "$(cat /etc/ratatoskr/secrets/telegram-bot-token)"' | curl -sS --config -
```

## 10. After the smoke test

- Make the first copy of the database now, on the host. The timers do it each night, at 02:30 and 04:00:

  ```bash
  sudo systemctl start ratatoskr-backup.service && sudo systemctl start ratatoskr-offhost-backup.service && sudo journalctl -u ratatoskr-offhost-backup.service -n 3 --no-pager
  ```

- Restore that copy one time on the own computer, which needs Docker and `age`. In the panel of the S3 provider, download
  the object below `ratatoskr-platform/<day>/postgresql/`. The last command must print the number of users, `1`:

  ```bash
  age -d -i ratatoskr-backup.agekey -o ratatoskr.dump <downloaded file> && docker run -d --name ratatoskr-restore -e POSTGRES_PASSWORD=restore pgvector/pgvector:0.8.7-pg17-bookworm && sleep 10
  ```

  ```bash
  docker exec ratatoskr-restore psql -qU postgres -c "create database ratatoskr template template0 locale_provider icu icu_locale 'und-x-icu'" && docker exec -i ratatoskr-restore pg_restore -U postgres -d ratatoskr --no-owner --no-privileges --exit-on-error < ratatoskr.dump && docker exec ratatoskr-restore psql -U postgres -d ratatoskr -XAtc 'select count(*) from identity.users'
  ```

  ```bash
  docker rm -f -v ratatoskr-restore && rm ratatoskr.dump
  ```

- Make the first copy of the files, on the host. The timer does it each night, at 04:30. The command must print `sent` with a
  number of files:

  ```bash
  sudo systemctl start ratatoskr-offhost-files.service && sudo journalctl -u ratatoskr-offhost-files.service --output=cat --no-pager | grep sent | tail -1
  ```

- Read that copy one time on the own computer, in the checkout. The first command asks for the two keys of the bucket. The
  second needs Python 3.11 or later, and the `python3` of macOS can be older. It must print `PASS` with the same number of files,
  and removes them again, because they are readable there:

  ```bash
  export AWS_ENDPOINT_URL_S3=https://<endpoint> AWS_REGION=<region> RATATOSKR_OFFHOST_BUCKET=<bucket> && printf 'key id: ' && read -r AWS_ACCESS_KEY_ID && printf 'secret: ' && read -rs AWS_SECRET_ACCESS_KEY && export AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY
  ```

  ```bash
  python3 repos/platform/deploy/backup/ratatoskr-offhost-files.py fetch --identity ratatoskr-backup.agekey --out ~/ratatoskr-restored-files && rm -r ~/ratatoskr-restored-files
  ```

- Nothing sends an alert until section 15 is done.
- Keep a copy of these five files outside the host. No backup holds them, and they are secrets.

  | File | Without it |
  |---|---|
  | `/etc/ratatoskr/secrets/vault-manifest-signing-seed` | Nobody can prove that an earlier snapshot of Vault is genuine |
  | `/etc/ratatoskr/secrets/github-credentials-key` | GitHub has to be connected again |
  | `/etc/ratatoskr/secrets/x-token-encryption-key` | X has to be connected again |
  | `/etc/ratatoskr/threads-token.key` | Threads has to be connected again |
  | `/etc/ratatoskr/notes-secrets.key` | Each Obsidian vault has to be connected again |

  On the host. It encrypts the five files with the public key of the backups, so nothing readable leaves the host:

  ```bash
  sudo sh -c 'cd /etc/ratatoskr && tar -cf - secrets/vault-manifest-signing-seed secrets/github-credentials-key secrets/x-token-encryption-key threads-token.key notes-secrets.key | age -r "$(sed -n s/^RATATOSKR_OFFHOST_AGE_RECIPIENT=//p offhost-backup.env)"' > ~/ratatoskr-keys.tar.age
  ```

  On the own computer. It must print five names. Then put `ratatoskr-keys.tar.age` and `ratatoskr-backup.agekey` into the
  password manager, because the first cannot be opened without the second:

  ```bash
  scp <host>:ratatoskr-keys.tar.age . && age -d -i ratatoskr-backup.agekey ratatoskr-keys.tar.age | tar -tf -
  ```

- Write into `docs/DEPLOYMENT_TARGET.md` what the look of section 2 found to be different, with the date.

After the loss of the disk, `deploy/backup/README.md` of Platform has the way to a new one, from the bucket alone. The order
is the playbook, the database, the files, the five keys, and then the services. Connect each Obsidian vault again, and never
make an empty tree for one: its watcher reads that as "every note was deleted".

## 11. The way back

The way back is to stop everything. Nothing that existed before is lost. If the alerts of section 15 run, stop them first with
the last command there, because they would report each service that stops.

1. Take the webhook away, on the host:

   ```bash
   sudo sh -c 'printf "url = https://api.telegram.org/bot%s/deleteWebhook\n" "$(cat /etc/ratatoskr/secrets/telegram-bot-token)"' | curl -sS --config -
   ```

2. Stop the services. PostgreSQL and NATS stay up, and nothing starts at the next boot:

   ```bash
   sudo systemctl disable --now ratatoskr.target nginx && sudo systemctl stop 'ratatoskr-notes-sync-*@*.service'
   ```

3. Remove the two routes of section 6 in the dashboard.

To try again, correct the cause and start at section 5.

The installation of September comes back when its files return from `/srv/ratatoskr-2026-09` to the places of section 4, the
two containers get their names again, and `ratatoskr-infra.service` and the other units are enabled. The old
`raspi-backup` goes back to `/usr/local/sbin`. First move
`/etc/ratatoskr`, `/usr/local/bin/ratatoskr-*` and the new units away in the same manner, and stop the new containers
`shared-postgres` and `ratatoskr-nats`.

## 12. A later deployment

Check out the new approved commit and do section 5. To go back, check out the earlier commit and run the playbook.

Both ways hold only while no schema changed between the two commits. There are no migrations
(`AGENTS.md`, Development status), so after a change of a `schema.sql` the database has to be made new. The playbook
compares the schemas first. When they differ, it stops before the first change, names the difference, and the
deployment runs on as it was.

A new database has no accounts, passkeys, analyses, archives, connected accounts and vault connections. Disconnect each
Obsidian vault in the web client first, because this also removes its local copy and its token. Then, on the host:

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

## 13. Rendered pages

A page that is empty without JavaScript is read by the browser worker. The playbook installs and starts it, and the extractor
does not use it until the owner turns that on. The host has a kernel with pages of 16 KiB, on which Chromium before
version 134 crashed, and no test in CI has such a kernel. So look first, on the host. The sandbox of Chromium needs
user namespaces, which some kernels deny to a user without privileges. This asks as the user of the worker, under the limits
that its unit sets for them, and changes nothing:

```bash
sudo systemd-run --quiet --wait --pipe --collect --uid=ratatoskr-browser-worker -p NoNewPrivileges=yes -p CapabilityBoundingSet= -p PrivateDevices=yes -p "RestrictNamespaces=user pid net" -p "SystemCallFilter=@system-service chroot" -p SystemCallErrorNumber=EPERM /usr/bin/unshare --user --map-root-user --pid --net --fork /usr/bin/echo allowed
```

- **Good:** `allowed`.
- **Not allowed:** `unshare: … Operation not permitted`. Chromium cannot start then, and the worker restarts every 10 seconds. Leave
  rendering off. The playbook does not change such a setting of the kernel. This shows which one the host has:
  `sudo sysctl -a 2>/dev/null | grep -E 'userns|max_user_namespaces'`.

Then look at the worker and at Chromium itself:

```bash
getconf PAGESIZE; dpkg-query -W chromium; systemctl show -p NRestarts ratatoskr-browser-worker; tail -n 1 /mnt/nvme/ratatoskr/logs/browser-worker.log
```

```bash
for run in 1 2 3 4 5; do sudo systemd-run --quiet --wait --pipe --collect --uid=ratatoskr-browser-worker -p PrivateTmp=yes -p NoNewPrivileges=yes -p MemoryMax=1536M -p "RestrictNamespaces=user pid net" -p "SystemCallFilter=@system-service chroot" -p SystemCallErrorNumber=EPERM --setenv=HOME=/tmp /usr/bin/timeout 60 /usr/lib/chromium/chromium --headless --user-data-dir=/tmp/check --no-first-run --disable-gpu --dump-dom https://quotes.toscrape.com/js/ 2>/dev/null | grep -o 'class="quote"' | wc -l; done
```

- **Good:** `16384`, version 134 or later (`1:156…+rpt1` is the package of Raspberry Pi, which the host prefers; Molecule tests
  the one of Debian), no restart, `the worker waits for render jobs`, and `10` five times. That page is a
  public one for such tests, and it has its ten quotes only after JavaScript has run.
- **A `0`** is a crash or no network. The same command without `2>/dev/null` says which. Leave rendering off, and never add
  `--no-sandbox`. Everything else works without the worker.

To turn it on, write `ratatoskr_render_pages: true` into the vault file and run the playbook (section 5). It restarts only the
extractor. Then send the bot a link to a page that needs JavaScript. A crash can come later than these short runs, so look
at the restarts again during the first days. To turn it off, take the line out and run the playbook.

## 14. From the first installation to feeds and questions

**Skip this section on a host that never ran an earlier version:** sections 1 to 13 install all of this at once. The database
of September 2026 does not count, because section 4 sets it aside. This section is for a host that runs commit `98252c2` or an earlier one.

This version adds feeds, questions to the own library, the costs of the models and rendered pages.
The schemas of Platform and Knowledge change with it, so the database and the bus are made new. Do this only after the smoke
test of section 9 has passed with the earlier version.

| What | After it |
|---|---|
| The user, sessions, passkeys and the devices of the clients | Gone. `/start`, `/login` and a new passkey make them again. The user gets another UUID, and needs the right of the owner again (section 7) |
| Every capture, document, analysis, reading state, notification and operation | Gone. Send the links again |
| The archives of ChatGPT and Claude, and the exports of Instagram and Threads | Gone from the library. Upload each export again: the own computer or the provider still has it |
| The connections of GitHub, X, Threads and each Obsidian vault, and what was read through them | Gone. Connect each one again (section 8). The notes themselves stay at Obsidian, and the posts at X and Threads |
| Channel digests and their subscriptions | Gone. The subscriptions come again from the Telegram account |
| What the bot stores: the settings for notifications and quiet hours, and which message belongs to which capture | Gone. Set `/settings` again. An old message in the chat is a message without a function |
| What the bus holds | Gone |
| The day's use of the limits of the models | Starts at zero, because it was counted in the database |
| The files below `/mnt/nvme/ratatoskr`, with the mirrors and snapshots of Vault | Stay on the disk. Nothing in the new database knows them |
| `/etc/ratatoskr` with every password, seed and key, also the five files of section 10 | Stays. The playbook makes no existing one again. Do not delete it |
| The Telegram session of channel digests in `/var/lib/ratatoskr-channel-digests` | Stays, so no new sign-in |
| The bot, its webhook, the tunnel and the vault file | Stay |

1. Make a copy of the database, with the first two commands of section 10. It is the only way back to the old data.
2. Disconnect each Obsidian vault in the web client, and then run the three commands of section 12 on the host.
3. Check out the new approved commit, and do sections 5, 7 and 8. The vault file needs no new value. The second run of section 7 is
   needed again, because the UUID of the user is another one.
4. Do rows 1 to 6 and 11 to 13 of the smoke test in section 9.

Rendered pages stay off. Section 13 has the check, and turns them on in a later run.

To go back, check out the earlier commit, repeat the three commands of section 12 with other names for the two copies, and run
the playbook.

## 15. Alerts in Telegram

The host writes to the owner when a service is not ready, a volume is almost full, a backup is overdue or the bus is in
trouble, and once more when it is over. Do this after the smoke test of section 9 has passed.

1. Make a second bot, only for the alerts, at [@BotFather](https://t.me/BotFather) with `/newbot`. Send `/start` to it once: without
   that Telegram refuses each message.
2. Put its token into the vault file:

   ```yaml
   ratatoskr_operator_secrets:
     alerts_bot_token: "<token of the second bot>"
   ```

3. Run the playbook twice (section 5). The second run must end with `changed=0`.
4. See that every service is read, on the host. The first command must print nothing, and the second a number above 10:

   ```bash
   curl -sS http://127.0.0.1:9474/metrics | grep '^ratatoskr_service_ready.* 0$'
   ```

   ```bash
   curl -sS 'http://127.0.0.1:8428/api/v1/query?query=up' | grep -o '"service":' | wc -l
   ```

   A line with `public-address` means that the host does not get `200` from `https://<hostname of the web client>/v1/status`.
   This prints what it gets, on the host, with the name that the program gives itself:

   ```bash
   curl -sS -o /dev/null -w '%{http_code}\n' -A ratatoskr-readiness https://<hostname of the web client>/v1/status
   ```

   A `403` comes from a rule of the zone at Cloudflare, for example against bots, and not from the host: let this path through
   there. `000` with an error means that no answer came at all.
5. Send one test alert, on the host:

   ```bash
   sudo docker exec ratatoskr-alertmanager amtool --alertmanager.url=http://127.0.0.1:9093 alert add alertname=Test --annotation='summary="A test of the alerts"' --annotation='description="Nothing is wrong."'
   ```

   `🔴 A test of the alerts` comes after one minute, and `✅ Over: A test of the alerts` five to eleven minutes later. When nothing
   comes, this has the reason. `chat not found` means that the `/start` of step 1 is missing:

   ```bash
   sudo docker logs --since 10m ratatoskr-alertmanager 2>&1 | tail -3
   ```

6. Let Cloudflare tell you when the host is off, because then nothing here can. In [the dashboard](https://dash.cloudflare.com), open
   **Alerts > Platform Notifications**, choose **Create a Notification**, the type **Tunnel Health Alert**, and your e-mail address,
   and then **Create**. The menu of the new notification has **Test**, which sends an example.

   Its documentation names the states of a tunnel (healthy, degraded, down, inactive) and "all Cloudflare Zero Trust plans". It does not
   say which change sends a message, after which time, whether one comes when the tunnel is back, or whether e-mail works on
   the free plan. So try it one time. This stops the tunnel for 15 minutes, with the web client, the bot and SSH
   through the tunnel, and starts it again by itself:

   ```bash
   sudo systemd-run --collect sh -c 'systemctl stop cloudflared; sleep 900; systemctl start cloudflared'
   ```

   The mail of Cloudflare must come, and after ten minutes the message `🔴 The public address of the web client is not ready`.
7. After a day, look at what it takes, and write it into `docs/DEPLOYMENT_TARGET.md`:

   ```bash
   sudo docker stats --no-stream ratatoskr-victoriametrics ratatoskr-vmalert ratatoskr-alertmanager; sudo du -sh /mnt/nvme/ratatoskr/monitoring
   ```

**What stays silent:** when VictoriaMetrics, vmalert or Alertmanager is dead and the host lives, nobody tells you. Docker starts a
program again that ended, and nothing does that for one that hangs. This must show `(healthy)` for the three, and step 5 tests the whole
way:

```bash
sudo docker ps --filter name='ratatoskr-(victoria|vmalert|alert)' --format '{{.Names}} {{.Status}}'
```

A planned stop of more than ten minutes is reported like a failure. This keeps the alerts silent for two hours:

```bash
sudo docker exec ratatoskr-alertmanager amtool --alertmanager.url=http://127.0.0.1:9093 silence add 'alertname=~".+"' --duration=2h --comment=maintenance
```

To take the alerts out, remove the token from the vault file, and run this on the host. The history stays on the disk:

```bash
sudo docker compose -f /etc/ratatoskr/monitoring/compose.yaml down && sudo systemctl disable --now ratatoskr-readiness
```
