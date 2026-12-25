#!/usr/bin/env bash
# shellcheck disable=SC2034
# F7 GitHub: the analysis loop (Edge, GitHub, Knowledge; R2-08) and the sync schedules (Edge, Platform's scheduler, GitHub). Sourced by run.sh; defines the flow, runs nothing.
#
# Provenance: written new for this harness. The track body is the shape of docs/examples/repository-actions of ratatoskr-github. Round 4 added the completed closure, the failed closure and the PAT leg. The schedule legs check docs/specs/sync-scheduling.md, account-credential-reconnect.md and catalog-read-api.md of ratatoskr-github, and schedule-registration.md and operation-report-projection.md of ratatoskr-platform; they replaced the seeded account of the PAT leg by the real connect-pat. See README.md for the verdicts.
#
# The schedule legs wait for real ticks of a five-minute cron, and the analysis legs for the five minutes that Knowledge waits after a refused key. So they are interleaved: user 1 has the analysis loop, user 2 has the GitHub account and its schedules, and neither can change what the other one asserts.

FLOW_ID=f7
FLOW_TITLE="GitHub: the analysis loop with a request that waits out a refused key and a transient fault that closes failed, a connected account whose sync schedules fire in Platform, a refused token and a reconnect, bounded provider calls"
FLOW_BINARIES=("platform:ratatoskr-edge render-nats-config ratatoskr-scheduler" "knowledge:ratatoskr-knowledge-service" "github:ratatoskr-github-catalog")
FLOW_PORTS="$INFRA_PORTS 8091 9081 8092 9095 9466 $FAKE_GITHUB_PORT $FAKE_OPENROUTER_PORT"
FLOW_REPOS="platform knowledge github"
FLOW_EVIDENCE="see README.md"
FLOW_HONESTY=(
  "faked: the GitHub REST and GraphQL API is a loopback fake (fixtures/fake_github.py, RATATOSKR__PROVIDER__BASE_URL), built from what the catalog sends and parses and not from recorded answers of GitHub; OpenRouter is a loopback fake (fixtures/fake_openrouter.py) that answers the repository family with a schema-valid analysis grounded in the README the prompt carries, so no analysis text is a live provider result"
  "labelled: the loop must close with a COMPLETED fact consumed by GitHub; leg (a) switches the fake OpenRouter to 401 (RUNDIR/fake-fail) before the observer queues a second request and asserts that the request stays pending, then completes once the fake stops refusing (R6-01, an operator-fixable failure is waited out); leg (b) answers 503 for 400 s through RUNDIR/fake-status and asserts the retryable failed closure of a plain transient fault; neither a failed closure nor a refused provider counts as the loop working"
  "seeded: two users and their browser sessions (fixtures/platform-seed.sql)"
  "synthetic: the two PATs are random strings in the form of a fine-grained token and never leave the machine; the refusal is a control file of the fake that names the first one"
  "real: every occurrence is a tick of the registered cron, published by ratatoskr-scheduler; no row of a schedule was edited"
  "deviation: RATATOSKR__WATCH__OBSERVE_INTERVAL_SECONDS=10 (the example states 3600), and RATATOSKR__PROVIDER__TIMEOUT_MS=1000 from the stalled-provider leg on"
  "NOT RUN: a tick of the full-sync schedule (04:30 UTC); only its registration, its end and its return are asserted, and the full snapshot is the one that the first incremental command falls back to"
  "NOT RUN: a real GitHub token, a classic token, a star or an unstar at GitHub, the rate limit, a list with more than one page of items, a registration that Platform refuses, Telegram's delivery of the notification"
  "NOT RUN: the account-erasure transport of GitHub (excluded, R4-13)"
)

# track_body KEY [NUMERIC_ID FULL_NAME]: the repository defaults to owner/repository (numeric id 42), the one the fake GitHub serves with id 42.
track_body() {
  jq -nc --arg key "$1" --argjson id "${2:-42}" --arg name "${3:-owner/repository}" '{mode:"track",target:{github_repository_numeric_id:$id,repository_full_name:$name,canonical_url:("https://github.com/" + $name)},confirmation_evidence_ref:"telegram-confirmation:018f0000-0000-7000-8000-000000000613",idempotency_key:$key}'
}

body_of() { jq -r "$2" "$EV/$1.resp.body"; }
# messages_where STREAM SUBJECT FILTER: how many messages on this subject match a jq filter.
messages_where() { "$PY" -I "$NATIVE_ROOT/fixtures/natsprobe.py" messages "$S/nk/edge.nkey" "$1" "$2" | jq -s "[.[] | select($3)] | length"; }

# --- the schedule legs: the GitHub account of user 2 --------------------------------------------------------------

