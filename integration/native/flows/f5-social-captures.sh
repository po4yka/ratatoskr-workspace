#!/usr/bin/env bash
# shellcheck disable=SC2034
# F5 Social captures (Edge, X, Instagram, Threads, Knowledge; R3-02, R3-15). Sourced by run.sh; defines the flow, runs nothing.
#
# Provenance: the X legs follow the by-hand X capture smoke (.workspaces/XR-021/smoke/xcapp: the capture shape of the browser extension, a fake HTTPS X API behind a throwaway CA), which ended at the TLS leg in Round 2 and was fixed by R3-15; the lane-authority legs (R3-02) are of Round 3. The other legs were written new when Instagram and Threads stopped asking Meta about a capture and X began to take the text of the extension: they check docs/specs/capture-intake.md of ratatoskr-instagram, docs/specs/explicit-capture-intake.md of ratatoskr-threads, docs/specs/explicit-capture.md of ratatoskr-x, the data-export-import.md of the first two, and content-capture.md, social-export-acceptance.md and library-api.md of ratatoskr-platform. See README.md for the verdicts.

FLOW_ID=f5
FLOW_TITLE="Social captures: X, Instagram, Threads lanes, the text of the extension and its analysis, sent links, Data Exports, cross-lane report authority"
FLOW_BINARIES=("platform:ratatoskr-edge render-nats-config" "knowledge:ratatoskr-knowledge-service" "x:ratatoskr-x" "instagram:ratatoskr-instagram-archive" "threads:ratatoskr-threads-archive")
FLOW_PORTS="$INFRA_PORTS 8091 9081 8094 9087 8095 9082 8101 9084 $FAKE_X_PORT $FAKE_OPENROUTER_PORT"
FLOW_REPOS="platform knowledge x instagram threads"
FLOW_EVIDENCE="2026-12-25 through run.sh (176 assertions); see README.md"
FLOW_HONESTY=(
  "faked: the X API is a loopback HTTPS fake behind a throwaway CA (X's EXTRA_CA_FILE is the one documented TLS seam, R3-15); everything it returns is faked provider content"
  "faked: OpenRouter is the loopback fake, so an analysis says that the chain works and nothing about its quality"
  "seeded: two users, a browser session of each and a browser_extension device with a device session (fixtures/platform-seed.sql); the pairing API is exercised in F1"
  "synthetic: the captured texts are written here in the shape that the browser extension sends; the extension itself did not run. The two Data Exports come from fixtures/social_exports.py in the new shape of docs/plans/social-export-shapes.md, and no real export was read"
  "deviation: Knowledge runs with the recap disabled. It starts late, so that the waiting stage of a capture is seen while nobody can end it, and so that a capture without a text and a sent link are seen to end without Knowledge"
  "deviation: X runs four times: as the example is shipped, with the paid read, without the throwaway CA, so that every call fails TLS, and with a daily limit that is used up. A link that keeps failing is asked for five times in about 40 minutes; the flow sees two attempts and then the used-up limit"
  "NOT RUN: a rejected token and used-up credits of the X API; the bookmarks of X and the own posts of Threads, which need an app and an account; a second portion of an import (an hour); the browser extension's capture client module against the live Edge"
  "NOT RUN: the removal of a captured post. The libraries of the three services implement it, and no route or command starts it"
  "NOT OBSERVED: that Instagram and Threads send nothing to Meta. They have no key and no client for a capture, and the harness does not watch their connections"
  "the cross-lane reports are published with the X identity's real seed by fixtures/natsprobe.py; the Instagram and Threads services are stopped for those legs, so that the operation stays without a report of its own"
)

# capture_social NAME PROVIDER URL KEY [TEXT [CAPTURED_AT]]: a capture of the browser extension, with the text of the post when there is one.
capture_social() {
  local name=$1 provider=$2 url=$3 key=$4 text=${5:-} at=${6:-$(date -u +%Y-%m-%dT%H:%M:%SZ)} body
  body=$(jq -nc --arg url "$url" --arg p "$provider" --arg at "$at" --arg text "$text" '{social:({acquisition:"browser_extension",captured_at:$at,provider:$p,saved_authority:"explicit_user_capture"} + (if $text == "" then {} else {text:$text} end)),url:$url}')
  call "$name" POST "$EDGE/v1/captures" "$DEV" "$body" "$key"
}

# A link without a social object, as the web client, a phone or the bot sends it.
capture_plain() {
  local name=$1 url=$2 key=$3
  call "$name" POST "$EDGE/v1/captures" "$WEB" "$(jq -nc --arg url "$url" '{url:$url}')" "$key"
}

op_of() { jq -r .operation_id "$EV/$1.resp.body"; }
reporter_of() { q ratatoskr "select coalesce(reporter, '') from operations.operations where operation_id='$1'"; }
fact_count() { "$PY" -I "$NATIVE_ROOT/fixtures/natsprobe.py" messages "$S/nk/edge.nkey" ratatoskr_events "$1" | jq -s "[.[] | select($2)] | length"; }
# social_facts PROVIDER FILTER: how many captured and updated facts of this provider for user 1 match a jq filter.
social_facts() {
  local mine=".producer == \"ratatoskr-$1\" and .tenant_id == \"user:$U1\" and ($2)"
  printf '%s' $(($(fact_count evt.social.source.captured.v1 "$mine") + $(fact_count evt.social.source.updated.v1 "$mine")))
}

documents_of() { q ratatoskr "select count(*) from knowledge.search_documents where document_id = '$1'"; }

