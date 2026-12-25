#!/usr/bin/env bash
# Contract test of the reading path profile. It reads the committed files and starts no service; the
# last step checks the synthetic content itself, because the scenario proves nothing with a page that
# is valid UTF-8 or a query that repeats the text.
set -euo pipefail

workspace_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
profile="$workspace_root/integration/compose/reading-path.yaml"
runner="$workspace_root/integration/run-reading-path.sh"
proxy="$workspace_root/integration/nginx/reading-path.conf"
site="$workspace_root/deploy/ansible/roles/web_client/files/ratatoskr-web.conf"
fixtures="$workspace_root/integration/fixtures/reading-path"
scenario="$fixtures/scenario.py"
browser="$fixtures/browser.mjs"

fail() {
  printf 'FAIL: %s\n' "$1" >&2
  exit 1
}

assert_file() {
  [[ -f "$1" ]] || fail "missing $1"
}

assert_contains() {
  rg --quiet --fixed-strings -- "$2" "$1" || fail "$3"
}

service_block() {
  sed -n "/^  $1:\$/,/^  [a-z][a-z-]*:\$/p" "$profile"
}

assert_service_has() {
  service_block "$1" | rg --quiet --fixed-strings -- "$2" || fail "profile service $1 lacks $2"
}

for file in "$profile" "$runner" "$proxy" "$site" "$scenario" "$browser" "$fixtures/content.py" \
  "$fixtures/fakes.py" "$fixtures/web.Dockerfile"; do
  assert_file "$file"
done
[[ -x "$runner" ]] || fail "the runner is not executable"

# profile_declares_inputs_services_and_task_scoped_resources
for input in TASK_NAMESPACE PLATFORM_CONTEXT PLATFORM_REVISION KNOWLEDGE_CONTEXT KNOWLEDGE_REVISION \
  EXTRACTOR_CONTEXT EXTRACTOR_REVISION TELEGRAM_CONTEXT TELEGRAM_REVISION WEB_CONTEXT WEB_REVISION; do
  assert_contains "$profile" "RATATOSKR_${input}:?" "profile does not require $input"
done
for service in network pages postgres nats fake-model fake-bot platform knowledge extractor \
  telegram-webhook telegram-dispatcher web; do
  assert_contains "$profile" "  ${service}:" "profile does not define $service"
done
for service in pages postgres nats fake-model fake-bot platform knowledge extractor telegram-webhook \
  telegram-dispatcher web; do
  assert_service_has "$service" 'healthcheck:'
done
if rg --quiet 'container_name:|external: true|network_mode: host|127\.0\.0\.1:[0-9]+:' "$profile"; then
  fail "profile uses a global Compose resource or a fixed host port"
fi

# The domain listeners accept loopback peers only, so the services share one network namespace. The
# page server stays outside it: the Extractor refuses loopback and private addresses, and must keep
# doing so, so the page server gets an address of its own that counts as public.
for service in postgres nats fake-model fake-bot platform knowledge extractor telegram-webhook \
  telegram-dispatcher web; do
  assert_service_has "$service" 'network_mode: service:network'
done
if service_block pages | rg --quiet --fixed-strings 'network_mode:'; then
  fail "the page server shares the namespace of the services"
fi
assert_service_has pages 'aliases: [pages.reading-path.example]'
# This is a literal source snippet, not an expression evaluated by this test.
# shellcheck disable=SC2016
assert_contains "$profile" 'subnet: ${RATATOSKR_READING_PATH_SUBNET:-11.' \
  "the page server has no address outside the ranges that the Extractor refuses"
if rg --quiet -i 'allow_private|allow_loopback|insecure|skip_verify|no-check-certificate|ignoreHTTPSErrors|CERT_NONE|_create_unverified' \
  "$profile" "$runner" "$fixtures"; then
  fail "the profile weakens an address or TLS check"
fi

# every_service_is_real_and_only_the_named_parts_are_fakes
for repo in PLATFORM KNOWLEDGE EXTRACTOR TELEGRAM; do
  assert_contains "$profile" "dockerfile: \${RATATOSKR_READING_PATH_${repo}_DOCKERFILE:-Dockerfile}" \
    "$repo is not built from its own Dockerfile by default"
