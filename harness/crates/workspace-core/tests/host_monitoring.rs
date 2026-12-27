//! The program and the alert rules that the `monitoring` role installs on the host.
//!
//! `ratatoskr-readiness.py` asks every service whether it is ready and answers one scrape. This test
//! starts it against stand-ins and reads the answer. The rules are read as text, like in
//! `alert_rules.rs`: `vmalert-tool` evaluates them in the `molecule` job.

#![allow(dead_code, clippy::expect_used, clippy::panic)]

#[path = "support/checkout.rs"]
mod checkout;

use checkout::workspace_root;
use std::fs;
use std::io::{Read, Write};
use std::net::{Ipv4Addr, TcpListener, TcpStream};
use std::path::PathBuf;
use std::process::{Child, Command, Stdio};
use std::thread;
use std::time::{Duration, Instant};

const FILES: &str = "deploy/ansible/roles/monitoring/files";
const PATIENCE: Duration = Duration::from_secs(20);

/// A service that answers every request with `status` and a body that names no metric.
fn stand_in(status: &'static str) -> u16 {
    answering("/ready", status, "{}")
}

/// A listener that answers `path` with `status` and `body`, and every other path with 404.
fn answering(path: &'static str, status: &'static str, body: &'static str) -> u16 {
    let listener = TcpListener::bind((Ipv4Addr::LOCALHOST, 0)).expect("bind a stand-in");
    let port = listener.local_addr().expect("its address").port();
    thread::spawn(move || {
        for stream in listener.incoming().flatten() {
            thread::spawn(move || answer(stream, path, status, body));
        }
    });
    port
}

fn answer(mut stream: TcpStream, path: &str, status: &str, body: &str) {
    let mut request = [0_u8; 1024];
    let _ = stream.read(&mut request);
    let head = String::from_utf8_lossy(&request);
    // Another path is a mistake of the caller, so it must not look like a ready service.
    let status = if head.starts_with(&format!("GET {path} ")) {
        status
    } else {
        "404 Not Found"
    };
    let _ = write!(
        stream,
        "HTTP/1.1 {status}\r\ncontent-length: {}\r\nconnection: close\r\n\r\n{body}",
        body.len()
    );
}

/// A service that takes the connection and never answers.
fn silent() -> u16 {
    let listener = TcpListener::bind((Ipv4Addr::LOCALHOST, 0)).expect("bind a silent stand-in");
    let port = listener.local_addr().expect("its address").port();
    thread::spawn(move || listener.incoming().flatten().collect::<Vec<_>>());
    port
}

/// The program under test. It listens on a port of its own choice and prints it.
struct Program {
    child: Child,
    port: u16,
    config: PathBuf,
}

impl Program {
    fn start(name: &str, services: &[(&str, u16)]) -> Self {
        let services = services
            .iter()
            .map(|(name, port)| {
                serde_json::json!({
                    "name": name, "look": "look here", "port": port, "path": "/ready"
                })
            })
            .collect::<Vec<_>>();
        Self::configured(name, &services, &[])
    }

    fn configured(
        name: &str,
        services: &[serde_json::Value],
        backups: &[serde_json::Value],
    ) -> Self {
        let config = std::env::temp_dir().join(format!(
            "ratatoskr-readiness-{}-{name}.json",
            std::process::id()
        ));
        let document = serde_json::json!({
            "listen": ["127.0.0.1", 0],
            "services": services,
            "volumes": ["/"],
            "backups": backups,
            "stamps": std::env::temp_dir(),
        });
        fs::write(&config, document.to_string()).expect("write its configuration");
        let mut child = Command::new("python3")
            .arg(workspace_root().join(FILES).join("ratatoskr-readiness.py"))
            .arg(&config)
            .stdout(Stdio::piped())
            .spawn()
            .expect("python3 runs");
        let mut line = String::new();
        let mut stdout = std::io::BufReader::new(child.stdout.take().expect("its stdout"));
        std::io::BufRead::read_line(&mut stdout, &mut line).expect("read its first line");
        let port = line
            .trim()
            .rsplit(':')
            .next()
            .and_then(|port| port.parse().ok())
            .unwrap_or_else(|| panic!("the first line names no port: `{line}`"));
        Self {
            child,
            port,
            config,
        }
    }