# synthetic_pat NAME: a random string in the form of a fine-grained token, the same one for the same name. pat_digest NAME: its sha256, the only thing of it that the fake and the evidence see.
synthetic_pat() { printf 'github_pat_%s' "$(secret "$1")"; }
pat_digest() { sha256_text "$(synthetic_pat "$1")"; }

# github_command TAG PAT_NAME COMMAND ARG: an operator command of the catalog with the PAT on standard input; prints the exit status. The JSON answer goes to $EV/TAG.json and the diagnostics to $EV/TAG.err.
github_command() {
  local tag=$1 pat=$2 rc=0
  synthetic_pat "$pat" | "$PY" -I "$NATIVE_ROOT/lib/envrun.py" "$S/conf/github.env" "$S/bin/ratatoskr-github-catalog" "${@:3}" >"$EV/$tag.json" 2>"$EV/$tag.err" || rc=$?
  printf '%s' "$rc"
}

# The schedules that Platform holds for the GitHub service, in the order full-sync, incremental-sync.
schedule_rows() { q ratatoskr "select name || '|' || owner_user_id || '|' || cron_expression || '|' || command_type || '|' || operation_kind || '|' || payload::text from operations.schedules where service_name = 'ratatoskr-github' order by name"; }
# The view that connect-pat tells the operator to look at.
schedules_enabled() { q ratatoskr "select string_agg(enabled::text, ' ' order by name) from operations.schedule_status where service_name = 'ratatoskr-github' and owner_user_id = '$U2'"; }
registrations() { messages_where ratatoskr_commands cmd.platform.schedule.registration_requested.v1 '.producer == "ratatoskr-github"'; }

# occurrences: how many commands the scheduler has published for the incremental schedule. occurrence N COLUMN: a column of the Nth one.
occurrences() { q ratatoskr "select count(*) from operations.schedule_occurrences join operations.schedules using (schedule_id) where name = 'incremental-sync-$U2'"; }
occurrence() { q ratatoskr "select $2 from operations.schedule_occurrences o join operations.schedules using (schedule_id) where name = 'incremental-sync-$U2' order by o.due_at offset $1 - 1 limit 1"; }

# Waits until no synchronization runs and the next tick is not imminent, so that a change at the fake falls between two commands.
between_ticks() {
  untilt '[ "$(q ratatoskr "select next_due_at > now() + interval '"'"'15 seconds'"'"' and not exists (select 1 from operations.operations where kind = '"'"'github.sync'"'"' and terminated_at is null) from operations.schedules where name = '"'"'incremental-sync-$U2'"'"'")" = t ]' 90
}

# after_tick N TAG: waits for the Nth tick (the cron is every five minutes) and for the end of its operation; sets SYNC_OP and SYNC_STATUS. Saves the operation and the replay of its progress as its owner reads them.
after_tick() {
  local wanted=$1 tag=$2
  untilt '[ "$(occurrences)" -ge "$wanted" ]' 330
  SYNC_OP=$(occurrence "$wanted" operation_id)
  SYNC_STATUS=$(pollop "$SYNC_OP" "$T2" 60 "$tag")
  curl -sN --max-time 5 -H "Authorization: Bearer $T2" "$EDGE/v1/operations/$SYNC_OP/events" >"$EV/events-$tag.txt"
  SYNC_PROGRESS=$(sed -n 's/^data: *//p' "$EV/events-$tag.txt" | jq -rs 'map("\(.status)/\(.stage // "")") | join(" ")')
}

# provider_requests LINES FILTER: the requests that the fake GitHub got after the first LINES lines of its log and that match a jq filter, as a JSON list.
provider_requests() { tail -n "+$(($1 + 1))" "$S/logs/fake-github.jsonl" | jq -sc "[.[] | select(.method != null and ($2))]"; }
# reports_of OPERATION: the status and the stage of every report about this operation, as the catalog published them.
reports_of() { "$PY" -I "$NATIVE_ROOT/fixtures/natsprobe.py" messages "$S/nk/edge.nkey" ratatoskr_events evt.platform.operation.reported.v1 | jq -rs --arg op "$1" 'map(select(.operation_id == $op) | "\(.status)/\(.stage // "")") | join(" ")'; }
provider_log_length() { wc -l <"$S/logs/fake-github.jsonl" | tr -d ' '; }
# The pages of the full snapshot, which names no order.
full_scan_pages() { provider_requests 0 '.path | startswith("/user/starred?page=") and (contains("sort=") | not)' | jq -r 'map(.path | capture("[?&]page=(?<page>[0-9]+)").page) | join(",")'; }

