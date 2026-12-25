//! The program and the alert rules that the `monitoring` role installs on the host.
//!
//! The collector of the host is a container, and the operator listeners of most services are on
//! loopback, so `ratatoskr-readiness.py` asks them and answers one scrape. This test starts it
//! against stand-ins and reads the answer. The rules are read as text, like in `alert_rules.rs`:
//! nothing evaluates them here.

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
    let listener = TcpListener::bind((Ipv4Addr::LOCALHOST, 0)).expect("bind a stand-in");
    let port = listener.local_addr().expect("its address").port();
    thread::spawn(move || {
        for stream in listener.incoming().flatten() {
            thread::spawn(move || answer(stream, status));
        }
    });
    port
}

fn answer(mut stream: TcpStream, status: &str) {
    let mut request = [0_u8; 1024];
    let _ = stream.read(&mut request);
    let head = String::from_utf8_lossy(&request);
    // Another path is a mistake of the caller, so it must not look like a ready service.
    let status = if head.starts_with("GET /ready ") {
        status
    } else {
        "404 Not Found"
    };
    let _ = write!(
        stream,
        "HTTP/1.1 {status}\r\ncontent-length: 2\r\nconnection: close\r\n\r\n{{}}"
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
        let config = std::env::temp_dir().join(format!(
            "ratatoskr-readiness-{}-{name}.json",
            std::process::id()
        ));
        let services = services
            .iter()
            .map(|(name, port)| serde_json::json!({"name": name, "port": port, "path": "/ready"}))
            .collect::<Vec<_>>();
        let document = serde_json::json!({
            "listen": ["127.0.0.1", 0],
            "services": services,
            "volumes": ["/"],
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
        "ratatoskr_service_ready{service=\"good\"} 1",
        "ratatoskr_service_ready{service=\"starting\"} 0",
        "ratatoskr_service_ready{service=\"stopped\"} 0",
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
        let line = format!("ratatoskr_service_ready{{service=\"{service}\"}} {ready}");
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
fn the_alerts_use_the_series_of_the_program_and_also_see_its_absence() {
    let read = |name: &str| {
        fs::read_to_string(workspace_root().join(FILES).join(name))
            .unwrap_or_else(|error| panic!("cannot read {name}: {error}"))
    };
    let (rules, program) = (
        read("ratatoskr-host-alerts.rules.yml"),
        read("ratatoskr-readiness.py"),
    );
    let blocks = rules.split("- alert:").skip(1).collect::<Vec<_>>();
    assert_eq!(blocks.len(), 3, "{rules}");
    for block in &blocks {
        for key in ["for:", "severity:", "summary:", "description:"] {
            assert!(block.contains(key), "no `{key}` in:\n{block}");
        }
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
