//! The provisioning inventory and the pinned repositories agree (`docs/specs/host-provisioning.md`).
//!
//! `deploy/ansible/group_vars/all/services.json` enrolls each systemd unit the playbook installs,
//! and lists each database role it provisions. This test holds it to the pinned children:
//!
//! - every `deploy/systemd/ratatoskr-*.service` a pinned repository ships is enrolled, and every
//!   enrolled service names a unit, a binary and a config example that the pinned repository has;
//! - a template unit (`ratatoskr-*@.service`) is enrolled in `ratatoskr_template_units` and never as
//!   a service, a plain unit never as a template, and every listed template unit ships at its pin
//!   and names a manager that `ratatoskr_users` of `host.yml` creates;
//! - a unit that a timer starts is enrolled in `ratatoskr_timer_units` with its timer. It runs one time
//!   as the user of its service and with its configuration, and no target starts it;
//! - every enrolled unit joins `ratatoskr.target` (`PartOf=` and `WantedBy=`);
//! - every user, group and path that an installed unit needs to start is one the playbook creates, or
//!   one that `waits_for` of the service names, and so is every file that a command before its start
//!   reads;
//! - a service listens on loopback, or its unit refuses every address that it does not name: the host
//!   has no firewall;
//! - every pinned `deploy/postgres/role.sql` is provisioned, under the role name the file creates;
//! - `deploy/ansible/` holds no copy of a child deploy file and no secret in plain text. The
//!   playbook reads child files from the submodule at the pinned commit; a copy here would drift
//!   from its owner, which `postgres-provisioning` forbids. The unit of the readiness program is the
//!   one exception, because that program lives here.

#![allow(dead_code, clippy::expect_used, clippy::panic)]

#[path = "support/checkout.rs"]
mod checkout;

use checkout::{
    committed_manifest, is_checked_out, repository_root, tracked_files, workspace_root,
};
use serde::Deserialize;
use std::collections::{BTreeMap, BTreeSet};
use std::fs;
use std::path::{Path, PathBuf};

const SERVICES: &str = "deploy/ansible/group_vars/all/services.json";
const HOST: &str = "deploy/ansible/group_vars/all/host.yml";
const ANSIBLE: &str = "deploy/ansible";
/// The only unit of the Ansible tree. It starts a program of this workspace, so no product
/// repository can hold it.
const OWN_UNIT: &str = "roles/monitoring/files/ratatoskr-readiness.service";
/// The three containers with the alerts.
const MONITORING_COMPOSE: &str = "roles/monitoring/templates/compose.yaml.j2";

#[derive(Debug, Deserialize)]
struct Inventory {
    #[serde(rename = "ratatoskr_services")]
    services: Vec<Service>,
    #[serde(rename = "ratatoskr_template_units")]
    template_units: Vec<TemplateUnit>,
    #[serde(rename = "ratatoskr_timer_units")]
    timer_units: Vec<TimerUnit>,
    #[serde(rename = "ratatoskr_database_roles")]
    database_roles: Vec<DatabaseRole>,
    #[serde(rename = "ratatoskr_nats_identities")]
    nats_identities: Vec<NatsIdentity>,
}

#[derive(Debug, Deserialize)]
struct Service {
    name: String,
    repository: String,
    unit: String,
    binary: String,
    user: String,
    config: String,
    config_example: String,
    /// The values of the example that this host decides.
    #[serde(default)]
    settings: BTreeMap<String, String>,
    /// What only the operator can supply. The playbook does not start the service before that.
    #[serde(default)]
    waits_for: Vec<OperatorInput>,
    /// Other files of the repository that the unit reads, such as kernel rules.
    #[serde(default)]
    files: Vec<UnitFile>,
}

/// A file of the pinned repository that the playbook installs unchanged for a unit.
#[derive(Debug, Deserialize)]
struct UnitFile {
    src: String,
    dest: String,
}

/// One entry of `waits_for`: a file on the host, or a value of the playbook.
#[derive(Debug, Deserialize)]
struct OperatorInput {
    file: Option<String>,
}

/// A systemd template unit (`ratatoskr-*@.service`) that the playbook installs and never starts.
/// Its manager, a service user, starts and stops its instances through D-Bus.
#[derive(Debug, Deserialize)]
struct TemplateUnit {
    repository: String,
    unit: String,
    manager: String,
}

/// A unit that runs one time when its timer starts it. The playbook installs both and starts neither.
#[derive(Debug, Deserialize)]
struct TimerUnit {
    /// The enrolled service that gives the repository, the user and the configuration.
    service: String,
    unit: String,
    timer: String,
    binary: String,
}

#[derive(Debug, Deserialize)]
struct DatabaseRole {
    repository: String,
    role: String,
}

#[derive(Debug, Deserialize)]
struct NatsIdentity {
    identity: String,
    /// The group that reads the seed. `root` until a service with the identity is enrolled.
    group: String,
}

impl Inventory {
    fn service_of(&self, timer: &TimerUnit) -> &Service {
        self.services
            .iter()
            .find(|service| service.name == timer.service)
            .unwrap_or_else(|| panic!("{}: service {} is not enrolled", timer.unit, timer.service))
    }
}

fn inventory() -> Inventory {
    let path = workspace_root().join(SERVICES);
    let text = fs::read_to_string(&path)
        .unwrap_or_else(|error| panic!("{} must exist: {error}", path.display()));
    serde_json::from_str(&text).unwrap_or_else(|error| panic!("{SERVICES} is not valid: {error}"))
}