# repositories_of TAG TOKEN: walks GET /v1/gh/repositories in pages of 100; the items go to $EV/TAG.items, one a line, and the size of each page is printed.
repositories_of() {
  local cursor='' page
  : >"$EV/$1.items"
  for page in 1 2 3 4; do
    [[ "$(call "$1-$page" GET "$EDGE/v1/gh/repositories?limit=100${cursor:+&cursor=$cursor}" "$2")" == 200 ]] || { printf 'http error'; return; }
    jq -c '.items[]' "$EV/$1-$page.resp.body" >>"$EV/$1.items"
    printf '%s ' "$(body_of "$1-$page" '.items | length')"
    cursor=$(body_of "$1-$page" '.next_cursor // ""')
    [[ -n "$cursor" ]] || return
  done
}
# is_starred_up_to TAG N: the saved items are the stars N to 1 of the fake, the newest first, and no other repository.
is_starred_up_to() { jq -es --argjson n "$2" 'map(.full_name) == [range($n; 0; -1) | "synthetic/star-" + ("00" + tostring)[-3:]] and all(.[]; .starred and (.tracked | not) and .stars == 7 and .language == "Rust" and .analysis == null)' "$EV/$1.items" >/dev/null; }

# A user connects a GitHub account, and Platform holds the two schedules of it.
connect_leg() {
  local rc
  info "user 2 connects a GitHub account with connect-pat; the catalog registers two schedules with Platform"
  rc=$(github_command connect-pat pat connect-pat "$U2")
  ACCOUNT=$(jq -r .account_id "$EV/connect-pat.json")
  assert connect_pat_exits_zero '[ "$rc" = 0 ]' "exit $rc: $(head -c 300 "$EV/connect-pat.err")"
  assert connect_pat_names_the_account_and_promises_no_synchronization 'jq -e ".github_login == \"smoke\" and .github_user_id == 4242 and .sync_schedules == \"requested\" and (.granted | index(\"starring:read\") != null and index(\"lists:read\") != null) and .missing == [\"lists:write\"]" "$EV/connect-pat.json" >/dev/null && grep -q "operations.schedule_status" "$EV/connect-pat.err"' "$(head -c 400 "$EV/connect-pat.json")"
  assert provider_saw_get_user_with_a_bearer '[ "$(provider_requests 0 ".path == \"/user\" and .auth == \"present\"" | jq length)" = 1 ]' "requests to the fake: $(provider_requests 0 true | jq -c "map(.path)")"
  untilt '[ "$(schedules_enabled)" = "true true" ]' 30
  assert both_schedules_are_enabled_in_platform_for_their_owner '[ "$(schedules_enabled)" = "true true" ]' "enabled: $(schedules_enabled)"
  assert the_schedules_are_the_two_of_the_spec '[ "$(schedule_rows)" = "$(printf "%s\n%s" "full-sync-$U2|$U2|30 4 * * *|github.sync.requested.v1|github.sync|{\"mode\": \"full\"}" "incremental-sync-$U2|$U2|*/5 * * * *|github.sync.requested.v1|github.sync|{\"mode\": \"incremental\"}")" ]' "$(schedule_rows | tr '\n' ' ')"
}

