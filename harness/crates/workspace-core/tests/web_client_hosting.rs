//! The web client behind nginx: one origin for the pages and for Edge
//! (`docs/specs/web-client-hosting.md`).
//!
//! The Molecule scenario checks the running nginx. These tests check what it cannot see: that the
//! committed files agree with the port table, with the pinned Platform and with the pinned client.
#![allow(dead_code, clippy::expect_used, clippy::panic)]

#[path = "support/binds.rs"]
mod binds;
#[path = "support/checkout.rs"]
mod checkout;

use checkout::{committed_manifest, repository_root, workspace_root};
use std::fs;
use std::path::PathBuf;

const BEGIN: &str = "# BEGIN ratatoskr-web";
const END: &str = "# END ratatoskr-web";

fn site() -> String {
    let path = workspace_root().join("deploy/ansible/roles/web_client/files/ratatoskr-web.conf");
    fs::read_to_string(path).expect("the site file of the web client exists")
}

/// The values of a directive, in the order of the file. A comment holds no directive.
fn directives(config: &str, name: &str) -> Vec<String> {
    config
        .lines()
        .map(str::trim)
        .filter_map(|line| line.strip_prefix(name))
        .filter(|rest| rest.starts_with(' '))
        .filter_map(|rest| rest.trim().strip_suffix(';'))
        .map(str::to_owned)
        .collect()
}

fn root_of(id: &str) -> PathBuf {
    let manifest = committed_manifest();
    let repository = manifest
        .repositories()
        .iter()
        .find(|repository| repository.id == id)
        .unwrap_or_else(|| panic!("workspace.toml has the repository `{id}`"));
    repository_root(repository)
}

/// The value of a key in Edge's own deploy example.
fn edge_example(key: &str) -> String {
    let path = root_of("platform").join("deploy/systemd/edge.conf.example");
    fs::read_to_string(&path)
        .unwrap_or_else(|error| panic!("{}: {error}", path.display()))
        .lines()
        .find_map(|line| line.strip_prefix(key)?.strip_prefix('='))
        .unwrap_or_else(|| panic!("{} sets {key}", path.display()))
        .to_owned()
}

#[test]
fn the_site_listens_on_loopback_alone_and_on_an_allocated_port() {
    let listen = directives(&site(), "listen");
    assert_eq!(listen, ["127.0.0.1:8184"], "nginx has one listener");

    let document = fs::read_to_string(workspace_root().join("docs/DEPLOYMENT_TARGET.md"))
        .expect("docs/DEPLOYMENT_TARGET.md exists");
    let ports = document
        .split_once("\n## Ports\n")
        .and_then(|(_, rest)| rest.split_once("\n## "))
        .expect("the document has a section `## Ports`")
        .0;
    let row = ports
        .lines()
        .find(|line| line.starts_with("| 8184 |"))
        .expect("the port table allocates 8184");
    assert!(row.contains("nginx"), "8184 belongs to nginx: {row}");
}

#[test]
fn the_api_goes_to_edge_and_edge_ends_a_request_first() {
    let site = site();
    assert_eq!(
        directives(&site, "proxy_pass"),
        [format!(
            "http://{}",
            edge_example("RATATOSKR__PUBLIC__BIND")
        )],
        "nginx reaches the public listener of Edge and nothing else"
    );

    let edge: u64 = edge_example("RATATOSKR__PUBLIC__REQUEST_TIMEOUT_SECONDS")
        .parse()
        .expect("Edge's request timeout is a number of seconds");
    for name in ["proxy_read_timeout", "proxy_send_timeout"] {
        let values = directives(&site, name);
        let [value] = values.as_slice() else {
            panic!("the site sets {name} once: {values:?}");
        };
        let seconds: u64 = value
            .strip_suffix('s')
            .and_then(|value| value.parse().ok())
            .unwrap_or_else(|| panic!("{name} is a number of seconds: {value}"));
        assert!(
            seconds > edge,
            "{name} is {seconds} s and Edge allows {edge} s, so nginx would cut an allowed request"
        );
    }
}