# The present "status/stage" of an operation.
op_state() { curl -s -H "Authorization: Bearer $WEB" "$EDGE/v1/operations/$1" | jq -r '"\(.status)/\(.stage // "")"'; }

# follow OPERATION MAX_SECONDS TAG: reads the progress stream of an operation, as a client does, until the operation ends or the time is up, and prints its "status/stage" entries in their order. The stream replays what was recorded before it opened, so a stage that lasted a moment is seen too, and it is one request of the 120 a minute that Edge gives a user. Saves the frames and the snapshot after them.
follow() {
  curl -sN --max-time "$2" -H "Authorization: Bearer $WEB" "$EDGE/v1/operations/$1/events" >"$EV/events-$3.txt"
  curl -s -H "Authorization: Bearer $WEB" "$EDGE/v1/operations/$1" >"$EV/op-$3.json"
  sed -n 's/^data: *//p' "$EV/events-$3.txt" | jq -rs 'map("\(.status)/\(.stage // "")") | join(" ")'
}

# ends_with SEEN ENTRY...: the progress that follow printed ends with these entries. What a service reports before them differs: Threads says capture_queued first, and Instagram says nothing.
ends_with() { local seen=$1; shift; [[ " $seen" == *" $*" ]]; }

# result_of TAG KIND: the target of the first result of a kind in the saved snapshot of an operation, without its entity prefix.
result_of() { jq -r --arg k "$2" '[.results[]? | select(.result_kind == $k) | .target] | first // "" | sub("^[^:]*:"; "")' "$EV/op-$1.json"; }
result_kinds() { jq -r '[.results[]?.result_kind] | sort | join(",")' "$EV/op-$1.json"; }

# read_post PROVIDER SOURCE_ID TAG [TOKEN]: one post through the read route of its service behind Edge; body_of TAG FILTER: a value of a saved answer.
read_post() { call "post-$3" GET "$EDGE/v1/$1/posts/$2" "${4:-$WEB}"; }
body_of() { jq -r "$2" "$EV/$1.resp.body"; }
# read_analysis SOURCE_ID TAG: the library lookup that leads from a source to its analysis.
read_analysis() { call "analysis-$2" GET "$EDGE/v1/library/sources/social/$1/analysis" "$WEB"; }
provider_calls() { jq -s '[.[] | select(.family == "social")] | length' "$S/logs/fake-openrouter.jsonl"; }

# The invented posts of the capture legs. Every text holds the word smokewort, which no log may hold.
x_status() { case $1 in Csmoketext1) printf 1700000000000000771 ;; Csmokesent1) printf 1700000000000000772 ;; Csmokebare1) printf 1700000000000000773 ;; esac; }
social_link() { case $1 in instagram) printf 'https://www.instagram.com/p/%s/' "$2" ;; threads) printf 'https://www.threads.net/@ada/post/%s' "$2" ;; x) printf 'https://x.com/ada/status/%s' "$(x_status "$2")" ;; esac; }
social_word() { case $1 in instagram) printf 'larkspur' ;; threads) printf 'foxglove' ;; x) printf 'nasturtium' ;; esac; }
social_text() { printf 'The first smokewort note about a %s café.\nIt has a second line.' "$(social_word "$1")"; }
social_text_changed() { printf 'A corrected smokewort note about a %s café.' "$(social_word "$1")"; }
# The last text that Platform accepts. The clock of its browser is wrong, and that clock orders nothing.
social_text_last() { printf 'The last smokewort note about a %s café, from a slow clock.' "$(social_word "$1")"; }
# x_requests STATUS_ID: how often X asked the fake API for a post.
x_requests() { jq -s --arg id "$1" '[.[] | select(.kind == "request" and .ids[0] == $id)] | length' "$S/logs/fake-x.jsonl"; }
x_offers() { curl -s 127.0.0.1:8094/v1/capabilities | jq -r '.capabilities | sort | join(",")'; }

# A capture with a text while Knowledge does not run: the operation waits, and the post is in the library of its service already.
text_capture_waits() {
  local p=$1 status op text link source
  text=$(social_text "$p") link=$(social_link "$p" Csmoketext1)
  status=$(capture_social "$p-text" "$p" "$link" "smoke-$p-text" "$text")
  op=$(op_of "$p-text")
  assert "${p}_capture_with_text_accepted" '[ "$status" = 202 ]' "http=$status"
  untilt '[ "$(op_state "$op")" = running/analysis ]' 60
  follow "$op" 3 "$p-text-waiting" >/dev/null
  assert "${p}_capture_with_text_waits_for_the_analysis" '[ "$(jq -r "\"\(.status)/\(.stage)\"" "$EV/op-$p-text-waiting.json")" = running/analysis ] && [ "$(result_kinds "$p-text-waiting")" = social.post ]' "$(jq -c '[.status,.stage,.results]' "$EV/op-$p-text-waiting.json" | cut -c1-250)"
  source=$(result_of "$p-text-waiting" social.post)
  status=$(read_post "$p" "$source" "$p-text")
  assert "${p}_waiting_post_is_readable_with_its_text" '[ "$status" = 200 ] && [ "$(body_of "post-$p-text" .text)" = "$text" ] && [ "$(body_of "post-$p-text" .permalink)" = "$link" ] && [ "$(body_of "post-$p-text" .acquisition.method)" = browser_extension ]' "http=$status $(head -c 300 "$EV/post-$p-text.resp.body")"
  untilt '[ "$(social_facts "$p" ".operation_id == \"$op\"")" -ge 1 ]' 30
  assert "${p}_source_fact_hands_the_operation_over" '[ "$(social_facts "$p" ".operation_id == \"$op\" and .social_source_id == \"$source\" and .has_text")" = 1 ]'
}