    fn get(&self, path: &str) -> String {
        let mut stream =
            TcpStream::connect((Ipv4Addr::LOCALHOST, self.port)).expect("connect to the program");
        stream.set_read_timeout(Some(PATIENCE)).expect("a deadline");
        write!(
            stream,
            "GET {path} HTTP/1.1\r\nhost: x\r\nconnection: close\r\n\r\n"
        )
        .expect("send the request");
        let mut answer = String::new();
        stream.read_to_string(&mut answer).expect("read the answer");
        answer
    }
}

impl Drop for Program {
    fn drop(&mut self) {
        let _ = self.child.kill();
        let _ = self.child.wait();
        let _ = fs::remove_file(&self.config);
    }
}

fn free_port() -> u16 {
    TcpListener::bind((Ipv4Addr::LOCALHOST, 0))
        .and_then(|listener| listener.local_addr())
        .expect("a free port")
        .port()
}

#[test]
fn only_a_service_that_answers_200_is_ready() {
    let program = Program::start(
        "ready",
        &[
            ("good", stand_in("200 OK")),
            ("starting", stand_in("503 Service Unavailable")),
            ("stopped", free_port()),
        ],
    );
    let answer = program.get("/metrics");
    assert!(
        answer.starts_with("HTTP/1.0 200") || answer.starts_with("HTTP/1.1 200"),
        "{answer}"
    );
    for line in [
        "ratatoskr_service_ready{service=\"good\",look=\"look here\"} 1",
        "ratatoskr_service_ready{service=\"starting\",look=\"look here\"} 0",
        "ratatoskr_service_ready{service=\"stopped\",look=\"look here\"} 0",
    ] {
        assert!(
            answer.lines().any(|found| found == line),
            "no `{line}` in:\n{answer}"
        );
    }
}

/// The scrape has a deadline of five seconds, and the services are asked side by side.
#[test]
fn services_that_hang_do_not_take_the_scrape_with_them() {
    let program = Program::start(
        "hang",
        &[
            ("good", stand_in("200 OK")),
            ("one", silent()),
            ("two", silent()),
            ("three", silent()),
        ],
    );
    let begin = Instant::now();
    let answer = program.get("/metrics");
    assert!(
        begin.elapsed() < Duration::from_secs(5),
        "the answer took {:?}",
        begin.elapsed()
    );
    for (service, ready) in [("good", 1), ("one", 0), ("two", 0), ("three", 0)] {
        let line =
            format!("ratatoskr_service_ready{{service=\"{service}\",look=\"look here\"}} {ready}");
        assert!(
            answer.lines().any(|found| found == line),
            "no `{line}` in:\n{answer}"
        );
    }
}

/// The browser worker has no listener. It is ready while its durable has a request for work.
#[test]
fn a_service_without_a_listener_is_ready_while_it_waits_for_work_on_the_bus() {
    let bus = answering(
        "/jsz?streams=true&consumers=true",
        "200 OK",
        r#"{"account_details":[{"stream_detail":[{"consumer_detail":[
            {"name":"waits","num_waiting":1},{"name":"gone"}]}]}]}"#,
    );
    let service = |consumer: &str, port: u16| {
        serde_json::json!({
            "name": consumer, "look": "look here", "port": port, "consumer": consumer
        })
    };
    let program = Program::configured(
        "bus",
        &[
            service("waits", bus),
            service("gone", bus),
            service("unknown", bus),
            service("no-bus", free_port()),
        ],
        &[],
    );
    let answer = program.get("/metrics");
    for (service, ready) in [("waits", 1), ("gone", 0), ("unknown", 0), ("no-bus", 0)] {
        let line =
            format!("ratatoskr_service_ready{{service=\"{service}\",look=\"look here\"}} {ready}");
        assert!(
            answer.lines().any(|found| found == line),
            "no `{line}` in:\n{answer}"
        );
    }
}