/// `(repository id, checkout root)` of every pinned repository, failing on one that is missing.
fn pinned() -> Vec<(String, PathBuf)> {
    committed_manifest()
        .repositories()
        .iter()
        .map(|repository| {
            let root = repository_root(repository);
            assert!(
                is_checked_out(&root),
                "repository `{}` is not checked out at {}; run `git submodule update --init {}`",
                repository.id,
                root.display(),
                repository.path
            );
            (repository.id.clone(), root)
        })
        .collect()
}

/// The basename of the first `ExecStart=` command of a unit.
fn exec_start_binary(unit: &str) -> Option<String> {
    unit.lines()
        .find_map(|line| line.strip_prefix("ExecStart="))
        .and_then(|command| {
            command
                .trim_start_matches(['-', '@', ':', '+', '!'])
                .split_whitespace()
                .next()
        })
        .and_then(|path| Path::new(path).file_name())
        .map(|name| name.to_string_lossy().into_owned())
}

fn is_template(unit: &str) -> bool {
    unit.ends_with("@.service")
}

/// Why the shipped units and the three inventory lists disagree. Each argument holds
/// `(repository id, unit file name)`. A shipped template unit is enrolled in
/// `ratatoskr_template_units` only, and any other shipped unit in `ratatoskr_services` or, when a
/// timer starts it, in `ratatoskr_timer_units`.
fn enrolment_findings(
    services: &[(&str, &str)],
    templates: &[(&str, &str)],
    timers: &[(&str, &str)],
    shipped: &[(&str, &str)],
) -> Vec<String> {
    let mut findings = Vec::new();
    for unit @ (id, name) in shipped {
        let enrolled = if is_template(name) {
            templates.contains(unit)
        } else {
            services.contains(unit) || timers.contains(unit)
        };
        if !enrolled {
            findings.push(format!(
                "{id}: deploy/systemd/{name} ships and is not enrolled in {SERVICES}"
            ));
        }
    }
    for (id, name) in services.iter().filter(|(_, name)| is_template(name)) {
        findings.push(format!(
            "{id}: {name} is a template unit and is listed in ratatoskr_services; list it in \
             ratatoskr_template_units"
        ));
    }
    for unit @ (id, name) in timers {
        if services.contains(unit) {
            findings.push(format!(
                "{id}: {name} is listed in ratatoskr_timer_units and in ratatoskr_services"
            ));
        }
        if is_template(name) || !shipped.contains(unit) {
            findings.push(format!(
                "{id}: {name} is listed in ratatoskr_timer_units and the pinned repository ships \
                 no such plain unit"
            ));
        }
    }
    for unit @ (id, name) in templates {
        if !is_template(name) {
            findings.push(format!(
                "{id}: {name} is not a template unit and is listed in ratatoskr_template_units; \
                 list it in ratatoskr_services"
            ));
        } else if !shipped.contains(unit) {
            findings.push(format!(
                "{id}: {name} is listed in ratatoskr_template_units and the pinned repository \
                 does not ship it"
            ));
        }
    }
    findings
}

/// The lines a unit is missing to join `ratatoskr.target`.
fn target_gaps(unit: &str) -> Vec<&'static str> {
    ["PartOf=ratatoskr.target", "WantedBy=ratatoskr.target"]
        .into_iter()
        .filter(|wanted| !unit.lines().any(|line| line.trim() == *wanted))
        .collect()
}

/// Why a unit is not one that only its timer starts, with the user and the configuration of its
/// service.
fn timer_gaps(entry: &TimerUnit, service: &Service, unit: &str, timer: &str) -> Vec<String> {
    let has = |text: &str, wanted: &str| text.lines().any(|line| line.trim() == wanted);
    let mut gaps = Vec::new();
    for wanted in [
        "Type=oneshot".to_owned(),
        format!("User={}", service.user),
        format!("EnvironmentFile={}", service.config),
    ] {
        if !has(unit, &wanted) {
            gaps.push(format!("{} lacks `{wanted}`", entry.unit));
        }
    }
    if exec_start_binary(unit).as_deref() != Some(entry.binary.as_str()) {
        gaps.push(format!("{} does not start {}", entry.unit, entry.binary));
    }
    for key in ["WantedBy=", "RequiredBy=", "PartOf="] {
        if unit.lines().any(|line| line.trim().starts_with(key)) {
            gaps.push(format!("{} has `{key}`, so a target starts it", entry.unit));
        }
    }
    if entry.timer.strip_suffix(".timer") != entry.unit.strip_suffix(".service")
        || timer.lines().any(|line| line.trim().starts_with("Unit="))
    {
        gaps.push(format!("{} does not start {}", entry.timer, entry.unit));
    }
    if !has(timer, "WantedBy=timers.target") {
        gaps.push(format!("{} lacks `WantedBy=timers.target`", entry.timer));
    }
    gaps
}

/// The role a `role.sql` creates: the name after `create role`.
fn created_role(sql: &str) -> Option<String> {
    let lower = sql.to_ascii_lowercase();
    let start = lower.find("create role ")? + "create role ".len();
    lower
        .get(start..)?
        .split(|c: char| !(c.is_ascii_alphanumeric() || c == '_'))
        .next()
        .filter(|name| !name.is_empty())
        .map(str::to_owned)
}

