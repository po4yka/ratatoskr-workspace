# Single-host deployment of the sites gateway

The ports, the storage, the unit and the tunnel rules that `ratatoskr-sites-gateway` needs on the one host.
[host-provisioning](host-provisioning.md) applies them, and `docs/DEPLOYMENT_TARGET.md` lists the allocations.

## Ports

- Public port `8183`, bound to `127.0.0.1` and reached only through `cloudflared`.
- Operator port `9473`, reachable from the host only.
- No other deploy file claims either port.

Tests: `harness/crates/workspace-core/tests/port_allocation.rs`.

## Bundle storage

- Bundles live under `/mnt/nvme/ratatoskr/sites/<site id>/bundles/<commit>`.
- The tree `/mnt/nvme/ratatoskr/sites` belongs to the sites service user and the group `ratatoskr-sites-bundles`, with
  mode `2750`. The service writes each published deploy directory with mode `0750`.
- The gateway joins that group (`SupplementaryGroups`), has the path in `ReadOnlyPaths`, and has no writable path in
  the tree. Only the sites service writes there.

## The unit

- One systemd unit with `Type=exec`, `PartOf=ratatoskr.target`, `WantedBy=ratatoskr.target`, `MemoryMax=128M`,
  `CPUQuota=100%` and the hardening of the other units. It restarts 10 seconds after every exit, with no limit on
  the number of starts.
- The unit and its example hold no secret, because the gateway needs none.

Tests: `services/sites-gateway/tests/unit_structure.rs` in `ratatoskr-sites`,
`harness/crates/workspace-core/tests/deploy_inventory.rs`, the case `sites_tree_and_ingress` in
`deploy/ansible/molecule/default/verify.yml`.

## Tunnel rules

- The workspace manages one marked block in the `cloudflared` configuration. It maps each hostname of
  `deploy/ansible/group_vars/all/sites.json` to `http://127.0.0.1:8183`, and comes only from that inventory.
- No rule outside the block points to port 8183; provisioning refuses such a configuration. A change of the list
  changes only the block.
- A listed hostname without an approved site still gets 404 from the gateway.

Tests: `harness/crates/workspace-core/tests/sites_ingress.rs`, `integration/tests/sites_ingress_test.sh`.

## The freeze

These allocations are recorded, not applied. While `docs/DEPLOYMENT_TARGET.md` states the freeze, nothing installs the
unit, edits the `cloudflared` configuration, creates a directory or creates a DNS record on the host. A run against
the production inventory stops in preflight with a message that names the document, and changes nothing. The case
`freeze_guard` in `verify.yml` covers it.