# A capture without a text, and a link that the user sent: nobody can analyse them, so the service ends both itself. Knowledge does not run yet.
textless_captures_end() {
  local p=$1 name=$2 url=$3 canonical=$4 method=$5 status op seen source
  if [[ "$method" == sent_link ]]; then status=$(capture_plain "$p-$name" "$url" "smoke-$p-$name"); else status=$(capture_social "$p-$name" "$p" "$url" "smoke-$p-$name"); fi
  op=$(op_of "$p-$name")
  assert "${p}_${name}_accepted_in_its_lane" '[ "$status" = 202 ] && [ "$(reporter_of "$op")" = "ratatoskr-$p" ]' "http=$status reporter=$(reporter_of "$op")"
  seen=$(follow "$op" 60 "$p-$name")
  assert "${p}_${name}_ends_succeeded_by_the_service" 'ends_with "$seen" succeeded/capture_preserved && [[ "$seen" != */analysis* ]] && [ "$(result_kinds "$p-$name")" = social.post ]' "progress: $seen; results: $(result_kinds "$p-$name")"
  source=$(result_of "$p-$name" social.post)
  status=$(read_post "$p" "$source" "$p-$name")
  assert "${p}_${name}_is_listed_without_a_text" '[ "$status" = 200 ] && [ "$(body_of "post-$p-$name" ".text // \"none\"")" = none ] && [ "$(body_of "post-$p-$name" .permalink)" = "$canonical" ] && [ "$(body_of "post-$p-$name" .acquisition.method)" = "$method" ]' "http=$status $(head -c 300 "$EV/post-$p-$name.resp.body")"
  if [[ "$p" == x ]]; then
    # X publishes a fact only about a post with a text.
    sleep 3
    assert "x_${name}_publishes_no_fact" '[ "$(social_facts x ".social_source_id == \"$source\"")" = 0 ]'
    return 0
  fi
  untilt '[ "$(social_facts "$p" ".social_source_id == \"$source\"")" -ge 1 ]' 30
  assert "${p}_${name}_fact_names_no_operation" '[ "$(social_facts "$p" ".social_source_id == \"$source\" and .operation_id == null and (.has_text | not)")" = 1 ] && [ "$(social_facts "$p" ".social_source_id == \"$source\"")" = 1 ]'
}

# Knowledge runs now and ends the operation that waited; the analysis is in the library.
text_capture_is_analysed() {
  local p=$1 seen source analysis text status
  text=$(social_text "$p")
  seen=$(follow "$(op_of "$p-text")" 120 "$p-text")
  assert "${p}_operation_ends_succeeded_after_the_waiting_stage" 'ends_with "$seen" running/analysis succeeded/ && [ "$(result_kinds "$p-text")" = knowledge.analysis,social.post ]' "progress: $seen; results: $(result_kinds "$p-text")"
  source=$(result_of "$p-text" social.post)
  analysis=$(result_of "$p-text" knowledge.analysis)
  status=$(read_analysis "$source" "$p-text")
  assert "${p}_source_leads_to_the_analysis_of_the_operation" '[ "$status" = 200 ] && [ -n "$analysis" ] && [ "$(body_of "analysis-$p-text" .analysis_id)" = "$analysis" ]' "http=$status analysis=$analysis $(head -c 200 "$EV/analysis-$p-text.resp.body")"
  status=$(call "item-$p-text" GET "$EDGE/v1/library/items/$analysis" "$WEB")
  assert "${p}_analysis_is_grounded_in_the_captured_text" '[ "$status" = 200 ] && jq -e --arg text "$text" ".family == \"social\" and .contract_version == \"social_analysis_v1\" and (.result.evidence_excerpt as \$e | (\$e | length) > 0 and (\$text | contains(\$e)))" "$EV/item-$p-text.resp.body" >/dev/null' "http=$status $(head -c 300 "$EV/item-$p-text.resp.body")"
  status=$(call "search-$p-text" GET "$EDGE/v1/library/search?q=$(social_word "$p")" "$WEB")
  assert "${p}_analysis_is_found_by_a_search" '[ "$status" = 200 ] && jq -e --arg id "$analysis" ".items | map(.analysis_id) | index(\$id) != null" "$EV/search-$p-text.resp.body" >/dev/null' "http=$status $(head -c 300 "$EV/search-$p-text.resp.body")"
  status=$(read_post "$p" "$source" "$p-foreign" "$WEB2")
  assert "${p}_post_is_hidden_from_another_user" '[ "$status" = 404 ]' "http=$status"
}

# recapture PROVIDER NAME TEXT CAPTURED_AT: captures the post of text_capture_waits again and follows the operation; sets RECAPTURE_SEEN, RECAPTURE_ANALYSIS and RECAPTURE_SOURCE.
recapture() {
  local p=$1 name=$2
  capture_social "$p-$name" "$p" "$(social_link "$p" Csmoketext1)" "smoke-$p-$name" "${@:3}" >/dev/null
  RECAPTURE_SEEN=$(follow "$(op_of "$p-$name")" 90 "$p-$name")
  RECAPTURE_ANALYSIS=$(result_of "$p-$name" knowledge.analysis)
  RECAPTURE_SOURCE=$(result_of "$p-$name" social.post)
}