done
assert_service_has knowledge 'RATATOSKR__INGEST__PROVIDER_MODE: openrouter'
assert_service_has knowledge 'RATATOSKR__PROVIDER__OPENROUTER__INPUT_MICRO_USD_PER_MTOKEN'
assert_service_has knowledge 'RATATOSKR__PROVIDER__EMBEDDINGS__INPUT_MICRO_USD_PER_MTOKEN'
assert_service_has platform 'RATATOSKR__IDENTITY__WEB_ORIGIN'
assert_service_has telegram-webhook 'RATATOSKR__PLATFORM__WEB_BASE_URL'
assert_service_has telegram-dispatcher 'RATATOSKR__PLATFORM__WEB_BASE_URL'

# nginx_runs_the_site_file_of_the_host
assert_service_has web '../../deploy/ansible/roles/web_client/files/ratatoskr-web.conf:/etc/nginx/conf.d/ratatoskr-web.conf:ro'
[[ $(sed -n 's/^ *proxy_pass //p' "$proxy") == 'http://127.0.0.1:8184;' ]] \
  || fail "the stand-in of cloudflared has a route of its own"
assert_contains "$site" 'listen 127.0.0.1:8184;' "the site file listens at another address"
assert_contains "$fixtures/web.Dockerfile" 'deploy/nginx/security-headers.conf' \
  "the image does not take the security headers from the client"

# the_broker_runs_the_deployed_authorization
assert_contains "$runner" 'integration/lib/nats-conf.sh' "runner does not source the NATS library"
assert_contains "$runner" 'deploy/nats/ratatoskr.conf' "runner does not render Platform's deployed file"
assert_contains "$runner" 'EDGE KNOWLEDGE EXTRACTOR TELEGRAM' "runner does not key its identities"
if rg --quiet 'permissions:' "$runner"; then
  fail "runner writes a hand-made NATS permission set"
fi

# the_runner_checks_its_inputs_and_leaves_nothing_behind
assert_contains "$runner" 'refs/remotes/origin/main' "runner does not check that a revision is published"
assert_contains "$runner" 'umask 077' "runner does not keep its runtime directory private"
assert_contains "$runner" 'assertion-key generate' \
  "runner does not take the assertion key from the webhook command"
assert_contains "$runner" 'down --volumes --remove-orphans' "runner lacks an exact teardown"
assert_contains "$runner" 'result.json' "runner records no result"

# the_scenario_holds_every_leg_of_the_check
for check in \
  pages_carry_the_headers_of_the_client \
  the_api_gets_no_header_of_a_page \
  an_early_refusal_of_an_upload_arrives \
  windows_1251_page_loses_no_block \
  operation_ends_with_the_analysis \
  analysis_holds_the_scripted_summary \
  analysis_names_its_source_address \
  citations_name_blocks_of_the_document \
  document_pages_continue_at_an_offset \
  russian_text_is_found_by_another_word_form \
  english_text_is_found_by_meaning \
  meaning_needs_the_embeddings \
  bot_message_becomes_the_summary \
  open_button_leads_to_the_analysis \
  cancelled_capture_ends_cancelled \
  no_model_call_after_the_cancel \
  refused_answer_without_a_cancel_is_asked_again \
  another_user_gets_404_for_the_analysis \
  another_user_gets_404_for_the_document \
  owner_still_reads_what_the_other_user_cannot; do
  assert_contains "$scenario" "\"$check\"" "scenario lacks the check $check"
done
for check in \
  sign_in_page_comes_first \
  code_from_the_bot_signs_in \
  same_analysis_opens \
  reader_shows_every_block; do
  assert_contains "$browser" "\"$check\"" "browser lacks the check $check"
  assert_contains "$scenario" "\"$check\"" "scenario does not require the browser check $check"
done

if rg --quiet '(BEGIN [A-Z ]*PRIVATE KEY|\bSU[A-Z2-7]{20,}|[0-9]{8,10}:[A-Za-z0-9_-]{30,}|/home/|/Users/|/root/)' \
  "$profile" "$runner" "$proxy" "$fixtures"; then
  fail "the profile holds credential material or a machine-local path"
fi

python3 -B "$workspace_root/integration/tests/reading_path_fixtures_test.py"
printf 'reading path profile contract: PASS\n'