/// Why a file of the Ansible tree must not be there, if it must not.
fn tree_finding(relative: &str, text: &str) -> Option<String> {
    let name = relative.rsplit('/').next().unwrap_or(relative);
    if (name.ends_with(".service") && relative != OWN_UNIT)
        || name.ends_with(".target")
        || name.ends_with(".conf.example")
        || name == "role.sql"
    {
        return Some(format!(
            "{relative}: a child deploy file; read it from the submodule"
        ));
    }
    if name.contains("vault") && !text.starts_with("$ANSIBLE_VAULT;") {
        return Some(format!("{relative}: a vault file that is not encrypted"));
    }
    for line in text.lines() {
        let token = line.trim().trim_matches(|c| c == '"' || c == '\'');
        let seed = token.len() == 58
            && token.starts_with("SU")
            && token
                .bytes()
                .all(|b| b.is_ascii_uppercase() || (b'2'..=b'7').contains(&b));
        if seed {
            return Some(format!("{relative}: holds an nkey seed"));
        }
        if line.contains("PRIVATE KEY-----") {
            return Some(format!("{relative}: holds a private key"));
        }
    }
    None
}

/// The trimmed lines of one top-level list of `host.yml`, which ends at the next top-level key.
fn host_list<'a>(host: &'a str, key: &'a str) -> impl Iterator<Item = &'a str> {
    host.lines()
        .skip_while(move |line| line.trim_end().strip_suffix(':') != Some(key))
        .skip(1)
        .take_while(|line| line.is_empty() || line.starts_with([' ', '-', '#']))
        .map(str::trim)
}

/// The `name:` of each entry of `ratatoskr_users` in `host.yml`. The list holds one flow mapping
/// per line, `- {name: <user>, groups: [...]}`.
fn host_users(host: &str) -> Vec<String> {
    host_list(host, "ratatoskr_users")
        .filter_map(|line| line.strip_prefix("- {name:"))
        .filter_map(|rest| rest.split([',', '}']).next())
        .map(|name| name.trim().to_owned())
        .collect()
}

/// Why a listed template unit's manager cannot start it. Each template is `(unit, manager)`; the
/// polkit rule names the manager, and the playbook creates only the users of `ratatoskr_users`.
fn unknown_managers(templates: &[(&str, &str)], users: &[String]) -> Vec<String> {
    templates
        .iter()
        .filter(|(_, manager)| !users.iter().any(|user| user == manager))
        .map(|(unit, manager)| {
            format!("{unit}: manager {manager} is not in ratatoskr_users of {HOST}")
        })
        .collect()
}

/// What a unit names that is not on the host at its first start. systemd ends such a unit before
/// its program runs: `217/USER`, `216/GROUP`, or `226/NAMESPACE` for a path without the leading `-`.
/// The manager of a template unit creates the paths of an instance (`%i`).
fn start_gaps(unit: &str, accounts: &BTreeSet<String>, paths: &BTreeSet<String>) -> Vec<String> {
    let mut gaps = Vec::new();
    for (key, value) in unit.lines().filter_map(|line| line.split_once('=')) {
        let created = match key {
            "User" | "Group" | "SupplementaryGroups" => accounts,
            "ReadWritePaths" | "ReadOnlyPaths" => paths,
            _ => continue,
        };
        for name in value
            .split_whitespace()
            .filter(|name| !name.starts_with('-') && !name.contains('%'))
        {
            if !created.contains(name) {
                gaps.push(format!("{key}={name}"));
            }
        }
    }
    gaps
}

/// Each file below `/etc/ratatoskr` that a command before the start of a unit reads and nothing installs.
fn unread_files(unit: &str, installed: &[&str]) -> Vec<String> {
    unit.lines()
        .filter_map(|line| line.strip_prefix("ExecStartPre="))
        .flat_map(str::split_whitespace)
        .filter(|word| word.starts_with("/etc/ratatoskr/") && !installed.contains(word))
        .map(str::to_owned)
        .collect()
}

/// Each listener of the containers of the monitoring stack that is not on loopback. They use the
/// network of the host, so an address without a host is every address. An empty one is no listener.
fn open_containers(compose: &str) -> Vec<String> {
    compose
        .lines()
        .map(|line| line.trim().trim_start_matches("- "))
        .filter(|line| match line.split_once('=') {
            Some((flag, address)) if flag.to_lowercase().contains("listen") => {
                !address.is_empty() && !address.starts_with("127.0.0.1:")
            }
            _ => *line == "ports:",
        })
        .map(str::to_owned)
        .collect()
}

/// Each image of the inventory that a new push under the same tag would change.
fn unpinned_images(host: &str) -> Vec<String> {
    host.lines()
        .filter(|line| {
            line.split_once(':')
                .is_some_and(|(key, _)| key.ends_with("_image"))
        })
        .filter(|line| {
            line.trim_end_matches('"')
                .rsplit_once("@sha256:")
                .is_none_or(|(_, digest)| digest.len() != 64)
        })
        .map(str::to_owned)
        .collect()
}

/// Each listener of a service that every computer in the network of the host can reach.
fn open_listeners(example: &str, settings: &BTreeMap<String, String>, unit: &str) -> Vec<String> {
    if unit.lines().any(|line| line == "IPAddressDeny=any") {
        return Vec::new();
    }
    example
        .lines()
        .filter_map(|line| line.split_once('='))
        .map(|(key, value)| (key, settings.get(key).map_or(value, String::as_str)))
        .filter(|(_, value)| value.starts_with("0.0.0.0:") || value.starts_with("[::]:"))
        .map(|(key, value)| format!("{key}={value}"))
        .collect()
}