text_recaptures() {
  local p=$1 source first second calls status
  source=$(result_of "$p-text" social.post)
  first=$(result_of "$p-text" knowledge.analysis)
  calls=$(provider_calls)
  recapture "$p" same "$(social_text "$p")"
  assert "${p}_same_text_again_ends_with_the_same_analysis" 'ends_with "$RECAPTURE_SEEN" running/analysis succeeded/ && [ "$RECAPTURE_ANALYSIS" = "$first" ] && [ "$RECAPTURE_SOURCE" = "$source" ]' "progress: $RECAPTURE_SEEN; analysis $first -> $RECAPTURE_ANALYSIS"
  recapture "$p" again-without-text
  assert "${p}_capture_without_text_ends_with_the_analysis_of_the_known_text" 'ends_with "$RECAPTURE_SEEN" running/analysis succeeded/ && [ "$RECAPTURE_ANALYSIS" = "$first" ] && [ "$RECAPTURE_SOURCE" = "$source" ]' "progress: $RECAPTURE_SEEN; analysis $first -> $RECAPTURE_ANALYSIS"
  assert "${p}_known_text_costs_no_second_provider_call" '[ "$(provider_calls)" = "$calls" ]' "social calls $calls -> $(provider_calls)"
  recapture "$p" changed "$(social_text_changed "$p")"
  second=$RECAPTURE_ANALYSIS
  status=$(read_analysis "$source" "$p-changed")
  assert "${p}_another_text_gets_an_analysis_of_its_own" 'ends_with "$RECAPTURE_SEEN" running/analysis succeeded/ && [ -n "$second" ] && [ "$second" != "$first" ] && [ "$RECAPTURE_SOURCE" = "$source" ]' "progress: $RECAPTURE_SEEN; analysis $first -> $second"
  assert "${p}_source_leads_to_the_analysis_of_the_new_text" '[ "$status" = 200 ] && [ "$(body_of "analysis-$p-changed" .analysis_id)" = "$second" ]' "http=$status $(head -c 200 "$EV/analysis-$p-changed.resp.body")"
  recapture "$p" last "$(social_text_last "$p")" 2026-01-01T00:00:00Z
  assert "${p}_text_accepted_last_wins_whatever_its_browser_clock_says" 'ends_with "$RECAPTURE_SEEN" running/analysis succeeded/ && [ -n "$RECAPTURE_ANALYSIS" ] && [ "$RECAPTURE_ANALYSIS" != "$second" ] && [ "$(read_analysis "$source" "$p-last")" = 200 ] && [ "$(body_of "analysis-$p-last" .analysis_id)" = "$RECAPTURE_ANALYSIS" ]' "progress: $RECAPTURE_SEEN; analysis $second -> $RECAPTURE_ANALYSIS"
  status=$(read_post "$p" "$source" "$p-last")
  assert "${p}_post_shows_the_text_accepted_last" '[ "$status" = 200 ] && [ "$(body_of "post-$p-last" .text)" = "$(social_text_last "$p")" ]' "http=$status $(head -c 300 "$EV/post-$p-last.resp.body")"
  status=$(call "posts-$p-recaptured" GET "$EDGE/v1/$p/posts?limit=100" "$WEB")
  assert "${p}_recaptured_post_is_one_item" '[ "$status" = 200 ] && [ "$(body_of "posts-$p-recaptured" "[.items[] | select(.permalink == \"$(social_link "$p" Csmoketext1)\")] | length")" = 1 ]' "http=$status items: $(body_of "posts-$p-recaptured" '.items | length')"
}

# The link that the user sent has no analysis until the extension brings the text of the post.
sent_link_gets_its_text() {
  local p=$1 source status seen
  source=$(result_of "$p-sent" social.post)
  status=$(read_analysis "$source" "$p-sent")
  assert "${p}_sent_link_has_no_analysis" '[ "$status" = 404 ]' "http=$status $(head -c 200 "$EV/analysis-$p-sent.resp.body")"
  status=$(capture_social "$p-sent-text" "$p" "$(social_link "$p" Csmokesent1)" "smoke-$p-sent-text" "A smokewort text that follows the sent link.")
  seen=$(follow "$(op_of "$p-sent-text")" 90 "$p-sent-text")
  assert "${p}_text_after_a_sent_link_is_analysed" '[ "$status" = 202 ] && ends_with "$seen" running/analysis succeeded/ && [ "$(result_of "$p-sent-text" social.post)" = "$source" ] && [ "$(read_analysis "$source" "$p-sent-text")" = 200 ]' "http=$status progress: $seen; source $source -> $(result_of "$p-sent-text" social.post)"
  status=$(read_post "$p" "$source" "$p-sent-text")
  assert "${p}_sent_post_has_its_text_now" '[ "$status" = 200 ] && [ "$(body_of "post-$p-sent-text" .text)" = "A smokewort text that follows the sent link." ] && [ "$(body_of "post-$p-sent-text" .acquisition.method)" = browser_extension ]' "http=$status $(head -c 300 "$EV/post-$p-sent-text.resp.body")"
}

export_is_offered() { call "capabilities-$1" GET "$EDGE/v1/capabilities" "$WEB" >/dev/null; jq -e --arg c "social_exports.$1" '.capabilities | index($c) != null' "$EV/capabilities-$1.resp.body" >/dev/null; }
# imported_source PROVIDER CODE: the source_id of the listed post that a Data Export brought.
imported_source() { body_of "posts-$1-export" "[.items[] | select((.permalink | contains(\"$2\")) and .acquisition.method == \"data_export\") | .source_id] | first // \"\""; }

