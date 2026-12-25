# Site hosting operations

Only the top of `docs/DEPLOYMENT_TARGET.md` says whether the host may be changed. The provisioning
preflight refuses production while it says that the host is frozen. The steps below describe the first
deployment.
Use [the provisioning runbook](ansible/README.md) for the host and its secrets.

1. In the Cloudflare dashboard, open **Networking > Tunnels**, the tunnel of the host, **Routes**, **Add route**,
   **Published application**. Give the hostname of the site and the service `http://127.0.0.1:8183`. Cloudflare makes the
   DNS record. The playbook does not touch the tunnel.
2. Confirm that the hostname answers over HTTPS. In the zone's SSL/TLS settings, enable HSTS only after HTTPS
   works for every covered hostname; include subdomains or preload only if the owner has approved that scope. The gateway
   also emits HSTS on each response.
3. Register the site manifest and approve its hostname and requested capabilities in the web
   client. A route of the tunnel alone grants no site access. Before approval, a request
   with that Host to `http://127.0.0.1:8183/` must return `sites.gateway.unknown_host`.
4. In the web client, create a pairing code of kind `site_deployer` for this site. On the deploy
   machine, run `npx ratatoskr-site login --pairing-code - --site <site> --api https://<edge>`.
   Type the pairing code on standard input. The CLI stores the device secret in the operating
   system's credential store. Revoke that device in the web client when it is no longer needed.
5. Build and publish the site bundle with the pinned reusable workflow of `ratatoskr-site-sdk`.
   In the site repository, run `npx ratatoskr-site deploy --site <site> --commit <sha>`. The command
   verifies the artifact's attestation, commit, workflow and file digests before upload and then
   activates the bundle. `--no-activate` stores it without activation. To return to an earlier
   bundle, deploy its commit again. `--repository owner/name` selects a repository when `origin`
   is not on GitHub.
6. Check the gateway's operator routes on `127.0.0.1:9473`, the public hostname over HTTPS, the
   reserved `/.ratatoskr/sign-in/` callback, and the site's `/_r/v1/sites/<site>/content/release`.
   To stop access, withdraw the manifest approval. Then remove the route in the dashboard.

The pinned SDK implements `login`, `deploy`, `--no-activate` and `--repository`. See its
[deploy instructions](../repos/clients/site-sdk/README.md#publish-and-deploy-a-site).
A site approval binds a hostname and capabilities. The current contract has no repository field;
choosing that field remains an owner decision.