/// Each bus seed that a config example names and the accounts of the unit cannot read. The playbook
/// gives a seed to root and to the group of its identity.
fn unreadable_seeds(example: &str, unit: &str, identities: &[NatsIdentity]) -> Vec<String> {
    let groups = unit
        .lines()
        .filter_map(|line| line.split_once('='))
        .filter(|(key, _)| matches!(*key, "Group" | "SupplementaryGroups"))
        .flat_map(|(_, value)| value.split_whitespace())
        .collect::<BTreeSet<_>>();
    example
        .lines()
        .filter(|line| !line.starts_with('#'))
        .filter_map(|line| line.split_once('='))
        .filter(|(_, value)| {
            Path::new(value)
                .extension()
                .is_some_and(|name| name == "nkey")
        })
        .filter(|(_, value)| {
            !identities.iter().any(|entry| {
                **value == format!("/etc/ratatoskr/{}.nkey", entry.identity)
                    && groups.contains(entry.group.as_str())
            })
        })
        .map(|(key, value)| format!("{key}={value}"))
        .collect()
}

/// The accounts and the paths that the playbook creates before it starts a service: the lists of
/// `host.yml`, the seed of each bus identity, and what a tmpfiles.d file of a pinned repository makes.
fn created_on_the_host(
    host: &str,
    identities: &[NatsIdentity],
    pinned: &BTreeMap<String, PathBuf>,
) -> (BTreeSet<String>, BTreeSet<String>) {
    let mut accounts = host_users(host).into_iter().collect::<BTreeSet<_>>();
    accounts.extend(
        host_list(host, "ratatoskr_groups")
            .filter_map(|line| line.strip_prefix("- "))
            .map(str::to_owned),
    );
    let mut paths = identities
        .iter()
        .map(|entry| format!("/etc/ratatoskr/{}.nkey", entry.identity))
        .collect::<BTreeSet<_>>();
    for key in ["ratatoskr_directories", "ratatoskr_generated_secrets"] {
        paths.extend(
            host_list(host, key)
                .filter_map(|line| line.strip_prefix("- {path:"))
                .filter_map(|rest| rest.split([',', '}']).next())
                .map(|path| path.trim().to_owned()),
        );
    }
    for line in host_list(host, "ratatoskr_host_files") {
        let field = |name: &str| {
            let (_, rest) = line.split_once(name)?;
            rest.split([',', '}']).next().map(str::trim)
        };
        let (Some(id), Some(src)) = (field("repository:"), field("src:")) else {
            continue;
        };
        if !src.starts_with("deploy/tmpfiles.d/") {
            continue;
        }
        let file = pinned
            .get(id)
            .map(|root| root.join(src))
            .expect("a pinned repository");
        let rules = fs::read_to_string(&file).expect("a tmpfiles.d file of the pinned repository");
        paths.extend(
            rules
                .lines()
                .filter_map(|rule| rule.strip_prefix("d "))
                .filter_map(|rest| rest.split_whitespace().next())
                .map(str::to_owned),
        );
    }
    (accounts, paths)
}

fn walk(dir: &Path, root: &Path, out: &mut Vec<(String, String)>) {
    for entry in fs::read_dir(dir).expect("readable directory") {
        let path = entry.expect("directory entry").path();
        if path.is_dir() {
            walk(&path, root, out);
        } else if let Ok(text) = fs::read_to_string(&path) {
            let relative = path
                .strip_prefix(root)
                .expect("under the root")
                .to_string_lossy()
                .into_owned();
            out.push((relative, text));
        }
    }
}

#[test]
fn every_pinned_unit_is_enrolled() {
    let inventory = inventory();
    let services = inventory
        .services
        .iter()
        .map(|service| (service.repository.as_str(), service.unit.as_str()))
        .collect::<Vec<_>>();
    let templates = inventory
        .template_units
        .iter()
        .map(|template| (template.repository.as_str(), template.unit.as_str()))
        .collect::<Vec<_>>();
    let enrolled_as = |name: fn(&TimerUnit) -> &str| {
        inventory
            .timer_units
            .iter()
            .map(|entry| (inventory.service_of(entry).repository.as_str(), name(entry)))
            .collect::<Vec<_>>()
    };
    let pinned = pinned();
    let shipped = |pattern: &str| {
        let mut files = Vec::new();
        for (id, root) in &pinned {
            for (path, _) in tracked_files(root, pattern) {
                let name = path.rsplit('/').next().unwrap_or(&path).to_owned();
                files.push((id.as_str(), name));
            }
        }
        files
    };
    let units = shipped("deploy/systemd/ratatoskr-*.service");
    let units = units
        .iter()
        .map(|(id, unit)| (*id, unit.as_str()))
        .collect::<Vec<_>>();
    let mut findings = enrolment_findings(
        &services,
        &templates,
        &enrolled_as(|entry| &entry.unit),
        &units,
    );
    let timers = enrolled_as(|entry| &entry.timer);
    for (id, timer) in shipped("deploy/systemd/ratatoskr-*.timer") {
        if !timers.contains(&(id, timer.as_str())) {
            findings.push(format!(
                "{id}: deploy/systemd/{timer} ships and is not in ratatoskr_timer_units"
            ));
        }
    }
    assert!(findings.is_empty(), "{}", findings.join("\n"));
}