/// The unit of a backup touches its file after each success. No file is as bad as a very old one.
#[test]
fn the_last_success_of_each_backup_is_in_the_answer() {
    let done = format!("ratatoskr-stamp-{}.service", std::process::id());
    let stamp = std::env::temp_dir().join(&done);
    fs::File::create(&stamp)
        .and_then(|file| {
            file.set_modified(std::time::UNIX_EPOCH + Duration::from_secs(1_700_000_000))
        })
        .expect("write a stamp");
    let backup = |unit: &str| serde_json::json!({"unit": unit, "max_age_seconds": 93_600});
    let program = Program::configured("backup", &[], &[backup(&done), backup("never.service")]);
    let answer = program.get("/metrics");
    let _ = fs::remove_file(&stamp);
    for line in [
        format!("ratatoskr_backup_last_success_timestamp_seconds{{unit=\"{done}\"}} 1700000000"),
        "ratatoskr_backup_last_success_timestamp_seconds{unit=\"never.service\"} 0".to_owned(),
        format!("ratatoskr_backup_max_age_seconds{{unit=\"{done}\"}} 93600"),
    ] {
        assert!(
            answer.lines().any(|found| found == line),
            "no `{line}` in:\n{answer}"
        );
    }
}

/// The public address of the web client. A name that nobody resolves is not ready and costs no scrape.
#[test]
fn an_address_outside_of_the_host_is_asked_like_a_service() {
    let service = |name: &str, url: String| serde_json::json!({"name": name, "look": "look here", "url": url});
    let port = stand_in("200 OK");
    let program = Program::configured(
        "url",
        &[
            service("good", format!("http://127.0.0.1:{port}/ready")),
            service("wrong", format!("http://127.0.0.1:{port}/other")),
            service("no-name", "https://nobody.invalid/ready".to_owned()),
        ],
        &[],
    );
    let answer = program.get("/metrics");
    for (service, ready) in [("good", 1), ("wrong", 0), ("no-name", 0)] {
        let line =
            format!("ratatoskr_service_ready{{service=\"{service}\",look=\"look here\"}} {ready}");
        assert!(
            answer.lines().any(|found| found == line),
            "no `{line}` in:\n{answer}"
        );
    }
}

#[test]
fn the_space_of_each_volume_is_in_the_answer_and_nothing_else_is_served() {
    let program = Program::start("volume", &[]);
    let answer = program.get("/metrics");
    let value = |name: &str| {
        answer
            .lines()
            .find_map(|line| line.strip_prefix(&format!("{name}{{volume=\"/\"}} ")))
            .and_then(|value| value.parse::<u64>().ok())
            .unwrap_or_else(|| panic!("no {name} in:\n{answer}"))
    };
    let (size, free) = (
        value("ratatoskr_volume_size_bytes"),
        value("ratatoskr_volume_available_bytes"),
    );
    assert!(size > 0 && free <= size, "size={size} free={free}");
    assert!(program.get("/").contains(" 404 "));
}

/// An alert on a series that the program does not export never fires.
#[test]
fn the_alerts_use_the_series_of_the_program_and_each_one_has_a_text() {
    let read = |name: &str| {
        fs::read_to_string(workspace_root().join(FILES).join(name))
            .unwrap_or_else(|error| panic!("cannot read {name}: {error}"))
    };
    let (rules, program) = (
        read("ratatoskr-host-alerts.rules.yml"),
        read("ratatoskr-readiness.py"),
    );
    let messages = read("messages.tmpl");
    let blocks = rules.split("- alert:").skip(1).collect::<Vec<_>>();
    assert_eq!(blocks.len(), 5, "{rules}");
    for block in &blocks {
        for key in ["for:", "severity:"] {
            assert!(block.contains(key), "no `{key}` in:\n{block}");
        }
        let name = block.lines().next().unwrap_or_default().trim();
        let texts = messages.matches(&format!("\"{name}\"")).count();
        assert!(texts >= 2, "{name} needs a summary and a description");
        let expr = block
            .lines()
            .find_map(|line| line.trim().strip_prefix("expr:"))
            .expect("an expression");
        for series in expr
            .split(|c: char| !(c.is_ascii_alphanumeric() || c == '_'))
            .filter(|word| word.starts_with("ratatoskr_"))
        {
            assert!(program.contains(series), "`{series}` is not exported");
        }
    }
    assert!(rules.contains("absent(ratatoskr_service_ready)"));
}