# The first tick: the command crosses the bus, the catalog has no watermark yet and reads everything, and the user sees the result.
first_tick_leg() {
  local status list pages every_stage='queued/ running/stars running/star_lists succeeded/'
  info "the first tick of the incremental schedule: the real scheduler, the command on the bus, the scan, the end of the operation in Platform"
  after_tick 1 sync-1
  assert the_scheduler_published_the_tick_of_the_cron '[ "$(occurrence 1 "extract(epoch from o.due_at)::bigint % 300 = 0 and o.drift_seconds <= 5")" = t ]' "due and drift: $(occurrence 1 "o.due_at || ' ' || o.drift_seconds")"
  assert the_command_names_the_operation_and_the_owner '[ "$(messages_where ratatoskr_commands cmd.github.sync.requested.v1 ".aggregate_id == \"operation:$SYNC_OP\" and .tenant_id == \"user:$U2\" and .producer == \"ratatoskr-platform\" and .mode == \"incremental\"")" = 1 ]'
  assert the_durable_of_the_sync_requests_is_drained '[ "$(dur ratatoskr_github_sync_requests)" = "cmd.github.sync.requested.v1 300 -1" ] && [ "$(pending ratatoskr_github_sync_requests)" = 0 ]' "$(dur ratatoskr_github_sync_requests); pending $(pending ratatoskr_github_sync_requests)"
  assert the_operation_ends_succeeded_for_its_owner '[ "$SYNC_STATUS" = succeeded ] && [ "$(jq -r .kind "$EV/op-sync-1.json")" = github.sync ]' "$SYNC_STATUS $(jq -c '[.errors,.warnings]' "$EV/op-sync-1.json")"
  assert the_catalog_reports_every_stage_of_the_scan '[ "$(reports_of "$SYNC_OP")" = "$every_stage" ]' "reports on the stream: $(reports_of "$SYNC_OP")"
  # Fails against platform 8bb15ef, which drops a second report with the same status; see README.md.
  assert the_owner_sees_every_stage_of_the_scan '[ "$SYNC_PROGRESS" = "$every_stage" ]' "progress through Edge: $SYNC_PROGRESS"
  status=$(call sync-listed GET "$EDGE/v1/operations?kind=github.sync" "$T2")
  assert the_owner_finds_the_operation_in_the_listing '[ "$status" = 200 ] && jq -e --arg op "$SYNC_OP" ".operations | map(.operation_id) | index(\$op) != null" "$EV/sync-listed.resp.body" >/dev/null' "http=$status $(head -c 300 "$EV/sync-listed.resp.body")"
  status=$(call sync-foreign GET "$EDGE/v1/operations/$SYNC_OP" "$T1")
  assert the_operation_is_hidden_from_another_user '[ "$status" = 404 ] && [ "$(call sync-foreign-list GET "$EDGE/v1/operations?kind=github.sync" "$T1")" = 200 ] && [ "$(body_of sync-foreign-list ".operations == []")" = true ]' "http=$status $(head -c 200 "$EV/sync-foreign.resp.body")"

  pages=$(repositories_of stars-1 "$T2")
  assert the_first_scan_read_every_page_of_the_stars '[ "$(full_scan_pages)" = 1,2,3 ]' "pages of 100: $(full_scan_pages) (the account has 101 stars, and the empty page ends the listing)"
  assert every_star_is_readable_through_edge '[ "$pages" = "100 1 " ] && is_starred_up_to stars-1 101' "pages: $pages; $(jq -sc '[.[0:2][], .[-1]] | map({full_name,starred,starred_at,stars})' "$EV/stars-1.items" | cut -c1-400)"
  status=$(call lists GET "$EDGE/v1/gh/lists" "$T2")
  list=$(body_of lists '.items[0].id // ""')
  assert the_star_list_is_readable_through_edge '[ "$status" = 200 ] && [ "$(body_of lists "[.items[] | .name, .repository_count] == [\"Smoke reading\", 2]")" = true ]' "http=$status $(head -c 300 "$EV/lists.resp.body")"
  status=$(call list-members GET "$EDGE/v1/gh/repositories?list_id=$list" "$T2")
  assert the_star_list_holds_its_repositories '[ "$status" = 200 ] && [ "$(body_of list-members "[.items[] | .full_name, .lists[].name] == [\"synthetic/star-101\", \"Smoke reading\", \"synthetic/star-001\", \"Smoke reading\"]")" = true ]' "http=$status $(body_of list-members '[.items[]? | {full_name, lists}]' | tr -d ' \n')"
  status=$(call account-1 GET "$EDGE/v1/gh/account" "$T2")
  assert the_account_shows_its_synchronization '[ "$status" = 200 ] && jq -e --arg ref "github-account:$ACCOUNT" ".status == \"connected\" and .login == \"smoke\" and .account_ref == \$ref and .syncs.full.status == \"completed\" and .syncs.star_lists.status == \"completed\"" "$EV/account-1.resp.body" >/dev/null' "http=$status $(tr -d ' \n' <"$EV/account-1.resp.body" | cut -c1-500)"
  status=$(call account-foreign GET "$EDGE/v1/gh/account" "$T1")
  pages=$(repositories_of foreign "$T1")
  assert another_user_sees_none_of_it '[ "$status" = 404 ] && [ "$(jq -rs "map(.full_name) | join(\",\")" "$EV/foreign.items")" = owner/repository ] && [ "$(call lists-foreign GET "$EDGE/v1/gh/lists" "$T1")" = 200 ] && [ "$(body_of lists-foreign ".items == []")" = true ]' "account http=$status; repositories: $(jq -rs 'map(.full_name) | join(",")' "$EV/foreign.items" | cut -c1-200) (user 1 tracks one)"
}

# The second tick reads only what is new.
second_tick_leg() {
  local before status pages
  info "two new stars, and the next tick: the scan is incremental now"
  between_ticks
  ticks=$(occurrences)
  before=$(provider_log_length)
  printf '2\n' >"$S/run/github-new-stars"
  after_tick $((ticks + 1)) sync-2
  assert the_second_operation_ends_succeeded '[ "$SYNC_STATUS" = succeeded ]' "$SYNC_STATUS progress: $SYNC_PROGRESS $(jq -c '[.errors,.warnings]' "$EV/op-sync-2.json")"
  assert the_second_scan_reads_one_page_newest_first '[ "$(provider_requests "$before" ".path | startswith(\"/user/starred\")" | jq -r "map(.path) | join(\" \")")" = "/user/starred?page=1&per_page=100&sort=created&direction=desc" ]' "$(provider_requests "$before" '.path | startswith("/user/")' | jq -c 'map(.path)')"
  info "one incremental pass sent $(provider_requests "$before" '.document == "lists"' | jq length) GraphQL requests for one list"
  pages=$(repositories_of stars-2 "$T2")
  status=$(call account-2 GET "$EDGE/v1/gh/account" "$T2")
  assert the_new_stars_are_readable_through_edge '[ "$pages" = "100 3 " ] && is_starred_up_to stars-2 103 && [ "$(body_of account-2 .syncs.incremental.status)" = completed ]' "pages: $pages; newest $(head -1 "$EV/stars-2.items" | jq -r .full_name); incremental: $(body_of account-2 '.syncs.incremental | tostring')"
}