#[test]
fn every_enrolled_service_has_a_pinned_unit() {
    let pinned = pinned().into_iter().collect::<BTreeMap<_, _>>();
    let mut wrong = Vec::new();
    for service in inventory().services {
        let Some(root) = pinned.get(&service.repository) else {
            wrong.push(format!(
                "{}: repository `{}` is not pinned",
                service.name, service.repository
            ));
            continue;
        };
        let unit_path = root.join("deploy/systemd").join(&service.unit);
        let Ok(unit) = fs::read_to_string(&unit_path) else {
            wrong.push(format!(
                "{}: {} has no deploy/systemd/{}",
                service.name, service.repository, service.unit
            ));
            continue;
        };
        if exec_start_binary(&unit).as_deref() != Some(service.binary.as_str()) {
            wrong.push(format!(
                "{}: the unit starts {:?}, the enrolment says {}",
                service.name,
                exec_start_binary(&unit),
                service.binary
            ));
        }
        if !root.join(&service.config_example).is_file() {
            wrong.push(format!(
                "{}: {} has no {}",
                service.name, service.repository, service.config_example
            ));
        }
    }
    assert!(wrong.is_empty(), "{}", wrong.join("\n"));
}

#[test]
fn every_file_that_a_unit_reads_before_its_start_is_installed() {
    let pinned = pinned().into_iter().collect::<BTreeMap<_, _>>();
    let mut wrong = Vec::new();
    for service in inventory().services {
        let root = pinned
            .get(&service.repository)
            .expect("checked by every_enrolled_service_has_a_pinned_unit");
        for file in &service.files {
            if !root.join(&file.src).is_file() {
                wrong.push(format!(
                    "{}: {} has no {}",
                    service.name, service.repository, file.src
                ));
            }
        }
        let unit =
            fs::read_to_string(root.join("deploy/systemd").join(&service.unit)).unwrap_or_default();
        let installed = service
            .files
            .iter()
            .map(|file| file.dest.as_str())
            .chain([service.config.as_str()])
            .collect::<Vec<_>>();
        for path in unread_files(&unit, &installed) {
            wrong.push(format!(
                "{}: {} reads {path}, which `files` of {SERVICES} does not name",
                service.name, service.unit
            ));
        }
    }
    assert!(wrong.is_empty(), "{}", wrong.join("\n"));

    let unit = "ExecStartPre=+/usr/sbin/nft -f /etc/ratatoskr/worker.nft\n";
    let none: [&str; 0] = [];
    assert_eq!(unread_files(unit, &[]), ["/etc/ratatoskr/worker.nft"]);
    assert_eq!(unread_files(unit, &["/etc/ratatoskr/worker.nft"]), none);
}

#[test]
fn every_enrolled_unit_joins_ratatoskr_target() {
    let pinned = pinned().into_iter().collect::<BTreeMap<_, _>>();
    let mut gaps = Vec::new();
    for service in inventory().services {
        let path = pinned
            .get(&service.repository)
            .map(|root| root.join("deploy/systemd").join(&service.unit))
            .expect("checked by every_enrolled_service_has_a_pinned_unit");
        let unit = fs::read_to_string(&path).unwrap_or_default();
        for line in target_gaps(&unit) {
            gaps.push(format!(
                "{}: {} lacks `{line}`",
                service.repository, service.unit
            ));
        }
    }
    assert!(gaps.is_empty(), "{}", gaps.join("\n"));
}

#[test]
fn only_its_timer_starts_an_enrolled_timer_unit() {
    let pinned = pinned().into_iter().collect::<BTreeMap<_, _>>();
    let inventory = inventory();
    let mut gaps = Vec::new();
    for entry in &inventory.timer_units {
        let service = inventory.service_of(entry);
        let systemd = pinned
            .get(&service.repository)
            .expect("checked by every_enrolled_service_has_a_pinned_unit")
            .join("deploy/systemd");
        let read = |name: &str| fs::read_to_string(systemd.join(name)).unwrap_or_default();
        gaps.extend(timer_gaps(
            entry,
            service,
            &read(&entry.unit),
            &read(&entry.timer),
        ));
    }
    assert!(gaps.is_empty(), "{}", gaps.join("\n"));
}

#[test]
fn every_installed_unit_finds_its_accounts_and_paths_on_the_host() {
    let pinned = pinned().into_iter().collect::<BTreeMap<_, _>>();
    let inventory = inventory();
    let host = fs::read_to_string(workspace_root().join(HOST)).expect("host.yml is readable");
    let (accounts, paths) = created_on_the_host(&host, &inventory.nats_identities, &pinned);
    let units = inventory
        .services
        .iter()
        .map(|service| {
            let waited = service
                .waits_for
                .iter()
                .filter_map(|input| input.file.clone());
            let paths = paths.iter().cloned().chain(waited).collect::<BTreeSet<_>>();
            (&service.repository, &service.unit, paths)
        })
        .chain(
            inventory
                .template_units
                .iter()
                .map(|template| (&template.repository, &template.unit, paths.clone())),
        )
        .chain(inventory.timer_units.iter().map(|entry| {
            let repository = &inventory.service_of(entry).repository;
            (repository, &entry.unit, paths.clone())
        }));
    let mut gaps = Vec::new();
    for (repository, unit, paths) in units {
        let path = pinned
            .get(repository)
            .map(|root| root.join("deploy/systemd").join(unit))
            .expect("checked by every_enrolled_service_has_a_pinned_unit");
        let text = fs::read_to_string(&path).unwrap_or_default();
        for gap in start_gaps(&text, &accounts, &paths) {
            gaps.push(format!(
                "{repository}: {unit} has {gap}, which {HOST} does not create"
            ));
        }
    }
    assert!(gaps.is_empty(), "{}", gaps.join("\n"));
}