# export_leg PROVIDER END_STATE: a Data Export of three posts through the upload steps of Edge (fixtures/social_exports.py): one that the flow captured, one with a text and one without.
export_leg() {
  local p=$1 end_state=$2 id status new bare again facts captured
  local from_export='.acquisition == "data_export"'
  captured=$(result_of "$p-text" social.post)
  untilt 'export_is_offered "$p"' 60
  assert "${p}_export_upload_is_offered" 'export_is_offered "$p"' "$(body_of "capabilities-$p" '.capabilities | join(",")')"
  upload_archive "$p" "$S/fx/$p-export.zip" "$WEB" social-exports "$p-export"
  id=$(result_of "$p-export" social_export.import)
  assert "${p}_export_operation_ends_succeeded_with_the_import" '[ "$ARCHIVE_STATUS" = succeeded ] && [ -n "$id" ] && [ "$(result_kinds "$p-export")" = social_export.import ]' "$ARCHIVE_STATUS $(jq -c '[.results,.warnings,.errors]' "$EV/op-$p-export.json" | cut -c1-300)"
  status=$(call "export-$p" GET "$EDGE/v1/$p/data-exports/$id" "$WEB")
  assert "${p}_export_report_counts_its_posts" '[ "$status" = 200 ] && [ "$(body_of "export-$p" "[.state, .records.posts, .completeness.matched, .completeness.export_only, .completeness.not_comparable] | map(tostring) | join(\" \")")" = "$end_state 3 1 2 0" ]' "http=$status $(head -c 600 "$EV/export-$p.resp.body")"
  status=$(call "posts-$p-export" GET "$EDGE/v1/$p/posts?limit=100" "$WEB")
  new=$(imported_source "$p" Cexportnew1)
  bare=$(imported_source "$p" Cexportbare1)
  assert "${p}_exported_posts_are_listed" '[ "$status" = 200 ] && [ -n "$new" ] && [ -n "$bare" ]' "http=$status $(body_of "posts-$p-export" '[.items[] | "\(.permalink) \(.acquisition.method)"] | join(", ")')"
  status=$(read_post "$p" "$new" "$p-exported")
  assert "${p}_exported_text_is_repaired" '[ "$status" = 200 ] && [ "$(body_of "post-$p-exported" .text)" = "A smokewort café that only the export names." ] && [ "$(body_of "post-$p-exported" .acquisition.data_export_id)" = "$id" ]' "http=$status $(head -c 300 "$EV/post-$p-exported.resp.body")"
  status=$(read_post "$p" "$captured" "$p-captured-and-exported")
  assert "${p}_export_does_not_replace_the_newer_captured_text" '[ "$status" = 200 ] && [ "$(body_of "post-$p-captured-and-exported" .text)" = "$(social_text_last "$p")" ]' "http=$status $(head -c 300 "$EV/post-$p-captured-and-exported.resp.body")"
  untilt '[ "$(read_analysis "$new" "$p-exported")" = 200 ]' 90
  assert "${p}_exported_text_is_analysed" '[ "$(body_of "analysis-$p-exported" ".analysis_id // \"\"")" != "" ]' "$(head -c 200 "$EV/analysis-$p-exported.resp.body")"
  status=$(read_analysis "$bare" "$p-exported-bare")
  assert "${p}_exported_post_without_text_has_no_analysis" '[ "$status" = 404 ]' "http=$status $(head -c 200 "$EV/analysis-$p-exported-bare.resp.body")"
  facts=$(social_facts "$p" "$from_export")
  assert "${p}_facts_of_the_export_name_no_operation" '[ "$facts" -ge 2 ] && [ "$(social_facts "$p" "$from_export and .operation_id != null")" = 0 ]' "facts: $facts"
  printf '%s\n' "$facts" >"$EV/$p-export-facts.txt"
  # The digest names the same archive, and another tag makes another idempotency key, so this is a second operation.
  upload_archive "$p" "$S/fx/$p-export.zip" "$WEB" social-exports "$p-export-again"
  again=$(result_of "$p-export-again" social_export.import)
  sleep 8
  assert "${p}_same_archive_again_is_the_same_import_and_publishes_nothing" '[ "$ARCHIVE_STATUS" = succeeded ] && [ "$again" = "$id" ] && [ "$(op_of "$p-export-prepare")" != "$(op_of "$p-export-again-prepare")" ] && [ "$(social_facts "$p" "$from_export")" = "$facts" ]' "$ARCHIVE_STATUS $id -> $again; facts $facts -> $(social_facts "$p" "$from_export")"
}