# GitHub accepts the token no longer. The caller makes the fake refuse it between two ticks; this waits for the next one.
refused_token_leg() {
  local tick=$1 before=$2 status mine=".tenant_id == \"user:$U2\""
  info "GitHub refuses the token: the command of the next tick fails, both schedules stop, and the owner is told once"
  after_tick "$tick" sync-refused
  assert the_operation_fails_because_a_new_token_is_needed '[ "$SYNC_STATUS" = failed ] && [ "$(jq -r "[.errors[].code] | join(\",\")" "$EV/op-sync-refused.json")" = github.sync.reauthorization_required ]' "$SYNC_STATUS $(jq -c .errors "$EV/op-sync-refused.json")"
  assert the_refused_token_is_used_once '[ "$(provider_requests "$before" ".token == \"$(pat_digest pat | cut -c1-12)\"" | jq length)" = 1 ]' "$(provider_requests "$before" '.auth == "present"' | jq -c 'map(.path)')"
  untilt '[ "$(schedules_enabled)" = "false false" ]' 30
  assert both_schedules_are_disabled_in_platform '[ "$(schedules_enabled)" = "false false" ]' "enabled: $(schedules_enabled)"
  untilt '[ "$(messages_where ratatoskr_events evt.platform.notification.raised.v1 "$mine")" -ge 1 ]' 30
  # Platform would write its own notification with the end of the operation, which is over; ten seconds are ten passes of its outbox relay.
  sleep 10
  assert the_owner_is_told_once_and_by_the_catalog '[ "$(messages_where ratatoskr_events evt.platform.notification.raised.v1 "$mine and .producer == \"ratatoskr-github\" and .class == \"operation_failed\" and .operation_ref == null")" = 1 ]'
  assert platform_raises_no_second_notification '[ "$(messages_where ratatoskr_events evt.platform.notification.raised.v1 "$mine")" = 1 ]' "notifications of the user on the stream: $(messages_where ratatoskr_events evt.platform.notification.raised.v1 "$mine")"
  status=$(call account-refused GET "$EDGE/v1/gh/account" "$T2")
  assert the_account_asks_for_a_new_token '[ "$status" = 200 ] && jq -e ".status == \"reauthorization_required\" and .account_ref == null and .syncs.incremental.failure_code == \"token_refused\"" "$EV/account-refused.resp.body" >/dev/null' "http=$status $(tr -d ' \n' <"$EV/account-refused.resp.body" | cut -c1-500)"
  assert the_stars_stay_after_the_refusal '[ "$(repositories_of stars-refused "$T2")" = "100 3 " ] && is_starred_up_to stars-refused 103'
}

# disabled_schedules_leg TICKS REGISTRATIONS: the service was restarted, so it registered the schedules again; they stay off, and the next time of the cron passes without a command.
disabled_schedules_leg() {
  local ticks=$1 registered=$2 due
  untilt '[ "$(registrations)" -ge $((registered + 2)) ]' 30
  assert a_restart_registers_the_schedules_again_and_enables_none '[ "$(registrations)" = $((registered + 2)) ] && [ "$(schedules_enabled)" = "false false" ]' "registrations $registered -> $(registrations); enabled: $(schedules_enabled)"
  due=$((($(date +%s) / 300 + 1) * 300))
  info "waiting until the next time of the cron has passed for a disabled schedule ($((due + 15 - $(date +%s))) s)"
  sleep $((due + 15 - $(date +%s)))
  assert a_disabled_schedule_publishes_nothing '[ "$(occurrences)" = "$ticks" ]' "ticks $ticks -> $(occurrences)"
}