#[test]
fn no_listener_is_open_to_the_network_of_the_host() {
    let pinned = pinned().into_iter().collect::<BTreeMap<_, _>>();
    let mut open = Vec::new();
    for service in inventory().services {
        let root = pinned
            .get(&service.repository)
            .expect("checked by every_enrolled_service_has_a_pinned_unit");
        let read = |path: PathBuf| fs::read_to_string(path).unwrap_or_default();
        for listener in open_listeners(
            &read(root.join(&service.config_example)),
            &service.settings,
            &read(root.join("deploy/systemd").join(&service.unit)),
        ) {
            open.push(format!("{}: {listener}", service.name));
        }
    }
    assert!(open.is_empty(), "{}", open.join("\n"));
}

#[test]
fn the_monitoring_stack_listens_on_loopback_only_and_its_images_are_pinned() {
    let compose = fs::read_to_string(workspace_root().join(ANSIBLE).join(MONITORING_COMPOSE))
        .expect("the compose file");
    let opened = open_containers(&compose);
    assert!(opened.is_empty(), "{}", opened.join("\n"));
    let host = fs::read_to_string(workspace_root().join(HOST)).expect("host.yml");
    let loose = unpinned_images(&host);
    assert!(loose.is_empty(), "{}", loose.join("\n"));
}

#[test]
fn a_container_is_reported_for_a_listener_and_an_image_for_a_tag_alone() {
    let compose = "  a:\n    command:\n      - -httpListenAddr=:1\n      - --web.listen-address=127.0.0.1:2\n      - --cluster.listen-address=\n  b:\n    ports:\n";
    assert_eq!(open_containers(compose), ["-httpListenAddr=:1", "ports:"]);
    let digest = "0".repeat(64);
    let host = format!("a_image: \"a:1@sha256:{digest}\"\nb_image: \"b:1\"\nc: d\n");
    assert_eq!(unpinned_images(&host), ["b_image: \"b:1\""]);
}

#[test]
fn a_listener_is_open_until_its_value_or_its_unit_closes_it() {
    let example = "RATATOSKR__ADMIN__BIND=0.0.0.0:1\nRATATOSKR__API__BIND=127.0.0.1:2\n";
    let none = BTreeMap::new();
    let loopback = BTreeMap::from([(
        "RATATOSKR__ADMIN__BIND".to_owned(),
        "127.0.0.1:1".to_owned(),
    )]);
    let filtered = "[Service]\nIPAddressDeny=any\nIPAddressAllow=localhost\n";
    assert_eq!(
        open_listeners(example, &none, "[Service]\n"),
        ["RATATOSKR__ADMIN__BIND=0.0.0.0:1"]
    );
    let closed: [&str; 0] = [];
    assert_eq!(open_listeners(example, &loopback, "[Service]\n"), closed);
    assert_eq!(open_listeners(example, &none, filtered), closed);
}

#[test]
fn every_enrolled_service_reads_its_bus_seed() {
    let pinned = pinned().into_iter().collect::<BTreeMap<_, _>>();
    let inventory = inventory();
    let mut gaps = Vec::new();
    for service in &inventory.services {
        let root = pinned
            .get(&service.repository)
            .expect("checked by every_enrolled_service_has_a_pinned_unit");
        let example = fs::read_to_string(root.join(&service.config_example)).unwrap_or_default();
        let unit =
            fs::read_to_string(root.join("deploy/systemd").join(&service.unit)).unwrap_or_default();
        for seed in unreadable_seeds(&example, &unit, &inventory.nats_identities) {
            gaps.push(format!(
                "{}: {} is not in the group that {SERVICES} gives the seed of {seed}",
                service.name, service.unit
            ));
        }
    }
    assert!(gaps.is_empty(), "{}", gaps.join("\n"));
}

#[test]
fn a_seed_is_reported_when_its_group_is_not_one_of_the_unit() {
    let unit = "[Service]\nUser=ratatoskr-notes\nGroup=ratatoskr-notes\n\
                SupplementaryGroups=ratatoskr ratatoskr-notes-trees\n";
    let example = "# A=/etc/ratatoskr/other.nkey\nSEED=/etc/ratatoskr/notes.nkey\n";
    let owned_by = |group: &str| {
        vec![NatsIdentity {
            identity: "notes".to_owned(),
            group: group.to_owned(),
        }]
    };
    let seed = ["SEED=/etc/ratatoskr/notes.nkey"];
    assert_eq!(unreadable_seeds(example, unit, &owned_by("root")), seed);
    assert_eq!(unreadable_seeds(example, unit, &[]), seed);
    assert_eq!(
        unreadable_seeds(example, unit, &owned_by("ratatoskr-notes")),
        Vec::<String>::new()
    );
}

#[test]
fn a_unit_is_reported_for_each_account_and_path_that_the_host_lacks() {
    let names = |names: &[&str]| names.iter().map(|name| (*name).to_owned()).collect();
    let unit = "[Service]\nUser=ratatoskr-edge\nGroup=ratatoskr-edge\n\
                SupplementaryGroups=ratatoskr ratatoskr-files\n\
                ReadWritePaths=/data/edge -/data/optional /data/%i\nReadOnlyPaths=/etc/edge.nkey\n";
    assert_eq!(
        start_gaps(
            unit,
            &names(&["ratatoskr-edge", "ratatoskr"]),
            &names(&["/data/edge"])
        ),
        [
            "SupplementaryGroups=ratatoskr-files",
            "ReadOnlyPaths=/etc/edge.nkey"
        ]
    );
}

