#!/usr/bin/env bash
# Ratatoskr cloud environment setup (claude.ai/code). Runs as root on Ubuntu 24.04 before the session starts.
# The result is snapshotted, so only toolchains and images go here; per-repo installs (npm ci, cargo fetch) happen in the session.
#
# One copy of this file is uploaded to each cloud environment, with PROFILE changed per environment:
#   all        ratatoskr-all: the workspace and every repository it pins
#   rust       ratatoskr-workspace and every Rust service repository
#   web        ratatoskr-web
#   extension  Node 26 clients: ratatoskr-browser-extension, ratatoskr-obsidian-plugin, ratatoskr-site-sdk
#   mobile     ratatoskr-mobile (also set ANDROID_HOME=/opt/android-sdk and JAVA_HOME=/usr/lib/jvm/java-25-openjdk-amd64 in the environment)
#   swift      ratatoskr-export-agent
# Network access is Limited with package managers on, plus the domains each profile downloads from:
#   rust: sh.rustup.rs static.rust-lang.org *.githubusercontent.com *.docker.io production.cloudflare.docker.com
#   web: cdn.playwright.dev playwright.download.prss.microsoft.com
#   mobile: dl.google.com maven.google.com services.gradle.org plugins.gradle.org maven-central.storage-download.googleapis.com
#   all: the union of the above
# A change to this file reaches an environment only when it is uploaded there again.
set -uo pipefail
PROFILE=all # all | rust | web | extension | mobile | swift
export DEBIAN_FRONTEND=noninteractive
log() { echo "[ratatoskr-setup] $*"; }
try() { "$@" || log "WARN: failed: $*"; }

rust() {
  if ! command -v rustup >/dev/null; then
    curl -sSf https://sh.rustup.rs | sh -s -- -y --profile minimal --default-toolchain none
  fi
  # shellcheck disable=SC1091
  . "$HOME/.cargo/env"
  rustup toolchain install 1.100.1 --profile minimal -c rustfmt -c clippy
  rustup default 1.100.1
  # Prebuilt binary: `cargo install` would blow the ~5 min snapshot budget.
  # Split into variables: the environment API rejects a setup script with a line over 200 characters.
  local deny=cargo-deny-0.22.3-x86_64-unknown-linux-musl
  local url=https://github.com/EmbarkStudios/cargo-deny/releases/download/0.22.3/$deny.tar.gz
  try bash -c "curl -sSfL $url | tar -xz --strip-components=1 -C /usr/local/bin $deny/cargo-deny"
}

# PostgreSQL 17 and NATS as the repos' compose.yaml and CI use them; images are kept in the snapshot.
services() {
  if ! docker info >/dev/null 2>&1; then
    (dockerd >/var/log/dockerd.log 2>&1 &)
    for _ in $(seq 30); do docker info >/dev/null 2>&1 && break; sleep 1; done
  fi
  try docker pull postgres:17
  try docker pull nats:2.15.4-alpine
}

node26() {
  local dir=node-v26.15.1-linux-x64
  mkdir -p /opt/node26
  try bash -c "curl -sSfL https://nodejs.org/dist/v26.15.1/$dir.tar.xz | tar -xJ --strip-components=1 -C /opt/node26"
}

playwright() { try npx -y playwright@1.66.1 install --with-deps chromium; }

mobile() {
  # The versions follow ratatoskr-mobile: DEVELOPMENT.md (Toolchain) and .github/workflows/ci.yml.
  # JDK 25 is JAVA_HOME and the build's toolchain. JDK 21 is the image's default java.
  # Maven Central answers a cold Gradle cache with HTTP 429. This Gradle init script puts Google's mirror in its place
  # and asks Central last: a 429 from Central stops Gradle before it gets to a repository further down the list.
  local mirror=https://maven-central.storage-download.googleapis.com/maven2/ init=$HOME/.gradle/init.d
  if curl -sSf --retry 3 -o /dev/null "${mirror}junit/junit/4.13.2/junit-4.13.2.pom" && mkdir -p "$init"; then
    echo "fun Settings.repos() = listOf(pluginManagement.repositories, dependencyResolutionManagement.repositories)
beforeSettings { repos().forEach { it.withType<MavenArtifactRepository>().all { if (\"repo.maven.apache.org\" in \"\$url\") setUrl(\"$mirror\") } } }
settingsEvaluated { repos().forEach { it.maven(\"https://repo1.maven.org/maven2/\") } }" >"$init/maven-central-mirror.init.gradle.kts"
  else log "WARN: failed: the Maven Central mirror is not reachable"; fi
  try apt-get update -qq
  try apt-get install -y -qq openjdk-21-jdk-headless openjdk-25-jdk-headless unzip
  local sdk=/opt/android-sdk
  local manager=$sdk/cmdline-tools/latest/bin/sdkmanager
  if [ ! -x "$manager" ]; then
    mkdir -p "$sdk/cmdline-tools"
    try curl -sSfL --retry 5 --retry-all-errors -o /tmp/cmdline.zip https://dl.google.com/android/repository/commandlinetools-linux-17093898_latest.zip
    try unzip -q /tmp/cmdline.zip -d "$sdk/cmdline-tools"
    try mv "$sdk/cmdline-tools/cmdline-tools" "$sdk/cmdline-tools/latest"
    rm -f /tmp/cmdline.zip
  fi
  yes | "$manager" --sdk_root="$sdk" --licenses >/dev/null
  # sdkmanager exits 0 for a package it did not install, so look at the disk. A rerun fetches what is missing.
  for _ in 1 2 3; do
    "$manager" --sdk_root="$sdk" "platform-tools" "platforms;android-37.2" "build-tools;36.0.0"
    [ -x "$sdk/platform-tools/adb" ] && [ -f "$sdk/platforms/android-37.2/android.jar" ] &&
      [ -x "$sdk/build-tools/36.0.0/aapt2" ] && return
    sleep 5
  done
  log "WARN: failed: the Android SDK packages are incomplete"
}

log "profile=$PROFILE"
case "$PROFILE" in
  all)       rust; services; node26; playwright; mobile ;;
  rust)      rust; services ;;
  web)       playwright ;;
  extension) node26 ;; # the image has Node 24 at the newest; put /opt/node26/bin first on PATH
  mobile)    mobile ;;
  swift)     : ;; # export-agent targets macOS 14 only; it cannot be built on Linux
  *)         log "unknown profile $PROFILE"; exit 1 ;;
esac
log "done"