#[test]
fn every_page_gets_the_headers_that_the_pinned_client_ships() {
    let headers = root_of("web").join("deploy/nginx/security-headers.conf");
    let headers = fs::read_to_string(&headers)
        .unwrap_or_else(|error| panic!("{}: {error}", headers.display()));
    let sent = directives(&headers, "add_header");
    for name in ["Content-Security-Policy", "X-Frame-Options"] {
        assert!(
            sent.iter()
                .any(|header| header.starts_with(name) && header.ends_with("always")),
            "the client's header file sends {name} with every answer: {sent:?}"
        );
    }

    // A `location` with an `add_header` of its own inherits none, so each one that sends a file has
    // to include the headers itself.
    let site = site();
    let served = site
        .split("\n    location ")
        .skip(1)
        .filter(|location| location.contains("try_files "))
        .collect::<Vec<_>>();
    assert_eq!(served.len(), 2, "the assets and the pages");
    for location in served {
        assert_eq!(
            directives(location, "include"),
            ["/etc/nginx/snippets/ratatoskr-web-security-headers.conf"],
            "a location that sends a file includes the security headers"
        );
    }
}

fn tunnel_block(hostname: &str) -> String {
    // Render the committed Jinja template with the same engine that Ansible uses.
    let templates = workspace_root().join("deploy/ansible/roles/web_client/templates");
    let output = std::process::Command::new("python3")
        .args([
            "-c",
            "import sys; from jinja2 import Environment, FileSystemLoader; \
             e = Environment(loader=FileSystemLoader(sys.argv[1])); \
             print(e.get_template('web-ingress.j2').render(ratatoskr_web_hostname=sys.argv[2]))",
            templates.to_str().expect("UTF-8 path"),
            hostname,
        ])
        .output()
        .expect("python3 starts");
    assert!(
        output.status.success(),
        "the tunnel template must render: {}",
        String::from_utf8_lossy(&output.stderr)
    );
    String::from_utf8(output.stdout).expect("the template is UTF-8")
}

#[test]
fn the_tunnel_has_one_rule_for_the_client_and_it_reaches_the_listener_of_the_site() {
    let block = tunnel_block("read.example.test");
    let rules = block
        .split_once(BEGIN)
        .and_then(|(_, rest)| rest.split_once(END))
        .expect("the block has its two markers")
        .0;
    let listener = directives(&site(), "listen").concat();
    assert_eq!(
        rules.trim_matches('\n'),
        format!("  - hostname: read.example.test\n    service: http://{listener}"),
        "one rule, in the indentation of the list `ingress`"
    );
}

#[test]
fn edge_and_telegram_name_the_same_origin_as_the_tunnel() {
    let services =
        fs::read_to_string(workspace_root().join("deploy/ansible/group_vars/all/services.json"))
            .expect("services.json exists");
    for (key, value, services_with_it) in [
        (
            "RATATOSKR__IDENTITY__WEB_ORIGIN",
            "https://{{ ratatoskr_web_hostname }}",
            1,
        ),
        (
            "RATATOSKR__IDENTITY__PASSKEY_RP_ID",
            "{{ ratatoskr_web_hostname }}",
            1,
        ),
        // The webhook and the dispatcher of the bot both put the button under an analysis.
        (
            "RATATOSKR__PLATFORM__WEB_BASE_URL",
            "https://{{ ratatoskr_web_hostname }}",
            2,
        ),
    ] {
        assert_eq!(
            services.matches(&format!("\"{key}\": \"{value}\"")).count(),
            services_with_it,
            "services.json sets {key} from the hostname of the tunnel"
        );
        assert_eq!(
            services.matches(&format!("\"{key}\"")).count(),
            services_with_it,
            "no service gets another value of {key}"
        );
    }
}

#[test]
fn a_directive_in_a_comment_does_not_count() {
    let config = "# listen 1;\nserver {\n    listen 127.0.0.1:1;\n    listening 2;\n}\n";
    assert_eq!(directives(config, "listen"), ["127.0.0.1:1"]);
}
