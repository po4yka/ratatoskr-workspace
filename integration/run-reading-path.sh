#!/usr/bin/env bash
# The reading path: a page is captured, analysed, found, announced by the bot and read in the browser.
# Platform, Knowledge, the Extractor, Telegram and the web client are real. The web site, the model
# provider and the Bot API are fakes. integration/README.md says what this proves and what it does not.
set -euo pipefail
umask 077

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
profile="$root/integration/compose/reading-path.yaml"
namespace=${RATATOSKR_TASK_NAMESPACE:?set a unique task namespace}
[[ "$namespace" =~ ^[a-z0-9][a-z0-9-]{0,30}$ ]] || { printf 'Invalid namespace\n' >&2; exit 2; }
project="ratatoskr-$namespace"
if [[ ${1:-} == --teardown-plan ]]; then
  printf 'docker compose --project-name %s --file %s down --volumes --remove-orphans\n' "$project" "$profile"
  exit 0
fi

evidence=${RATATOSKR_EVIDENCE_DIR:-"$root/evidence/$namespace"}
mkdir -p "$evidence"
# A failed rerun must not keep an earlier success.
rm -f -- "$evidence/result.json" "$evidence/checks.json" "$evidence/inputs.txt"

repositories=(PLATFORM KNOWLEDGE EXTRACTOR TELEGRAM WEB)
boundary=published-clean
check_sources() {
  local repo context_var revision_var context revision
  for repo in "${repositories[@]}"; do
    context_var=RATATOSKR_${repo}_CONTEXT
    revision_var=RATATOSKR_${repo}_REVISION
    context=${!context_var:?set the checkout}
    revision=${!revision_var:?set the exact revision}
    [[ $(git -C "$context" rev-parse HEAD) == "$revision" ]] || { printf '%s revision mismatch\n' "$repo" >&2; exit 2; }
    [[ -z $(git -C "$context" status --porcelain) ]] || { printf '%s source is dirty\n' "$repo" >&2; exit 2; }
    if ! git -C "$context" merge-base --is-ancestor "$revision" refs/remotes/origin/main; then
      # A run against a revision that is not on main shows what will work. It is no evidence for a pin.
      [[ ${RATATOSKR_ALLOW_UNPUBLISHED:-0} == 1 ]] || { printf '%s revision is not in origin/main\n' "$repo" >&2; exit 2; }
      boundary=unpublished-revision
    fi
  done
}
check_sources

compose() { docker compose --project-name "$project" --file "$profile" "$@"; }
[[ -z $(docker ps --all --filter "label=com.docker.compose.project=$project" --quiet) ]] \
  || { printf 'Project already exists; choose another namespace\n' >&2; exit 2; }

