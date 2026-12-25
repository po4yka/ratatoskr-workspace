#!/usr/bin/env bash
# shellcheck disable=SC2034
# F4 Channel digests (Edge, channel-digests API and worker, Knowledge; R3-09, R3-10, R2-05). Sourced by run.sh; defines the flow, runs nothing.
#
# Provenance: ported from the by-hand channel-digests smoke of Round 3 (.workspaces/XR-021/smoke/cdr3: legA, legRun1, legRun2, legRun3, legNeg), which was reported passed with MTProto acquisition faulted. Knowledge runs the recap in the shipped openrouter mode against a loopback fake (the scripted provider is refused by the deployed ACL by design). Run through run.sh as committed in Round 5: see README.md for the verdict.

FLOW_ID=f4
FLOW_TITLE="Channel digests: subscription set, run deadline, recap (faulted acquisition), read hop, schedule owner, the messages about scheduled digests"
FLOW_BINARIES=("platform:ratatoskr-edge render-nats-config ratatoskr-scheduler" "knowledge:ratatoskr-knowledge-service" "channel-digests:ratatoskr-channel-digests-api ratatoskr-channel-digests-worker" "telegram:ratatoskr-telegram-webhook ratatoskr-telegram-dispatcher")
FLOW_PORTS="$INFRA_PORTS 8091 9081 8098 9469 9470 9466 8182 9467 9468 $FAKE_OPENROUTER_PORT $FAKE_BOT_PORT $FAKE_TAP_PORT"
FLOW_REPOS="platform knowledge channel-digests telegram"
FLOW_EVIDENCE="by-hand run in Round 3 (cdr3): ran, passed, with the MTProto hop faulted and OpenRouter faked; the logging assertions are new"
FLOW_HONESTY=(
  "faked: OpenRouter is a loopback fake, so the recap text is not a live provider result"
  "FAULTED HOP: the MTProto acquisition. fixtures/legb (the 'legb' helper) stores two synthetic posts through the service's own RevisionRepository and commits a manifest of them through its ManifestBuilder and DigestCoordinator::commit_manifest for a run the real worker accepted; everything after the commit is the real path"
  "seeded: two users and their browser sessions (fixtures/platform-seed.sql)"
  "NOT RUN natively (R5-07): the 100-post cap, the honest partial flag and the withdrawal by absence; they need MTProto"
  "seeded (R5-07): the retention leg inserts two post revisions by SQL, one 12 days old"
  "faked: the Telegram Bot API is a loopback fake (fixtures/fake_bot_api.py), so no message reached Telegram"
  "seeded: the chat of the owner with the bot, by SQL; flow F3 has the way of a real first message"
  "not exercised: leg C, partial acquisition. MTProto cannot be faked without credentials; the repository's executor tests are the evidence"
  "deviations: RATATOSKR__LIMITS__RUN_DEADLINE_SECONDS=60 and a dummy API_HASH; the worker's provider session file is a synthetic encrypted session whose connection fails, so the worker logs provider_unavailable and stays not ready while its bus intake works"
)

# bot_messages TITLE: the text of each message about a digest with that title that the fake Bot API received, one line for each.
bot_messages() { [[ -f "$S/logs/fake-bot.jsonl" ]] && jq -rs --arg title "$1" '[.[] | select((.method | ascii_downcase) == "sendmessage") | .request.text // "" | select(contains($title)) | gsub("\n"; " ")] | .[]' "$S/logs/fake-bot.jsonl"; }