#[test]
fn every_pinned_role_file_is_provisioned() {
    let listed = inventory()
        .database_roles
        .into_iter()
        .map(|role| (role.repository, role.role))
        .collect::<BTreeSet<_>>();
    let mut shipped = BTreeSet::new();
    let mut wrong = Vec::new();
    for (id, root) in pinned() {
        let path = root.join("deploy/postgres/role.sql");
        let Ok(sql) = fs::read_to_string(&path) else {
            continue;
        };
        match created_role(&sql) {
            Some(role) => {
                shipped.insert((id, role));
            }
            None => wrong.push(format!("{id}: deploy/postgres/role.sql creates no role")),
        }
    }
    for missing in shipped.difference(&listed) {
        wrong.push(format!(
            "{}: role {} is shipped and not provisioned",
            missing.0, missing.1
        ));
    }
    for extra in listed.difference(&shipped) {
        wrong.push(format!(
            "{}: role {} is provisioned and no role.sql creates it",
            extra.0, extra.1
        ));
    }
    assert!(wrong.is_empty(), "{}", wrong.join("\n"));
}

#[test]
fn the_ansible_tree_holds_no_child_deploy_file_or_plain_secret() {
    let root = workspace_root().join(ANSIBLE);
    let mut files = Vec::new();
    walk(&root, &root, &mut files);
    assert!(!files.is_empty(), "{ANSIBLE} holds no files");

    let own_name = OWN_UNIT.rsplit('/').next();
    let mut findings = Vec::new();
    let mut child = BTreeMap::new();
    for (id, checkout) in pinned() {
        for (path, text) in tracked_files(&checkout, "deploy") {
            if path.rsplit('/').next() == own_name {
                findings.push(format!("{id}/{path}: has the name of {OWN_UNIT}"));
            }
            if text.len() >= 64 {
                child.insert(text, format!("{id}/{path}"));
            }
        }
    }

    for (relative, text) in &files {
        if let Some(finding) = tree_finding(relative, text) {
            findings.push(finding);
        }
        if let Some(owner) = child.get(text) {
            findings.push(format!("{relative}: a copy of {owner}"));
        }
    }
    assert!(findings.is_empty(), "{}", findings.join("\n"));
}

#[test]
fn a_template_unit_enrols_only_as_a_template_and_a_plain_unit_only_as_a_service() {
    let edge = ("platform", "ratatoskr-edge.service");
    let cleanup = ("notes", "ratatoskr-notes-cleanup@.service");
    let shipped = [edge, cleanup];
    let not_enrolled = |id: &str, unit: &str| {
        format!("{id}: deploy/systemd/{unit} ships and is not enrolled in {SERVICES}")
    };

    assert_eq!(
        enrolment_findings(&[edge], &[cleanup], &[], &shipped),
        Vec::<String>::new()
    );
    assert_eq!(
        enrolment_findings(&[edge, cleanup], &[], &[], &shipped),
        vec![
            not_enrolled(cleanup.0, cleanup.1),
            "notes: ratatoskr-notes-cleanup@.service is a template unit and is listed in \
             ratatoskr_services; list it in ratatoskr_template_units"
                .to_owned(),
        ]
    );
    assert_eq!(
        enrolment_findings(&[], &[edge, cleanup], &[], &shipped),
        vec![
            not_enrolled(edge.0, edge.1),
            "platform: ratatoskr-edge.service is not a template unit and is listed in \
             ratatoskr_template_units; list it in ratatoskr_services"
                .to_owned(),
        ]
    );
    assert_eq!(
        enrolment_findings(
            &[edge],
            &[cleanup, ("notes", "ratatoskr-notes-sync@.service")],
            &[],
            &shipped
        ),
        vec![
            "notes: ratatoskr-notes-sync@.service is listed in ratatoskr_template_units and the \
             pinned repository does not ship it"
                .to_owned()
        ]
    );
}

#[test]
fn a_unit_of_a_timer_enrols_with_its_timer_and_not_as_a_service() {
    let main = ("x", "ratatoskr-x.service");
    let sync = ("x", "ratatoskr-x-bookmarks.service");
    let shipped = [main, sync];
    let findings = |services: &[(&str, &str)], timers: &[(&str, &str)]| {
        enrolment_findings(services, &[], timers, &shipped)
    };
    assert_eq!(findings(&[main], &[sync]), Vec::<String>::new());
    assert_eq!(
        findings(&[main, sync], &[sync]),
        [
            "x: ratatoskr-x-bookmarks.service is listed in ratatoskr_timer_units and in \
          ratatoskr_services"
        ]
    );
    assert_eq!(
        findings(&[main], &[sync, ("x", "ratatoskr-x-gone.service")]),
        [
            "x: ratatoskr-x-gone.service is listed in ratatoskr_timer_units and the pinned \
          repository ships no such plain unit"
        ]
    );
}