runtime=$(mktemp -d "${TMPDIR:-/tmp}/ratatoskr-$namespace.XXXXXX")
started=0
cleanup() {
  local status=$?
  trap - EXIT INT TERM
  set +e
  if ((started == 1)); then
    compose ps --all >"$evidence/compose-ps.txt" 2>&1
    compose logs --no-color >"$evidence/compose.log" 2>&1
    compose down --volumes --remove-orphans >"$evidence/teardown.log" 2>&1 || status=1
  fi
  rm -rf -- "$runtime"
  if ((status == 0 && started == 1)); then
    mv -- "$evidence/checks.json" "$evidence/result.json" || status=1
  fi
  exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

export RATATOSKR_READING_PATH_RUNTIME_DIR=$runtime
export RATATOSKR_READING_PATH_WEB_DOCKERFILE=${RATATOSKR_READING_PATH_WEB_DOCKERFILE:-"$root/integration/fixtures/reading-path/web.Dockerfile"}
# Knowledge asks for this secret when it consumes documents. No service of this profile serves a README.
RATATOSKR_READING_PATH_UNUSED_README_SECRET=$(openssl rand -hex 24)
export RATATOSKR_READING_PATH_UNUSED_README_SECRET
# Both values are known only after the build and after the network exists. Compose needs one to parse.
export RATATOSKR_READING_PATH_ASSERTION_PUBLIC_KEY=not-generated-yet
export RATATOSKR_READING_PATH_WEB_ORIGIN=https://127.0.0.1

compose config --quiet
if [[ ${1:-} == --validate ]]; then
  printf 'reading path Compose validation: PASS\n'
  exit 0
fi

{
  printf 'workspace %s\n' "$(git -C "$root" rev-parse HEAD)"
  [[ -z $(git -C "$root" status --porcelain) ]] || printf 'workspace source is dirty\n'
  for repo in "${repositories[@]}"; do
    revision_var=RATATOSKR_${repo}_REVISION
    printf '%s %s\n' "$repo" "${!revision_var}"
  done
  printf 'source boundary: %s\n' "$boundary"
  for repo in PLATFORM KNOWLEDGE EXTRACTOR TELEGRAM; do
    dockerfile_var=RATATOSKR_READING_PATH_${repo}_DOCKERFILE
    [[ -z ${!dockerfile_var:-} ]] || printf 'build deviation: %s used another Dockerfile\n' "$repo"
  done
  [[ "$RATATOSKR_READING_PATH_WEB_DOCKERFILE" == "$root"/* ]] || printf 'build deviation: WEB used another Dockerfile\n'
} >"$evidence/inputs.txt"

# The broker runs the authorization that Platform deploys.
# shellcheck source=lib/nats-conf.sh
source "$root/integration/lib/nats-conf.sh"
render_nats_conf "$RATATOSKR_PLATFORM_CONTEXT/deploy/nats/ratatoskr.conf" "$runtime/nats" EDGE KNOWLEDGE EXTRACTOR TELEGRAM

mkdir "$runtime/keys" "$runtime/tls"
printf '700100200:%s\n' "$(openssl rand -hex 20)" >"$runtime/keys/bot-token"
openssl rand -hex 24 >"$runtime/keys/webhook-secret"
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days 2 \
  -subj /CN=127.0.0.1 -addext subjectAltName=IP:127.0.0.1 \
  -keyout "$runtime/tls/key.pem" -out "$runtime/tls/cert.pem" 2>/dev/null

# One build at a time, so that a small machine does not compile four services together.
started=1
for service in platform knowledge extractor telegram-webhook web; do
  compose build "$service"
done

# The signing key comes from the webhook's own command, as the deployment does it.
RATATOSKR_READING_PATH_ASSERTION_PUBLIC_KEY=$(docker run --rm --network none --user "$(id -u):$(id -g)" \
  --volume "$runtime/keys:/keys" "$project-telegram" \
  ratatoskr-telegram-webhook assertion-key generate /keys/telegram-signing-key)
[[ ${#RATATOSKR_READING_PATH_ASSERTION_PUBLIC_KEY} == 44 ]] || { printf 'no assertion key\n' >&2; exit 1; }

# Edge and the bot must know the origin of the web client, so the port has to exist before they start.
compose up --detach --wait network
port() { compose port network "$1" | tail -1 | awk -F: '{print $NF}'; }
RATATOSKR_READING_PATH_WEB_ORIGIN="https://127.0.0.1:$(port 8443)"
compose up --detach --wait --wait-timeout 240

# The owner is admitted by configuration. The second person needs an access row; Platform learns both
# only through the sign-in of the bot.
compose exec -T postgres psql -U postgres -d ratatoskr -v ON_ERROR_STOP=1 -qc \
  "insert into telegram.identities (telegram_user_id, first_name, access_state) values (900700602, 'Synthetic other', 'enabled')"

READING_PATH_WEBHOOK_URL="http://127.0.0.1:$(port 8182)" \
READING_PATH_BOT_URL="http://127.0.0.1:$(port 18080)" \
READING_PATH_MODEL_URL="http://127.0.0.1:$(port 18081)" \
READING_PATH_EVIDENCE_DIR="$evidence" \
  python3 -B "$root/integration/fixtures/reading-path/scenario.py"

check_sources
printf 'reading path runtime: PASS\n'