flow_run() {
  infra_fresh || { assert infra_up 'false' "PostgreSQL or NATS did not start"; return; }
  edge_up || { assert edge_started 'false' "Edge did not become ready"; return; }
  assert_s04_durables
  seed_principals
  DEV=$(secret device) WEB=$(secret browser1) WEB2=$(secret browser2)
  local row repo role provider
  for row in "x|ratatoskr_x" "instagram|ratatoskr_instagram" "threads|ratatoskr_threads" "knowledge|ratatoskr_knowledge"; do
    IFS='|' read -r repo role <<<"$row"
    pg_role "$repo" "$role" || { assert "role_$role" 'false' "role.sql failed"; return; }
  done
  mkdir -p "$S/blobs/knowledge"
  "$PY" -I "$NATIVE_ROOT/fixtures/make_pki.py" "$S/pki" || return
  "$PY" -I "$NATIVE_ROOT/fixtures/social_exports.py" "$S/fx" || return
  : >"$S/run/deleted.list"
  fake_start fake-x fake_x_api.py "$FAKE_X_PORT" "$S/pki/leaf.pem" "$S/pki/leaf.key" "$S/logs/fake-x.jsonl" "$S/run/deleted.list"
  conf_x && conf_instagram && conf_threads || return
  svc_start x
  svc_start instagram
  svc_start threads
  svc_wait_ready x 60
  svc_wait_ready instagram 60
  svc_wait_ready threads 60
  assert services_ready '[ "$(code 127.0.0.1:9087/health/ready)" = 200 ] && [ "$(code 127.0.0.1:9082/health/ready)" = 200 ] && [ "$(code 127.0.0.1:9084/health/ready)" = 200 ]'

  local status xop xop2
  info "a capture with the text of the extension: the operation waits for Knowledge, which does not run yet"
  for provider in x instagram threads; do text_capture_waits "$provider"; done

  info "X without a paid key: a link is kept without a text, and nobody asks X"
  assert x_offers_no_link_reading_without_a_key '[ "$(x_offers)" = capture.text,posts.read ]' "$(x_offers)"
  textless_captures_end x bare "$(social_link x Csmokebare1)" "$(social_link x Csmokebare1)" browser_extension
  textless_captures_end x sent "https://twitter.com/ada/status/$(x_status Csmokesent1)?s=20" "$(social_link x Csmokesent1)" sent_link
  assert x_was_not_asked_without_a_key '! grep -q "\"kind\": \"request\"" "$S/logs/fake-x.jsonl"'

  info "Instagram and Threads without a text, from the extension and as a sent link: the service ends the operation itself"
  textless_captures_end instagram bare "https://www.instagram.com/p/Csmokebare1/" "https://www.instagram.com/p/Csmokebare1/" browser_extension
  textless_captures_end threads bare "https://www.threads.com/@ada/post/Csmokebare1" "https://www.threads.net/@ada/post/Csmokebare1" browser_extension
  textless_captures_end instagram sent "https://instagram.com/p/Csmokesent1/?igsh=c21va2U" "https://www.instagram.com/p/Csmokesent1/" sent_link
  textless_captures_end threads sent "https://www.threads.com/@ada/post/Csmokesent1?xmt=c21va2U" "https://www.threads.net/@ada/post/Csmokesent1" sent_link

  info "Threads: a permalink with an escaped query is accepted and recorded under its canonical permalink (R4-07)"
  textless_captures_end threads escaped_query "https://www.threads.net/@author/post/AbCd1?xmt=a%3Db" "https://www.threads.net/@author/post/AbCd1" browser_extension
  status=$(capture_social th4 threads "https://www.threads.net/@author/post/AbCd2?q=caf$(printf '\303\251')" smoke-th4)
  if [[ "$status" == 202 ]]; then
    follow "$(op_of th4)" 60 th4 >/dev/null
    read_post threads "$(result_of th4 social.post)" th4 >/dev/null
    assert threads_non_ascii_query_byte_records_the_canonical_permalink '[ "$(body_of post-th4 .permalink)" = "https://www.threads.net/@author/post/AbCd2" ]'
  else
    info "a non-ASCII query byte was refused by Edge before the Threads lane (http=$status): the Threads grammar leg for that byte is NOT RUN"
  fi

  info "X with a paid key: a link without a text is read once, and Knowledge gets its text"
  svc_stop x
  conf_x 500 || return
  svc_start x
  svc_wait_ready x 60
  assert x_offers_link_reading_with_a_key '[ "$(x_offers)" = capture.link,capture.text,posts.read ]' "$(x_offers)"
  status=$(capture_social x1 x "https://x.com/ada/status/1700000000000000001" smoke-x1)
  xop=$(op_of x1)
  assert x_com_accepted '[ "$status" = 202 ]' "http=$status"
  status=$(capture_plain x2 "https://twitter.com/ada/status/1700000000000000002" smoke-x2)
  xop2=$(op_of x2)
  assert twitter_com_accepted_as_a_sent_link '[ "$status" = 202 ]' "http=$status"
  untilt '[ "$(op_state "$xop")" = running/analysis ] && [ "$(op_state "$xop2")" = running/analysis ]' 60
  assert x_links_are_read_and_wait_for_the_analysis '[ "$(op_state "$xop")" = running/analysis ] && [ "$(op_state "$xop2")" = running/analysis ]' "$(op_state "$xop") $(op_state "$xop2")"
  assert each_x_link_was_asked_for_once_with_the_token '[ "$(x_requests 1700000000000000001)" = 1 ] && [ "$(x_requests 1700000000000000002)" = 1 ] && [ "$(jq -s "[.[] | select(.kind==\"request\" and .auth_bearer==true)] | length" "$S/logs/fake-x.jsonl")" = 2 ]'

  info "the lane each operation was dispatched to is recorded (R3-02)"
  assert x_operations_carry_the_x_lane '[ "$(reporter_of "$xop")" = ratatoskr-x ] && [ "$(reporter_of "$xop2")" = ratatoskr-x ]'
  assert instagram_operation_carries_the_instagram_lane '[ "$(reporter_of "$(op_of instagram-text)")" = ratatoskr-instagram ]'
  assert threads_operation_carries_the_threads_lane '[ "$(reporter_of "$(op_of threads-text)")" = ratatoskr-threads ]'

  info "X: posts that are deleted at X"
  local kept
  kept=$(result_of x-bare social.post)
  printf '1700000000000000404\n%s\n1700000000000000002\n' "$(x_status Csmokebare1)" >>"$S/run/deleted.list"
  capture_social x404 x "https://x.com/ada/status/1700000000000000404" smoke-x404 >/dev/null
  status=$(pollop "$(op_of x404)" "$DEV" 90 x404)
  assert deleted_post_ends_failed '[ "$status" = failed ] && grep -q "social.source.deleted" "$EV/op-x404.json"' "$(jq -c "[.status,.errors]" "$EV/op-x404.json" | cut -c1-200)"
  capture_social x-bare-deleted x "$(social_link x Csmokebare1)" smoke-x-bare-deleted >/dev/null
  status=$(pollop "$(op_of x-bare-deleted)" "$DEV" 90 x-bare-deleted)
  assert kept_link_of_a_deleted_post_ends_failed '[ "$status" = failed ] && grep -q "social.source.deleted" "$EV/op-x-bare-deleted.json"' "$(jq -c "[.status,.errors]" "$EV/op-x-bare-deleted.json" | cut -c1-200)"
  status=$(read_post x "$kept" x-bare-deleted)
  assert kept_link_of_a_deleted_post_leaves_the_list '[ -n "$kept" ] && [ "$status" = 404 ]' "http=$status"
  capture_social x2again x "https://twitter.com/ada/status/1700000000000000002" smoke-x2-again >/dev/null
  untilt '[ "$(op_state "$(op_of x2again)")" = running/analysis ]' 60
  assert post_with_a_known_text_is_not_asked_for_again '[ "$(op_state "$(op_of x2again)")" = running/analysis ] && [ "$(x_requests 1700000000000000002)" = 1 ]' "$(op_state "$(op_of x2again)"), requests: $(x_requests 1700000000000000002)"
  assert no_removal_is_published_about_a_source_that_had_no_fact '[ "$(fact_count evt.social.source.removed.v1 true)" = 0 ]'

  info "X: a transport failure is tried again, and a used-up daily limit keeps the link"
  svc_stop x
  conf_x 500 untrusted || return
  svc_start x
  svc_wait_ready x 60
  capture_social xtls x "https://x.com/ada/status/1700000000000000505" smoke-xtls >/dev/null
  local tls_op attempts
  tls_op=$(op_of xtls)
  tls_attempts() { q ratatoskr "select coalesce(max(attempts), 0) from x_archive.explicit_captures where operation_id = '$tls_op'"; }
  untilt '[ "$(tls_attempts)" -ge 2 ]' 150
  attempts=$(tls_attempts)
  assert transport_failure_is_retried_with_backoff_not_reported_early '[ "$attempts" -ge 2 ] && [[ "$(op_state "$tls_op")" == queued/* ]]' "attempts: $attempts, $(op_state "$tls_op")"
  svc_stop x
  # The two links above used two posts of this UTC day, so this limit has no room.
  conf_x 2 || return
  svc_start x
  svc_wait_ready x 60
  capture_plain xlimit "https://x.com/ada/status/1700000000000000606" smoke-xlimit >/dev/null
  local limit_seen
  limit_seen=$(follow "$(op_of xlimit)" 60 xlimit)
  assert used_up_daily_limit_keeps_the_link_without_a_request 'ends_with "$limit_seen" succeeded/capture_preserved && [ "$(x_requests 1700000000000000606)" = 0 ]' "progress: $limit_seen, requests: $(x_requests 1700000000000000606)"

  info "Knowledge indexes the captured post when it runs with ingest enabled"
  fake_start fake-openrouter fake_openrouter.py "$FAKE_OPENROUTER_PORT" "$S/logs/fake-openrouter.jsonl" "$S/run"
  conf_knowledge false || return
  svc_start knowledge
  svc_wait_ready knowledge 90
  # The library holds the posts of Instagram and Threads too, so the entry of the X post is found by its own source.
  local x_source
  status=$(pollop "$xop" "$DEV" 90 x1)
  assert x_com_operation_succeeded '[ "$status" = succeeded ] && [ "$(result_kinds x1)" = knowledge.analysis,social.post ]' "$(jq -c "[.status,.results]" "$EV/op-x1.json" | cut -c1-250)"
  assert twitter_com_operation_succeeded '[ "$(pollop "$xop2" "$WEB" 90 x2)" = succeeded ]'
  assert recapture_of_the_known_text_ends_with_its_analysis '[ "$(pollop "$(op_of x2again)" "$DEV" 90 x2again)" = succeeded ] && [ "$(result_of x2again knowledge.analysis)" = "$(result_of x2 knowledge.analysis)" ]'
  x_source=$(result_of x1 social.post)
  local tenant_filter=".tenant_id == \"user:$U1\" and .producer == \"ratatoskr-x\""
  assert captured_facts_carry_the_owner_and_the_x_producer '[ "$(fact_count evt.social.source.captured.v1 "$tenant_filter")" = 3 ]' "facts on evt.social.source.captured.v1: $(fact_count evt.social.source.captured.v1 "$tenant_filter")"
  untilt '[ "$(documents_of "$x_source")" = 1 ]' 90
  assert captured_post_is_indexed '[ "$(documents_of "$x_source")" = 1 ]' "search documents of $x_source: $(documents_of "$x_source")"

  info "Knowledge ends the operations that waited, and their analyses are in the library"
  for provider in x instagram threads; do text_capture_is_analysed "$provider"; done

  info "X: the text of the API stays when the extension brings another one"
  status=$(read_post x "$x_source" x1-read)
  local api_text
  api_text=$(body_of post-x1-read .text)
  capture_social x1text x "https://x.com/ada/status/1700000000000000001" smoke-x1-text "A smokewort text that the page showed." >/dev/null
  status=$(pollop "$(op_of x1text)" "$DEV" 90 x1text)
  read_post x "$x_source" x1-reread >/dev/null
  assert x_text_of_the_api_wins_over_the_browser '[ "$status" = succeeded ] && [ "$(result_of x1text knowledge.analysis)" = "$(result_of x1 knowledge.analysis)" ] && [ -n "$api_text" ] && [ "$(body_of post-x1-reread .text)" = "$api_text" ]' "text: $(body_of post-x1-reread .text | cut -c1-120)"

  info "the same post again: with the same text, without a text, with another text, and with one whose browser clock is wrong"
  for provider in x instagram threads; do text_recaptures "$provider"; done

  info "a sent link waits for the extension to bring its text"
  for provider in x instagram threads; do sent_link_gets_its_text "$provider"; done

  info "the link that met the transport failure ends too: its next attempt finds the limit used up"
  status=$(pollop "$tls_op" "$DEV" 180 xtls)
  assert link_with_failed_reads_is_kept_when_the_limit_is_used_up '[ "$status" = succeeded ] && [ "$(jq -r .stage "$EV/op-xtls.json")" = capture_preserved ]' "$(jq -c "[.status,.stage]" "$EV/op-xtls.json")"

  info "a Data Export of each provider through the upload steps of Edge"
  export_leg instagram reconciled
  export_leg threads completed

  untilt '[ "$(pending ratatoskr_knowledge_social_sources)" = 0 ]' 90
  assert social_source_intake_drained '[ "$(pending ratatoskr_knowledge_social_sources)" = 0 ]' "pending: $(pending ratatoskr_knowledge_social_sources)"

  info "no log holds the text of a post"
  local service
  for service in edge x instagram threads knowledge; do
    assert "${service}_log_holds_no_captured_text" '[ -s "$S/logs/$service.log" ] && [ "$(logcount "$S/logs/$service.log" smokewort)" = 0 ]'
  done

  info "cross-lane report authority (R3-02): the Instagram and Threads services are stopped, so nothing but the forged report reaches the operation"
  svc_stop instagram
  svc_stop threads
  status=$(capture_social ig2 instagram "https://www.instagram.com/p/Cdef789abc/" smoke-ig2)
  local victim
  victim=$(op_of ig2)
  sleep 3
  local before event_id outcome
  before=$(q ratatoskr "select status || '/' || coalesce(stage, '') from operations.operations where operation_id='$victim'")
  event_id=$("$PY" -I "$NATIVE_ROOT/fixtures/natsprobe.py" report "$S/nk/x.nkey" _INBOX_x "user:$U1" "$victim" ratatoskr-x)
  untilt '[ -n "$(q ratatoskr "select outcome from operations.inbox where message_id='"'"'$event_id'"'"'")" ]' 30
  outcome=$(q ratatoskr "select outcome from operations.inbox where message_id='$event_id'")
  assert forged_report_for_another_lane_is_rejected '[ "$outcome" = rejected ]' "inbox outcome: $outcome"
  assert forged_report_leaves_the_operation_unchanged '[ "$(q ratatoskr "select status || '"'"'/'"'"' || coalesce(stage, '"'"''"'"') from operations.operations where operation_id='"'"'$victim'"'"'")" = "$before" ]' "before=$before"
  event_id=$("$PY" -I "$NATIVE_ROOT/fixtures/natsprobe.py" report "$S/nk/x.nkey" _INBOX_x "user:$U2" "$victim" ratatoskr-x)
  untilt '[ -n "$(q ratatoskr "select outcome from operations.inbox where message_id='"'"'$event_id'"'"'")" ]' 30
  assert report_for_another_tenant_is_rejected '[ "$(q ratatoskr "select outcome from operations.inbox where message_id='"'"'$event_id'"'"'")" = rejected ]'
  event_id=$("$PY" -I "$NATIVE_ROOT/fixtures/natsprobe.py" report "$S/nk/instagram.nkey" _INBOX_instagram "user:$U1" "$victim" ratatoskr-instagram)
  untilt '[ -n "$(q ratatoskr "select outcome from operations.inbox where message_id='"'"'$event_id'"'"'")" ]' 30
  assert report_from_the_right_producer_and_tenant_is_applied '[ "$(q ratatoskr "select outcome from operations.inbox where message_id='"'"'$event_id'"'"'")" = applied ]' "operation now $(q ratatoskr "select status from operations.operations where operation_id='$victim'")"

  info "grammar boundaries"
  status=$(capture_social mismatch x "https://www.threads.com/@ada/post/Cmismatch1" smoke-mismatch)
  assert provider_x_on_a_threads_url_is_400 '[ "$status" = 400 ]' "http=$status"
  status=$(capture_plain plain20 "https://x.com/ada/status/17000000000000000001" smoke-plain20)
  local plain_op
  plain_op=$(op_of plain20)
  assert twenty_digit_status_id_is_accepted_in_the_generic_lane '[ "$status" = 202 ]' "http=$status"
  assert twenty_digit_status_id_is_not_an_x_lane '[ "$(reporter_of "$plain_op")" = ratatoskr-extractor ]' "reporter=$(reporter_of "$plain_op")"
}