# A new token brings the synchronization back. The old one is still refused, so only the new one can make the next command succeed.
reconnect_leg() {
  local ticks=$1 rc before reconnected_at
  info "reconnect-pat with a new token enables both schedules, and the next tick synchronizes with it"
  before=$(provider_log_length)
  reconnected_at=$(date +%s)
  rc=$(github_command reconnect-pat pat2 reconnect-pat "$ACCOUNT")
  assert reconnect_pat_exits_zero '[ "$rc" = 0 ] && [ "$(jq -r .account_id "$EV/reconnect-pat.json")" = "$ACCOUNT" ]' "exit $rc: $(head -c 300 "$EV/reconnect-pat.err")"
  untilt '[ "$(schedules_enabled)" = "true true" ]' 30
  assert both_schedules_are_enabled_again '[ "$(schedules_enabled)" = "true true" ]' "enabled: $(schedules_enabled)"
  after_tick $((ticks + 1)) sync-reconnected
  # Fails against platform 8bb15ef, which keeps the due time of a disabled schedule; see README.md.
  assert the_reconnect_publishes_no_command_for_the_time_without_a_token '[ "$(occurrence $((ticks + 1)) "extract(epoch from o.due_at) > $reconnected_at")" = t ]' "the first tick after the reconnect at $(date -u -d "@$reconnected_at" +%T) was due at $(occurrence $((ticks + 1)) "to_char(o.due_at at time zone 'UTC', 'HH24:MI:SS') || ' and came ' || o.drift_seconds || ' s late'")"
  assert the_operation_after_the_reconnect_ends_succeeded '[ "$SYNC_STATUS" = succeeded ]' "$SYNC_STATUS progress: $SYNC_PROGRESS $(jq -c '[.errors,.warnings]' "$EV/op-sync-reconnected.json")"
  assert only_the_new_token_is_used_after_the_reconnect '[ "$(provider_requests "$before" ".auth == \"present\"" | jq -r "map(.token) | unique | join(\",\")")" = "$(pat_digest pat2 | cut -c1-12)" ]' "$(provider_requests "$before" '.auth == "present"' | jq -c 'map(.path)')"
  assert no_token_appears_in_an_output_or_a_log '! grep -rqF -e "$(secret pat)" -e "$(secret pat2)" "$S/logs" "$EV"'
}