#[test]
fn a_unit_that_something_else_than_its_timer_starts_is_reported() {
    let entry = TimerUnit {
        service: "x".to_owned(),
        unit: "ratatoskr-x-bookmarks.service".to_owned(),
        timer: "ratatoskr-x-bookmarks.timer".to_owned(),
        binary: "ratatoskr-x-bookmarks".to_owned(),
    };
    let service = Service {
        name: "x".to_owned(),
        repository: "x".to_owned(),
        unit: "ratatoskr-x.service".to_owned(),
        binary: "ratatoskr-x".to_owned(),
        user: "ratatoskr-x".to_owned(),
        config: "/etc/ratatoskr/x.conf".to_owned(),
        config_example: "deploy/systemd/x.conf.example".to_owned(),
        settings: BTreeMap::new(),
        waits_for: Vec::new(),
        files: Vec::new(),
    };
    let unit = "[Service]\nType=oneshot\nUser=ratatoskr-x\nEnvironmentFile=/etc/ratatoskr/x.conf\n\
                ExecStart=/usr/local/bin/ratatoskr-x-bookmarks sync\n";
    let timer = "[Timer]\nOnCalendar=daily\n[Install]\nWantedBy=timers.target\n";
    assert_eq!(
        timer_gaps(&entry, &service, unit, timer),
        Vec::<String>::new()
    );
    assert_eq!(
        timer_gaps(
            &entry,
            &service,
            &format!("{unit}[Install]\nWantedBy=ratatoskr.target\n"),
            "[Timer]\nOnCalendar=daily\nUnit=other.service\n"
        ),
        [
            "ratatoskr-x-bookmarks.service has `WantedBy=`, so a target starts it",
            "ratatoskr-x-bookmarks.timer does not start ratatoskr-x-bookmarks.service",
            "ratatoskr-x-bookmarks.timer lacks `WantedBy=timers.target`"
        ]
    );
    assert_eq!(
        timer_gaps(&entry, &service, "", timer),
        [
            "ratatoskr-x-bookmarks.service lacks `Type=oneshot`",
            "ratatoskr-x-bookmarks.service lacks `User=ratatoskr-x`",
            "ratatoskr-x-bookmarks.service lacks `EnvironmentFile=/etc/ratatoskr/x.conf`",
            "ratatoskr-x-bookmarks.service does not start ratatoskr-x-bookmarks"
        ]
    );
}

#[test]
fn every_template_unit_manager_is_a_host_user() {
    let path = workspace_root().join(HOST);
    let host = fs::read_to_string(&path)
        .unwrap_or_else(|error| panic!("{} must exist: {error}", path.display()));
    let users = host_users(&host);
    assert!(!users.is_empty(), "{HOST} lists no ratatoskr_users");
    let inventory = inventory();
    let templates = inventory
        .template_units
        .iter()
        .map(|template| (template.unit.as_str(), template.manager.as_str()))
        .collect::<Vec<_>>();
    let findings = unknown_managers(&templates, &users);
    assert!(findings.is_empty(), "{}", findings.join("\n"));
}

#[test]
fn a_template_unit_manager_that_is_not_a_host_user_is_caught() {
    let host = "ratatoskr_groups:\n  - {name: ratatoskr}\n\nratatoskr_users:\n\
                  - {name: ratatoskr-edge, groups: [ratatoskr]}\n\
                  # A comment between entries.\n\
                  - {name: ratatoskr-notes, groups: [ratatoskr]}\n\n\
                ratatoskr_directories:\n  - {path: /etc/ratatoskr, owner: root}\n";
    let users = host_users(host);
    assert_eq!(users, vec!["ratatoskr-edge", "ratatoskr-notes"]);
    assert_eq!(
        unknown_managers(
            &[("ratatoskr-notes-cleanup@.service", "ratatoskr-notes")],
            &users
        ),
        Vec::<String>::new()
    );
    assert_eq!(
        unknown_managers(
            &[("ratatoskr-notes-cleanup@.service", "ratatoskr-note")],
            &users
        ),
        vec![
            "ratatoskr-notes-cleanup@.service: manager ratatoskr-note is not in ratatoskr_users \
             of deploy/ansible/group_vars/all/host.yml"
                .to_owned()
        ]
    );
}

#[test]
fn the_checks_catch_what_they_claim_to() {
    let unit = "[Unit]\nPartOf=ratatoskr.target\n[Service]\nExecStart=-/usr/local/bin/svc --x\n";
    assert_eq!(exec_start_binary(unit).as_deref(), Some("svc"));
    assert_eq!(target_gaps(unit), vec!["WantedBy=ratatoskr.target"]);
    assert_eq!(
        created_role("do $$ begin\n  create role ratatoskr_x login;\nend $$;").as_deref(),
        Some("ratatoskr_x")
    );
    assert!(tree_finding("roles/x/files/ratatoskr-edge.service", "").is_some());
    assert!(tree_finding(OWN_UNIT, "").is_none());
    assert!(tree_finding("roles/x/files/ratatoskr-readiness.service", "").is_some());
    assert!(tree_finding("files/role.sql", "").is_some());
    assert!(tree_finding("inventories/production/secrets.vault.yml", "token: x").is_some());
    assert!(
        tree_finding(
            "inventories/production/secrets.vault.yml",
            "$ANSIBLE_VAULT;1.1;AES256\n6162"
        )
        .is_none()
    );
    let seed = format!("SU{}", "A".repeat(56));
    assert!(tree_finding("group_vars/all/x.yml", &format!("seed: \"{seed}\"\n")).is_none());
    assert!(tree_finding("group_vars/all/x.yml", &format!("{seed}\n")).is_some());
    assert!(tree_finding("files/key", "-----BEGIN PRIVATE KEY-----\n").is_some());
    assert!(tree_finding("roles/host/tasks/main.yml", "- name: users\n").is_none());
}