flow_run() {
  infra_fresh || { assert infra_up 'false' "PostgreSQL or NATS did not start"; return; }
  edge_up "$("$S/bin/ratatoskr-telegram-webhook" assertion-key generate "$S/keys/telegram-signing-key")" || { assert edge_started 'false' "Edge did not become ready"; return; }
  assert_s04_durables
  seed_principals
  local row repo role
  for row in "channel-digests|ratatoskr_channel_digests" "knowledge|ratatoskr_knowledge"; do
    IFS='|' read -r repo role <<<"$row"
    pg_role "$repo" "$role" || { assert "role_$role" 'false' "role.sql failed"; return; }
  done
  mkdir -p "$S/blobs/knowledge"
  fake_start fake-openrouter fake_openrouter.py "$FAKE_OPENROUTER_PORT" "$S/logs/fake-openrouter.jsonl" "$S/run"
  conf_knowledge true && conf_api && conf_worker 60 "$U1" || return
  svc_start knowledge
  svc_start api
  svc_wait_ready api 60
  # The API applies the channel-digests schema when it starts; a worker that starts before that exits with Database(Schema). The first harness started both at once.
  svc_start worker
  svc_wait_ready knowledge 90
  local T1 T2 status op rid run2_rid run3_rid
  T1=$(secret browser1)
  T2=$(secret browser2)
  sleep 5
  assert api_ready '[ "$(code 127.0.0.1:9469/ready)" = 200 ]'
  assert api_listener_requires_a_bearer '[ "$(code 127.0.0.1:8098/ready)" = 401 ]'
  info "the worker is not ready without MTProto credentials: $(code 127.0.0.1:9470/ready); its bus intake works"
  assert worker_logs_the_closed_class_and_is_not_silent '[ "$(rg -c "provider_unavailable" "$S/logs/worker.log" || true)" -ge 1 ]' "R3-10 rule 5: the binaries install a tracing subscriber"
  assert api_log_is_not_empty '[ -s "$S/logs/api.log" ]'

  info "leg A: subscription set, the read hop, idempotency"
  status=$(call noauth PUT "$EDGE/v1/channel-digests/subscriptions/smoke_alpha" "" '{"desired_state":"active"}' k0)
  assert no_bearer_is_401 '[ "$status" = 401 ]' "http=$status"
  status=$(call put-sub PUT "$EDGE/v1/channel-digests/subscriptions/smoke_alpha" "$T1" '{"desired_state":"active"}' cd-r3-sub-1)
  op=$(jq -r .operation_id "$EV/put-sub.resp.body")
  assert subscription_set_accepted '[ "$status" = 202 ]' "http=$status"
  assert subscription_operation_succeeded '[ "$(pollop "$op" "$T1" 60 sub)" = succeeded ]'
  status=$(call put-sub-replay PUT "$EDGE/v1/channel-digests/subscriptions/smoke_alpha" "$T1" '{"desired_state":"active"}' cd-r3-sub-1)
  assert replay_returns_the_same_operation '[ "$status" = 202 ] && [ "$(jq -r .operation_id "$EV/put-sub-replay.resp.body")" = "$op" ]'
  status=$(call list-subs GET "$EDGE/v1/channel-digests/subscriptions" "$T1")
  assert read_hop_through_edge_to_the_api_lists_it '[ "$status" = 200 ] && jq -e ".subscriptions[] | select(.channel_username==\"smoke_alpha\" and .enabled==true)" "$EV/list-subs.resp.body" >/dev/null' "http=$status"
  status=$(call list-subs-u2 GET "$EDGE/v1/channel-digests/subscriptions" "$T2")
  assert another_owner_sees_an_empty_list '[ "$status" = 200 ] && [ "$(jq ".subscriptions | length" "$EV/list-subs-u2.resp.body")" = 0 ]'
  svc_stop api
  sleep 10
  assert knowledge_ready_while_the_digest_api_is_stopped '[ "$(code 127.0.0.1:9081/ready)" = 200 ]' "R3-09: reachability of the source does not gate readiness"
  svc_start api
  svc_wait_ready api 60

  info "the worker's schedule registration reached Edge, and a stranger's owner is refused (R2-14)"
  untilt '[ "$(q ratatoskr "select count(*) from operations.schedules where service_name like '"'"'%channel-digests%'"'"'")" -ge 1 ]' 60
  assert schedule_registration_reached_edge '[ "$(q ratatoskr "select count(*) from operations.schedules where service_name like '"'"'%channel-digests%'"'"'")" -ge 1 ]' "$(q ratatoskr "select name from operations.schedules" | tr "\n" ",")"
  assert registration_audited_allowed '[ "$(q ratatoskr "select count(*) from identity.audit_events where action='"'"'schedule.registration'"'"' and outcome='"'"'allowed'"'"'")" -ge 1 ]'
  local schedules_before
  schedules_before=$(q ratatoskr "select count(*) from operations.schedules")
  svc_stop worker
  conf_worker 60 "$("$PY" -c 'import uuid;print(uuid.uuid4())')" || return
  svc_start worker
  untilt '[ "$(q ratatoskr "select count(*) from identity.audit_events where action='"'"'schedule.registration'"'"' and outcome='"'"'denied'"'"'")" -ge 1 ]' 60
  assert unknown_owner_registration_is_audited_denied '[ "$(q ratatoskr "select count(*) from identity.audit_events where action='"'"'schedule.registration'"'"' and outcome='"'"'denied'"'"'")" -ge 1 ]'
  assert edge_logs_the_closed_class '[ "$(rg -c "schedule_owner_unknown" "$S/logs/edge.log" || true)" -ge 1 ]'
  assert no_second_schedule_row '[ "$(q ratatoskr "select count(*) from operations.schedules")" = "$schedules_before" ]'
  svc_stop worker
  conf_worker 60 "$U1" || return
  svc_start worker
  sleep 5

  info "leg Run1: no acquisition possible, the run waits and then fails at its deadline"
  status=$(call post-run1 POST "$EDGE/v1/channel-digests/runs" "$T1" '{"output_language":"en"}' cd-r3-run-1)
  op=$(jq -r .operation_id "$EV/post-run1.resp.body")
  assert run_accepted '[ "$status" = 202 ]' "http=$status"
  sleep 6
  curl -s -H "Authorization: Bearer $T1" "$EDGE/v1/operations/$op" >"$EV/op-early.json"
  assert run_is_queued_awaiting_acquisition_not_acquiring '[ "$(jq -r .status "$EV/op-early.json")" = queued ] && [ "$(jq -r .stage "$EV/op-early.json")" = awaiting_acquisition ]' "status=$(jq -r .status "$EV/op-early.json") stage=$(jq -r .stage "$EV/op-early.json")"
  assert run_ends_failed_at_its_deadline '[ "$(pollop "$op" "$T1" 170 run1)" = failed ] && grep -q run_deadline_exceeded "$EV/op-run1.json"' "$(jq -c "[.status,.stage,.errors]" "$EV/op-run1.json" | cut -c1-200)"
  assert run_row_failed_deadline_exceeded '[ "$(q ratatoskr "select state || '"'"'/'"'"' || coalesce(safe_failure_class, '"'"''"'"') from channel_digests.digest_runs where operation_id='"'"'$op'"'"'")" = failed/deadline_exceeded ]' "$(q ratatoskr "select state, safe_failure_class from channel_digests.digest_runs where operation_id='$op'")"
  assert worker_logged_the_deadline_class '[ "$(rg -c "deadline_exceeded" "$S/logs/worker.log" || true)" -ge 1 ]'

  info "leg Run2 and B: recap with a faulted acquisition hop, everything after the commit is real"
  build_legb || { assert legb_built 'false' "the helper did not build"; return; }
  status=$(call post-run2 POST "$EDGE/v1/channel-digests/runs" "$T1" '{"output_language":"en"}' cd-r3-run-2)
  op=$(jq -r .operation_id "$EV/post-run2.resp.body")
  assert recap_run_accepted '[ "$status" = 202 ]' "http=$status"
  untilt '[ -n "$(q ratatoskr "select run_id from channel_digests.digest_runs where operation_id='"'"'$op'"'"' and state='"'"'accepted'"'"'")" ]' 30
  rid=$(q ratatoskr "select run_id from channel_digests.digest_runs where operation_id='$op' and state='accepted'")
  assert worker_accepted_the_run_from_the_bus '[ -n "$rid" ]' "run $rid"
  run2_rid=$rid
  "$S/bin/legb" "$(db_url ratatoskr_channel_digests)" "$rid" 2>&1 | tee "$EV/legb.txt" | sed -E 's#://[^@]*@#://<redacted>@#'
  assert recap_operation_succeeded '[ "$(pollop "$op" "$T1" 150 run2)" = succeeded ]'
  assert fake_openrouter_received_exactly_one_completion_with_two_refs '[ "$(jq -s "[.[] | select(.family==\"channel_recap\" and .answered==true)] | length" "$S/logs/fake-openrouter.jsonl")" = 1 ]' "$(tail -1 "$S/logs/fake-openrouter.jsonl" | cut -c1-200)"
  status=$(call results GET "$EDGE/v1/channel-digests/results" "$T1")
  local result_id
  result_id=$(jq -r '(.results // .items // [])[0].result_id // empty' "$EV/results.resp.body")
  assert result_listed '[ "$status" = 200 ] && [ -n "$result_id" ]' "http=$status"
  status=$(call result GET "$EDGE/v1/channel-digests/results/$result_id" "$T1")
  assert result_outcome_completed_with_two_citations '[ "$status" = 200 ] && [ "$(jq -r .outcome "$EV/result.resp.body")" = completed ] && [ "$(jq -r .citation_count "$EV/result.resp.body")" = 2 ]' "$(jq -c "{outcome,citation_count,headline:.recap.headline}" "$EV/result.resp.body")"
  status=$(call result-u2 GET "$EDGE/v1/channel-digests/results/$result_id" "$T2")
  assert another_owner_gets_404 '[ "$status" = 404 ]'
  status=$(call result-noauth GET "$EDGE/v1/channel-digests/results/$result_id" "")
  assert no_bearer_gets_401 '[ "$status" = 401 ]'
  assert knowledge_recap_run_completed '[ "$(q ratatoskr "select count(*) from knowledge.channel_recap_runs where state='"'"'completed'"'"'")" = 1 ]'

  info "negatives"
  status=$(call bad-name PUT "$EDGE/v1/channel-digests/subscriptions/Bad-Name" "$T1" '{"desired_state":"active"}' k-bad)
  assert noncanonical_username_400 '[ "$status" = 400 ]' "http=$status"
  status=$(call bad-state PUT "$EDGE/v1/channel-digests/subscriptions/smoke_bravo" "$T1" '{"desired_state":"bogus"}' k-bad2)
  assert invalid_desired_state_400 '[ "$status" = 400 ]' "http=$status"
  status=$(call no-idem PUT "$EDGE/v1/channel-digests/subscriptions/smoke_bravo" "$T1" '{"desired_state":"active"}')
  assert missing_idempotency_key_400 '[ "$status" = 400 ]' "http=$status"
  status=$(call idem-conflict PUT "$EDGE/v1/channel-digests/subscriptions/smoke_alpha" "$T1" '{"desired_state":"inactive"}' cd-r3-sub-1)
  assert key_reuse_with_a_different_body_409 '[ "$status" = 409 ]' "http=$status"
  status=$(call run-replay POST "$EDGE/v1/channel-digests/runs" "$T1" '{"output_language":"en"}' cd-r3-run-2)
  assert run_replay_returns_the_same_operation '[ "$status" = 202 ] && [ "$(jq -r .operation_id "$EV/run-replay.resp.body")" = "$op" ]'
  status=$(call bad-lang POST "$EDGE/v1/channel-digests/runs" "$T1" '{"output_language":"xx"}' k-lang)
  assert invalid_output_language_400 '[ "$status" = 400 ]' "http=$status"

  info "leg Run3: the recap provider fails permanently, the operation still terminates"
  : >"$S/run/fake-fail"
  status=$(call post-run3 POST "$EDGE/v1/channel-digests/runs" "$T1" '{"output_language":"ru"}' cd-r3-run-3)
  op=$(jq -r .operation_id "$EV/post-run3.resp.body")
  untilt '[ -n "$(q ratatoskr "select run_id from channel_digests.digest_runs where operation_id='"'"'$op'"'"' and state='"'"'accepted'"'"'")" ]' 30
  rid=$(q ratatoskr "select run_id from channel_digests.digest_runs where operation_id='$op' and state='accepted'")
  run3_rid=$rid
  "$S/bin/legb" "$(db_url ratatoskr_channel_digests)" "$rid" >"$EV/legb3.txt" 2>&1
  assert provider_failure_ends_the_operation_failed '[ "$(pollop "$op" "$T1" 150 run3)" = failed ] && grep -q "channel_digest.recap.provider_unavailable" "$EV/op-run3.json"' "$(jq -c "[.status,.stage,.errors]" "$EV/op-run3.json" | cut -c1-200)"
  assert run_row_failed_provider_unavailable '[ "$(q ratatoskr "select safe_failure_class from channel_digests.digest_runs where run_id='"'"'$rid'"'"'")" = provider_unavailable ]'
  assert knowledge_recap_run_failed '[ "$(q ratatoskr "select count(*) from knowledge.channel_recap_runs where state='"'"'failed'"'"'")" -ge 1 ]'
  rm -f "$S/run/fake-fail"

  info "leg W: what the page of the web client reads: the capability, the read state of a subscription, the pages of the results and the posts behind a recap"
  local cursor cited
  untilt '[ "$(curl -s -H "Authorization: Bearer $T1" "$EDGE/v1/capabilities" | jq ".capabilities | index(\"channel_digests.manage\") != null")" = true ]' 60
  call digest-capability GET "$EDGE/v1/capabilities" "$T1" >/dev/null
  assert page_the_capability_is_offered 'jq -e ".capabilities | index(\"channel_digests.manage\") != null" "$EV/digest-capability.resp.body" >/dev/null'
  status=$(call page-subs GET "$EDGE/v1/channel-digests/subscriptions" "$T1")
  assert page_a_channel_that_no_session_could_read_is_not_read_yet '[ "$status" = 200 ] && jq -e ".subscriptions[] | select(.channel_username==\"smoke_alpha\") | .read_state==\"not_read_yet\" and (has(\"read_state_at\") | not)" "$EV/page-subs.resp.body" >/dev/null' "$(jq -c '.subscriptions' "$EV/page-subs.resp.body" | cut -c1-240)"
  status=$(call page-first GET "$EDGE/v1/channel-digests/results?page_size=1" "$T1")
  cursor=$(jq -r '.next_cursor // empty' "$EV/page-first.resp.body")
  assert page_the_newest_result_comes_first_and_says_what_failed '[ "$status" = 200 ] && [ -n "$cursor" ] && jq -e --arg run "$run3_rid" "(.results | length) == 1 and .results[0].run_id == \$run and .results[0].outcome == \"failed\" and .results[0].safe_failure_class == \"provider_unavailable\" and .results[0].output_language == \"ru\" and .results[0].trigger == \"on_demand\"" "$EV/page-first.resp.body" >/dev/null' "http=$status $(head -c 300 "$EV/page-first.resp.body")"
  status=$(call page-second GET "$EDGE/v1/channel-digests/results?page_size=1&cursor=$cursor" "$T1")
  assert page_the_cursor_reaches_the_last_result '[ "$status" = 200 ] && jq -e --arg id "$result_id" "(.results | length) == 1 and .results[0].result_id == \$id and (has(\"next_cursor\") | not)" "$EV/page-second.resp.body" >/dev/null' "http=$status $(head -c 300 "$EV/page-second.resp.body")"
  status=$(call page-foreign-cursor GET "$EDGE/v1/channel-digests/results?page_size=1&cursor=$cursor" "$T2")
  assert page_a_cursor_of_another_owner_is_400 '[ "$status" = 400 ]' "http=$status"
  status=$(call page-result GET "$EDGE/v1/channel-digests/results/$result_id" "$T1")
  cited=$(jq -r '[.recap.topics[].citations[], .recap.notable_items[].citations[]] | unique | join(",")' "$EV/page-result.resp.body")
  assert page_every_citation_has_the_public_link_of_its_post '[ "$status" = 200 ] && [ -n "$cited" ] && [ "$(jq -r "[.sources[].citation] | sort | join(\",\")" "$EV/page-result.resp.body")" = "$cited" ] && [ "$(jq -r "[.sources[] | .channel_username + \" \" + .public_link] | sort | join(\",\")" "$EV/page-result.resp.body")" = "smoke_alpha https://t.me/smoke_alpha/101,smoke_bravo https://t.me/smoke_bravo/202" ]' "$(jq -c .sources "$EV/page-result.resp.body" | cut -c1-400)"
  assert page_no_text_of_a_post_leaves_the_service '! grep -q "harbour crane\|tram timetable" "$EV/page-result.resp.body"'

  info "leg R (R5-07): the retention timer nulls stored post bodies older than the window, keeps provenance and digests, and leaves a younger body alone"
  local chan old_rev young_rev
  chan=$(q ratatoskr "select channel_id from channel_digests.channels where username = 'smoke_alpha'")
  old_rev=$("$PY" -c 'import uuid;print(uuid.uuid4())')
  young_rev=$("$PY" -c 'import uuid;print(uuid.uuid4())')
  # SEEDED: two revisions inserted by SQL, one published 12 days ago and one yesterday
  q ratatoskr "insert into channel_digests.post_revisions (revision_id, channel_id, provider_message_id, content_sha256, body, published_at, observed_at, canonical_link) values ('$old_rev', '$chan', 9000001, '$(printf '%064d' 1)', 'old retained body', now() - interval '12 days', now() - interval '12 days', 'https://t.me/smoke_alpha/9000001'), ('$young_rev', '$chan', 9000002, '$(printf '%064d' 2)', 'young retained body', now() - interval '1 day', now() - interval '1 day', 'https://t.me/smoke_alpha/9000002')" >/dev/null
  assert retention_seed_rows_inserted '[ "$(q ratatoskr "select count(*) from channel_digests.post_revisions where revision_id in ('"'"'$old_rev'"'"', '"'"'$young_rev'"'"') and body is not null")" = 2 ]'
  svc_stop worker
  conf_worker 60 "$U1" 8 60 || return
  svc_start worker
  untilt '[ "$(q ratatoskr "select count(*) from channel_digests.post_revisions where revision_id = '"'"'$old_rev'"'"' and body is null and minimized_at is not null")" = 1 ]' 150
  assert old_body_is_nulled_and_minimized_at_set '[ "$(q ratatoskr "select count(*) from channel_digests.post_revisions where revision_id = '"'"'$old_rev'"'"' and body is null and minimized_at is not null")" = 1 ]'
  assert provenance_and_digest_of_the_old_revision_stay '[ "$(q ratatoskr "select count(*) from channel_digests.post_revisions where revision_id = '"'"'$old_rev'"'"' and content_sha256 = '"'"'$(printf '%064d' 1)'"'"' and canonical_link = '"'"'https://t.me/smoke_alpha/9000001'"'"' and published_at is not null")" = 1 ]'
  assert younger_body_is_untouched '[ "$(q ratatoskr "select count(*) from channel_digests.post_revisions where revision_id = '"'"'$young_rev'"'"' and body = '"'"'young retained body'"'"' and minimized_at is null")" = 1 ]'
  info "leg RM (R6-02): a manifest is under the same body retention as a post revision: the timer nulls the text of an old terminal run's manifest, keeps its digest and counts, and the manifest route answers 410 to matching claims"
  local out m_old m_old_sha m_old_sources m_old_channels m_young m_young_sha manifest_body="$EV/manifest-body.bin"
  # manifest_status MANIFEST_ID OWNER RUN DIGEST: the status of the manifest route on the digest API with the service bearer the flow renders for Knowledge and the three claims; the body goes to $manifest_body
  manifest_status() { curl -sS -o "$manifest_body" -w '%{http_code}' -H "Authorization: Bearer $(secret digest)" -H "x-ratatoskr-owner-id: $2" -H "x-ratatoskr-digest-run-id: $3" -H "x-ratatoskr-manifest-digest: $4" "127.0.0.1:8098/v1/manifests/$1"; }
  IFS='|' read -r m_old m_old_sha m_old_sources m_old_channels < <(q ratatoskr "select manifest_id, sha256, source_count, channel_count from channel_digests.digest_manifests where run_id = '$run2_rid'")
  IFS='|' read -r m_young m_young_sha < <(q ratatoskr "select manifest_id, sha256 from channel_digests.digest_manifests where run_id = '$run3_rid'")
  assert manifest_retention_has_two_manifests_committed_by_the_faulted_helper '[ -n "$m_old" ] && [ -n "$m_young" ] && [ "$m_old" != "$m_young" ]' "old=$m_old young=$m_young"
  assert manifest_link_table_holds_the_messages_of_the_old_manifest '[ "$(q ratatoskr "select count(*) from channel_digests.digest_manifest_sources where manifest_id = '"'"'$m_old'"'"'")" -ge 1 ]'
  assert old_manifest_is_served_before_retention '[ "$(manifest_status "$m_old" "$U1" "$run2_rid" "$m_old_sha")" = 200 ] && [ "$(shasum -a 256 <"$manifest_body" | cut -d" " -f1)" = "$m_old_sha" ]'
  # SEEDED: the run of the first manifest is made terminal and its window is moved 40 days back, past the worker's cutoff (RETENTION__BODY_DAYS 8); the manifest and its result row are the ones the faulted helper and the real recap produced
  out=$(q ratatoskr "update channel_digests.digest_runs set state = 'completed', window_start = now() - interval '40 days', window_end = now() - interval '39 days' where run_id = '$run2_rid' returning 1")
  assert manifest_retention_window_rewound_by_sql_seeded '[ "$out" = 1 ]' "rows=$out"
  untilt '[ "$(q ratatoskr "select count(*) from channel_digests.digest_manifests where manifest_id = '"'"'$m_old'"'"' and canonical_text is null and minimized_at is not null")" = 1 ]' 150
  assert old_manifest_text_is_nulled_and_minimized_at_set '[ "$(q ratatoskr "select count(*) from channel_digests.digest_manifests where manifest_id = '"'"'$m_old'"'"' and canonical_text is null and minimized_at is not null")" = 1 ]'
  assert old_manifest_digest_and_counts_are_unchanged '[ "$(q ratatoskr "select count(*) from channel_digests.digest_manifests where manifest_id = '"'"'$m_old'"'"' and sha256 = '"'"'$m_old_sha'"'"' and source_count = $m_old_sources and channel_count = $m_old_channels")" = 1 ]' "sha256=$m_old_sha sources=$m_old_sources channels=$m_old_channels"
  assert minimized_manifest_route_answers_410_with_an_empty_body_to_matching_claims '[ "$(manifest_status "$m_old" "$U1" "$run2_rid" "$m_old_sha")" = 410 ] && [ ! -s "$manifest_body" ]'
  status=$(call page-result-later GET "$EDGE/v1/channel-digests/results/$result_id" "$T1")
  assert page_the_links_stay_when_the_text_of_the_manifest_is_gone '[ "$status" = 200 ] && [ "$(jq -c .sources "$EV/page-result-later.resp.body")" = "$(jq -c .sources "$EV/page-result.resp.body")" ] && [ "$(jq ".sources | length" "$EV/page-result-later.resp.body")" = 2 ]' "http=$status"
  assert minimized_manifest_route_answers_404_to_a_wrong_digest '[ "$(manifest_status "$m_old" "$U1" "$run2_rid" "$(printf "%064d" 0)")" = 404 ]'
  assert minimized_manifest_route_answers_404_to_another_owner '[ "$(manifest_status "$m_old" "$U2" "$run2_rid" "$m_old_sha")" = 404 ]'
  assert younger_manifest_is_untouched_and_served_with_its_exact_text '[ "$(q ratatoskr "select count(*) from channel_digests.digest_manifests where manifest_id = '"'"'$m_young'"'"' and canonical_text is not null and minimized_at is null")" = 1 ] && [ "$(manifest_status "$m_young" "$U1" "$run3_rid" "$m_young_sha")" = 200 ] && [ "$(shasum -a 256 <"$manifest_body" | cut -d" " -f1)" = "$m_young_sha" ]'
  info "NOT RUN natively (R6-02): the withdrawal of a manifest that holds a message deleted upstream needs the MTProto provider (live credentials); the repository's tests are the evidence"
  info "NOT RUN natively (R5-07): the 100-post cap, the honest partial flag and the withdrawal by absence need the MTProto provider (live credentials); the repository's scripted-provider tests are the evidence"
  info "leg S (R4, best-effort): the scheduler fires an occurrence for the schedule the worker registered; the worker creates a scheduled run for the owner"
  pg_set_password ratatoskr_scheduler || return
  conf_scheduler || return
  svc_stop worker
  conf_worker 60 "$U1" 8 60 "* * * * *" || return
  svc_start worker
  pg_role telegram ratatoskr_telegram || { assert role_ratatoskr_telegram 'false' "role.sql failed"; return; }
  mkdir -p "$S/blobs/telegram" "$S/fx/botfiles"
  fake_start fake-bot fake_bot_api.py "$FAKE_BOT_PORT" "$S/logs/fake-bot.jsonl" "$S/fx/botfiles"
  fake_start tap tap_proxy.py "$FAKE_TAP_PORT" 8080 "$S/logs/tap.jsonl"
  conf_telegram || return
  svc_start webhook
  svc_wait_ready webhook 60
  svc_start dispatcher
  svc_wait_ready dispatcher 60
  # SEEDED: the private chat of the owner with the bot, as the first message of the owner makes it. The webhook has made the identity of the owner, without a user.
  q ratatoskr "insert into telegram.identities (telegram_user_id, internal_user_id) values (900700601, '$U1') on conflict (telegram_user_id) do update set internal_user_id = excluded.internal_user_id; insert into telegram.chats (chat_id, type) values (900700601, 'private'); insert into telegram.private_chat_bindings values (900700601, 900700601, now()); insert into telegram.notification_preferences (telegram_user_id, chat_id) values (900700601, 900700601)" >/dev/null
  assert notice_the_chat_of_the_owner_is_seeded '[ "$(q ratatoskr "select count(*) from telegram.notification_preferences join telegram.identities using (telegram_user_id) where internal_user_id = '"'"'$U1'"'"'")" = 1 ]'
  svc_start scheduler
  svc_wait_ready scheduler 60
  untilt '[ "$(q ratatoskr "select count(*) from channel_digests.digest_runs where trigger = '"'"'scheduled'"'"' and owner_id = '"'"'$U1'"'"'")" -ge 1 ]' 170
  assert scheduler_is_ready '[ "$(code 127.0.0.1:9466/health/ready)" = 200 ]'
  assert the_occurrence_command_reached_the_worker_and_created_a_scheduled_run_for_the_owner '[ "$(q ratatoskr "select count(*) from channel_digests.digest_runs where trigger = '"'"'scheduled'"'"' and owner_id = '"'"'$U1'"'"'")" -ge 1 ]' "scheduled runs of the owner: $(q ratatoskr "select count(*) from channel_digests.digest_runs where trigger = 'scheduled' and owner_id = '$U1'"); the final state is not asserted (R4-13: a scheduled run that fails leaves no operation; the provider is down in this flow)"
  assert the_schedule_row_was_occurred '[ "$(q ratatoskr "select count(*) from operations.schedules where service_name like '"'"'%channel-digests%'"'"'")" -ge 1 ]'
  info "leg N: the owner hears in Telegram that a scheduled digest is ready, and once that the next ones failed"
  local scheduled day
  scheduled="trigger = 'scheduled' and owner_id = '$U1'"
  rid=$(q ratatoskr "select run_id from channel_digests.digest_runs where $scheduled and state = 'accepted' order by created_at desc limit 1")
  day=$(q ratatoskr "select to_char(window_end at time zone 'UTC', 'FMDD FMMonth YYYY') from channel_digests.digest_runs where run_id = '$rid'")
  "$S/bin/legb" "$(db_url ratatoskr_channel_digests)" "$rid" >"$EV/legb-scheduled.txt" 2>&1
  assert notice_the_manifest_of_the_scheduled_run_is_committed 'grep -q "^committed manifest" "$EV/legb-scheduled.txt"' "$(tail -1 "$EV/legb-scheduled.txt")"
  untilt '[ -n "$(bot_messages "digest is ready")" ]' 150
  result_id=$(q ratatoskr "select result_id from channel_digests.digest_results where run_id = '$rid'")
  bot_messages "digest is ready" >"$EV/digest-ready.txt"
  assert notice_the_ready_digest_brings_one_message_with_its_day_and_link '[ "$(wc -l <"$EV/digest-ready.txt")" -eq 1 ] && [ -n "$result_id" ] && grep -qF "It covers 2 posts from 2 channels, up to $day." "$EV/digest-ready.txt" && grep -qF "https://read.example.test/digests/$result_id" "$EV/digest-ready.txt"' "$(cat "$EV/digest-ready.txt")"
  untilt '[ "$(q ratatoskr "select count(*) from channel_digests.digest_runs where $scheduled and state = '"'"'failed'"'"' and safe_failure_class = '"'"'deadline_exceeded'"'"'")" -ge 2 ]' 260
  sleep 5
  bot_messages "digest failed" >"$EV/digest-failed.txt"
  assert notice_two_failures_for_one_reason_bring_one_message '[ "$(q ratatoskr "select count(*) from channel_digests.digest_runs where $scheduled and state = '"'"'failed'"'"'")" -ge 2 ] && [ "$(wc -l <"$EV/digest-failed.txt")" -eq 1 ]' "$(cat "$EV/digest-failed.txt")"
  # The flow has on-demand runs that completed and that failed. With the two messages above, the total shows that none of them brought one.
  assert notice_no_on_demand_run_brought_a_message '[ "$(q ratatoskr "select count(distinct state) from channel_digests.digest_runs where trigger = '"'"'on_demand'"'"' and state in ('"'"'completed'"'"', '"'"'partial'"'"', '"'"'failed'"'"')")" -ge 2 ] && [ "$(jq -s "[.[] | select((.method | ascii_downcase) == \"sendmessage\")] | length" "$S/logs/fake-bot.jsonl")" = 2 ]' "$(jq -c "select((.method | ascii_downcase) == \"sendmessage\") | .request.text" "$S/logs/fake-bot.jsonl")"
  assert notice_no_title_or_text_of_a_post_reaches_the_bot '! grep -q "harbour crane\|tram timetable\|smoke_alpha" "$S/logs/fake-bot.jsonl"'
  svc_stop scheduler
  info "leg C (partial acquisition) NOT RUN: MTProto cannot be faked without credentials"
  info "events stream and consumers: $(curl -s "$NATS_MON/jsz?streams=true&consumers=true" | jq -c "[.account_details[].stream_detail[] | {s:.name, msgs:.state.messages}]")"
}