flow_run() {
  infra_fresh || { assert infra_up 'false' "PostgreSQL or NATS did not start"; return; }
  edge_up || { assert edge_started 'false' "Edge did not become ready"; return; }
  assert_s04_durables
  seed_principals
  local row repo role
  for row in "github|ratatoskr_github" "knowledge|ratatoskr_knowledge"; do
    IFS='|' read -r repo role <<<"$row"
    pg_role "$repo" "$role" || { assert "role_$role" 'false' "role.sql failed"; return; }
  done
  mkdir -p "$S/blobs/knowledge"
  fake_start fake-github fake_github.py "$FAKE_GITHUB_PORT" "$S/logs/fake-github.jsonl" "$S/run"
  fake_start fake-openrouter fake_openrouter.py "$FAKE_OPENROUTER_PORT" "$S/logs/fake-openrouter.jsonl" "$S/run"
  conf_knowledge false && conf_github 10 || return
  pg_set_password ratatoskr_scheduler && conf_scheduler || return
  svc_start knowledge
  svc_start github
  svc_start scheduler
  svc_wait_ready knowledge 90
  svc_wait_ready github 60
  svc_wait_ready scheduler 60
  local T1 T2 status ACCOUNT SYNC_OP SYNC_STATUS SYNC_PROGRESS ticks registered provider_lines
  T1=$(secret browser1)
  T2=$(secret browser2)
  assert github_ready '[ "$(code 127.0.0.1:9095/ready)" = 200 ]'
  assert scheduler_ready '[ "$(code 127.0.0.1:9466/health/ready)" = 200 ]'
  assert github_example_database_is_the_shared_one '[ "$(q ratatoskr "select count(*) from pg_namespace where nspname='"'"'github_catalog'"'"'")" = 1 ]' "R3-11: the catalog lives in the shared database, schema github_catalog"

  connect_leg

  info "the track action through Edge"
  status=$(call track POST "$EDGE/v1/gh/repositories/actions" "$T1" "$(track_body "f7-track-1")" f7-track-1)
  assert track_action_accepted '[ "$status" = 200 ]' "http=$status $(head -c 200 "$EV/track.resp.body")"
  assert exactly_one_analysis_request_for_the_owner '[ "$(q ratatoskr "select count(*) from github_catalog.repository_analysis_requests where owner_ref='"'"'user:$U1'"'"'")" = 1 ]'
  assert request_names_the_fetched_readme '[ "$(q ratatoskr "select source_revision #>> '"'"'{readme,state}'"'"' from github_catalog.repository_analysis_requests limit 1")" = present ]'
  untilt '[ "$("$PY" -I "$NATIVE_ROOT/fixtures/natsprobe.py" messages "$S/nk/edge.nkey" ratatoskr_events evt.knowledge.repository_analysis.requested.v1 | wc -l | tr -d " ")" -ge 1 ]' 60
  assert request_event_is_on_the_stream '[ "$("$PY" -I "$NATIVE_ROOT/fixtures/natsprobe.py" messages "$S/nk/edge.nkey" ratatoskr_events evt.knowledge.repository_analysis.requested.v1 | wc -l | tr -d " ")" -ge 1 ]'
  untilt '[ "$(q ratatoskr "select status from github_catalog.repository_analysis_requests order by created_at limit 1")" = completed ]' 180
  assert knowledge_fetched_the_readme_with_the_shared_secret '[ "$(jq -s "[.[] | select(.path | endswith(\"/readme\"))] | length" "$S/logs/fake-github.jsonl")" -ge 1 ]' "README requests seen by the fake provider"
  assert loop_closed_with_a_completed_fact_consumed_by_github '[ "$(q ratatoskr "select status from github_catalog.repository_analysis_requests order by created_at limit 1")" = completed ] && [ -n "$(q ratatoskr "select analysis_result_ref from github_catalog.repository_analysis_requests order by created_at limit 1")" ]' "status=$(q ratatoskr "select status || '/' || coalesce(failure_code, '') from github_catalog.repository_analysis_requests order by created_at limit 1")"
  assert completed_request_has_a_link_for_the_owner '[ "$(q ratatoskr "select count(*) from github_catalog.repository_analysis_links where owner_ref = '"'"'user:$U1'"'"'")" = 1 ]'
  assert fake_provider_answered_the_repository_family '[ "$(jq -s "[.[] | select(.family == \"repository\" and .answered == true)] | length" "$S/logs/fake-openrouter.jsonl")" -ge 1 ]' "provider calls: $(jq -sc "map(.family)" "$S/logs/fake-openrouter.jsonl")"
  assert completed_analysis_is_stored_by_knowledge_with_the_fake_providers_summary '[ "$(q ratatoskr "select count(*) from knowledge.analysis_outputs where result ->> '"'"'summary'"'"' like '"'"'Scripted repository summary%'"'"'")" -ge 1 ]' "Knowledge stores the analysis in knowledge.analysis_outputs; the search document of a repository carries its full name, description and README, not the model summary"
  untilt '[ "$(curl -s "127.0.0.1:8091/internal/search?tenant=user:$U1&q=synthetic" | jq ".results | length")" -ge 1 ]' 60
  assert completed_repository_is_searchable_through_knowledges_read_api '[ "$(curl -s "127.0.0.1:8091/internal/search?tenant=user:$U1&q=synthetic" | jq ".results | length")" -ge 1 ]' "GET /internal/search?q=synthetic (a word of the README the fake GitHub serves): $(curl -s "127.0.0.1:8091/internal/search?tenant=user:$U1&q=synthetic" | jq -c "[.results[]|{title}]" | cut -c1-200)"

  info "the observer queues a second request only after a change"
  local requests_before
  requests_before=$(q ratatoskr "select count(*) from github_catalog.repository_analysis_requests")
  sleep 25
  assert unchanged_poll_queues_none '[ "$(q ratatoskr "select count(*) from github_catalog.repository_analysis_requests")" = "$requests_before" ]'
  local latest_status='select status from github_catalog.repository_analysis_requests order by created_at desc limit 1'
  local failed_facts_before analyses_before
  failed_fact_count() { "$PY" -I "$NATIVE_ROOT/fixtures/natsprobe.py" messages "$S/nk/edge.nkey" ratatoskr_events evt.knowledge.repository_analysis.failed.v1 | wc -l | tr -d ' '; }
  analysis_count() { q ratatoskr "select count(*) from knowledge.analysis_outputs where result ->> 'summary' like 'Scripted repository summary%'"; }
  info "leg (a), the wait (R6-01): the fake provider refuses the key with 401 (an operator-fixable failure), so the second request must stay pending and wait in the database of Knowledge, which must never settle a failed fact"
  : >"$S/run/fake-fail"
  failed_facts_before=$(failed_fact_count)
  analyses_before=$(analysis_count)
  printf 'The description changed after the first analysis\n' >"$S/run/github-description"
  untilt '[ "$(q ratatoskr "select count(*) from github_catalog.repository_analysis_requests")" -gt "$requests_before" ]' 60
  q ratatoskr "select request_id, status, coalesce(failure_code, ''), created_at from github_catalog.repository_analysis_requests order by created_at" >"$EV/requests-after-change.txt" 2>&1
  q ratatoskr "select watch_id, owner_ref, enabled, last_evaluated_content_hash is not null from github_catalog.repository_watches" >"$EV/watches-after-change.txt" 2>&1
  q ratatoskr "select content_hash from github_catalog.repository_metadata" >>"$EV/watches-after-change.txt" 2>&1
  assert changed_description_queues_a_second_request '[ "$(q ratatoskr "select count(*) from github_catalog.repository_analysis_requests")" -gt "$requests_before" ]' "requests: $(tr "\n" ";" <"$EV/requests-after-change.txt" | cut -c1-300)"
  sleep 60
  assert leg_a_second_request_stays_pending_while_the_provider_refuses_the_key '[ "$(q ratatoskr "$latest_status")" = pending ]' "status after 60 s (longer than the old five-delivery budget of about 30 s): $(q ratatoskr "$latest_status")"
  assert leg_a_no_request_is_failed '[ "$(q ratatoskr "select count(*) from github_catalog.repository_analysis_requests where status = '"'"'failed'"'"'")" = 0 ]' "failed rows: $(q ratatoskr "select count(*) from github_catalog.repository_analysis_requests where status = 'failed'")"
  assert leg_a_the_request_waits_in_the_database '[ "$(metric 9081 ratatoskr_knowledge_deferred_deliveries)" -ge 1 ]' "waiting: $(metric 9081 ratatoskr_knowledge_deferred_deliveries)"
  assert leg_a_no_failed_fact_on_the_bus '[ "$(failed_fact_count)" = "$failed_facts_before" ]' "messages on evt.knowledge.repository_analysis.failed.v1: $failed_facts_before -> $(failed_fact_count)"
  rm -f "$S/run/fake-fail"

  # Knowledge asks again 5 minutes after the first refusal, and then after 10. Two ticks of the schedule pass in the meantime.
  first_tick_leg
  second_tick_leg

  info "leg (a), the end of the wait"
  untilt '[ "$(q ratatoskr "$latest_status")" = completed ]' 960
  assert leg_a_request_completes_after_the_provider_stops_refusing '[ "$(q ratatoskr "$latest_status")" = completed ] && [ "$(analysis_count)" -gt "$analyses_before" ]' "status=$(q ratatoskr "$latest_status") analyses $analyses_before -> $(analysis_count) (stored in knowledge.analysis_outputs, the read side of Knowledge)"

  between_ticks
  ticks=$(occurrences)
  provider_lines=$(provider_log_length)
  pat_digest pat >"$S/run/github-refused-tokens"

  info "leg (b), the plain transient fault (R6-01): the fake provider answers 503 for 400 s (RUN/fake-status), a fault the repository family still retries only within its delivery budget, so the third request must end failed and retryable"
  requests_before=$(q ratatoskr "select count(*) from github_catalog.repository_analysis_requests")
  printf '503 400\n' >"$S/run/fake-status"
  printf 'The description changed a second time\n' >"$S/run/github-description"
  untilt '[ "$(q ratatoskr "select count(*) from github_catalog.repository_analysis_requests")" -gt "$requests_before" ]' 60
  untilt '[ "$(q ratatoskr "$latest_status")" = failed ]' 240
  assert leg_b_transient_fault_closes_the_request_failed_and_retryable '[ "$(q ratatoskr "$latest_status")" = failed ] && [ -n "$(q ratatoskr "select failure_code from github_catalog.repository_analysis_requests order by created_at desc limit 1")" ] && [ "$(q ratatoskr "select retryable from github_catalog.repository_analysis_requests order by created_at desc limit 1")" = t ]' "status=$(q ratatoskr "select status || '/' || coalesce(failure_code, '') || '/retryable=' || coalesce(retryable::text, '') from github_catalog.repository_analysis_requests order by created_at desc limit 1")"
  rm -f "$S/run/fake-status"

  refused_token_leg $((ticks + 1)) "$provider_lines"
  info "NOT RUN: the account-erasure transport of GitHub stays excluded (R4-13)"

  info "a stalled provider does not hang the catalog"
  ticks=$(occurrences)
  registered=$(registrations)
  svc_stop github
  conf_github 3600 1000 || return
  svc_start github
  svc_wait_ready github 60
  : >"$S/run/github-stall"
  local t0 t1
  t0=$(date +%s)
  status=$(call track-stalled POST "$EDGE/v1/gh/repositories/actions" "$T2" "$(track_body "f7-track-2" 8026505 owner/stalled)" f7-track-2)
  t1=$(date +%s)
  rm -f "$S/run/github-stall"
  # owner/stalled is new to the catalog, so its metadata has to come from the stalled provider; the action reports a provider failure as a per-part result in a 200 body, not as an HTTP error. The first harness tracked the repository the catalog already held, and the fake's stall control was an empty file the fake read as unset, so no call was ever stalled.
  assert stalled_provider_answers_within_a_bound '[ $((t1 - t0)) -lt 15 ]' "answered http=$status after $((t1 - t0)) s with a 1 s provider timeout"
  assert stalled_provider_answer_reports_the_failure_in_the_action_result '[ "$(jq -r .aggregate "$EV/track-stalled.resp.body")" = failed ] && [ "$(jq -r .metadata.reason "$EV/track-stalled.resp.body")" = provider_unavailable ]' "the action answers http=$status with a per-part result: $(jq -c . "$EV/track-stalled.resp.body" | cut -c1-200)"
  assert github_still_ready_after_the_stall '[ "$(code 127.0.0.1:9095/ready)" = 200 ]'

  disabled_schedules_leg "$ticks" "$registered"
  reconnect_leg "$ticks"
}
