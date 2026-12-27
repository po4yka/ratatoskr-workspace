#!/usr/bin/env bash
# shellcheck disable=SC2034
# F9 the life of a library item: the user deletes it, has it analysed again and brings it back (Edge, extractor, Knowledge, the seven services that own a source, and the bot). Sourced by run.sh; defines the flow, runs nothing. It checks docs/specs/library-item-lifecycle.md.

FLOW_ID=f9
FLOW_TITLE="Library items: deletion, a new analysis, the return from each of the seven owner services, and the buttons of the bot"
FLOW_BINARIES=("platform:ratatoskr-edge render-nats-config" "extractor:ratatoskr-extractor" "knowledge:ratatoskr-knowledge-service" "github:ratatoskr-github-catalog" "notes:ratatoskr-notes" "x:ratatoskr-x" "instagram:ratatoskr-instagram-archive" "threads:ratatoskr-threads-archive" "chatgpt:ratatoskr-chatgpt-archive" "claude:ratatoskr-claude-archive" "telegram:ratatoskr-telegram-webhook ratatoskr-telegram-dispatcher")
FLOW_PORTS="$INFRA_PORTS 8091 9081 9088 8102 8092 9095 8099 9471 8094 9087 8095 9082 8101 9084 8096 9085 8097 9086 8182 9467 9468 $FAKE_OPENROUTER_PORT $FAKE_GITHUB_PORT $FAKE_BOT_PORT $FAKE_TAP_PORT"
FLOW_REPOS="platform extractor knowledge github notes x instagram threads chatgpt claude telegram"
EDGE_READS_FEEDS=1
FLOW_PUBLIC_SITE="$SITE_ADDRESS $PRIVATE_ADDRESS"
FLOW_NEEDS="Linux with network namespaces for unprivileged users and iproute2"
FLOW_EVIDENCE="new with the deletion of library items"
FLOW_HONESTY=(
  "faked: the web site is fixtures/reader_site.py on an address of the loopback device of a network namespace; the services take 11.0.0.1 for a public address"
  "faked: OpenRouter and GitHub are loopback fakes, so no analysis is a live result"
  "faked: the Telegram Bot API is a loopback fake, so no message reached Telegram; the flow sends the presses of the buttons"
  "seeded: the private chat of the owner with the bot, two users, their sessions, and a device each of the browser extension, the Export Agent and the Obsidian plugin"
  "synthetic: the posts, the two archives and the vault are invented here; no extension, plugin or web client ran, and the flow sends their requests"
  "seeded: the time of the next read of the feed, as in F8"
  "deviation: RATATOSKR__WATCH__OBSERVE_INTERVAL_SECONDS=10 (the example states 3600)"
  "NOT RUN: a source that returns from an account that was disconnected, an Obsidian Sync login that expired, and an import that holds an archive account during a return"
  "NOT RUN: the state when_changed, because every service of this flow has the route; the deletions that an operator repeats after a restore"
  "not checked: the outbox of the extractor and the stream of NATS. Both keep the text of a deleted page for their retention time (24 hours and 7 days)"
)

# item_of WORD: "analysis source" of the first item that a search finds. For every family the search names the source by the id of its owner service.
item_of() { curl -s -H "Authorization: Bearer $BROWSER" "$EDGE/v1/library/search?q=$1" | jq -r '.items[0] // empty | "\(.analysis_id) \(.document_id)"'; }
# library_lacks WORD: the search answers, and finds nothing. A refused request is not an empty library.
library_lacks() { [[ "$(call lacks GET "$EDGE/v1/library/search?q=$1" "$BROWSER")" == 200 ]] && jq -e '.items == []' "$EV/lacks.resp.body" >/dev/null; }
# answer_of TAG STATUS: the status, and the code of an error.
answer_of() { printf '%s%s' "$2" "$(jq -r '.code // empty | " " + .' "$EV/$1.resp.body" 2>/dev/null)"; }
by_source() { answer_of "source-$3" "$(call "source-$3" GET "$EDGE/v1/library/sources/$1/$2/analysis" "$BROWSER")"; }
REMOVED="404 platform.library.source_removed"
MISSING="404 platform.resource.not_found"

# delete_item TAG ANALYSIS [TOKEN], delete_capture TAG OPERATION: ask for a deletion and print the answer. ended TAG: the end of the operation that such a request started.
delete_item() { answer_of "delete-$1" "$(call "delete-$1" DELETE "$EDGE/v1/library/items/$2" "${3:-$BROWSER}" "" "smoke-delete-$1")"; }
delete_capture() { answer_of "delete-$1" "$(call "delete-$1" DELETE "$EDGE/v1/library/captures/$2" "$BROWSER" "" "smoke-delete-$1")"; }
operation_of() { jq -r .operation_id "$EV/$1.resp.body"; }
ended() { pollop "$(operation_of "$1")" "$BROWSER" "${2:-60}" "$1"; }
stage_of() { curl -s -H "Authorization: Bearer $BROWSER" "$EDGE/v1/operations/$1" | jq -r '"\(.status)/\(.stage // "")"'; }
# bring_back FAMILY SOURCE TAG: asks for a return and prints its state, or the refusal.
bring_back() {
  local status
  status=$(call "return-$3" POST "$EDGE/v1/library/sources/$1/$2/return" "$BROWSER")
  if [[ "$status" == 200 ]]; then jq -r .state "$EV/return-$3.resp.body"; else answer_of "return-$3" "$status"; fi
}
model_calls() { jq -s '[.[] | select(.answered and .family != "question")] | length' "$S/logs/fake-openrouter.jsonl"; }

# rows_with SCHEMA WORD: how many rows of a schema hold a word in any column. The outbox of the extractor is left out (see FLOW_HONESTY). files_with SERVICE WORD: the same for the files of a blob root.
rows_with() { q ratatoskr "select coalesce(sum((xpath('/row/n/text()', query_to_xml(format('select count(*) as n from %I.%I t where t::text ilike %L', schemaname, tablename, '%$2%'), false, true, '')))[1]::text::int), 0) from pg_tables where schemaname = '$1' and (schemaname, tablename) <> ('extractor', 'outbox')"; }
files_with() { grep -rlia -- "$2" "$S/blobs/$1" | wc -l | tr -d ' '; }
no_trace_of() { [[ "$(rows_with knowledge "$1") $(rows_with extractor "$1") $(files_with knowledge "$1") $(files_with extractor "$1")" == "0 0 0 0" ]]; }
traces_of() { printf 'rows and files with %s: knowledge %s and %s, extractor %s and %s' "$1" "$(rows_with knowledge "$1")" "$(files_with knowledge "$1")" "$(rows_with extractor "$1")" "$(files_with extractor "$1")"; }

# expect NAME CONDITION FILE: an assertion that shows an answer in $EV when it fails.
expect() { assert "$1" "$2 || { cut -c1-300 \"\$EV/$3\"; false; }"; }

removals() { call removals GET "$EDGE/v1/library/removals" "$BROWSER" >/dev/null; jq -c '[.items[].operation_id]' "$EV/removals.resp.body"; }

leg_article() {
  info "a page leaves the library with everything about it"
  local mill document capture question deletion
  assert two_pages_are_captured '[ "$(capture_page mill /articles/windmill)" = succeeded ] && [ "$(capture_page orchard /articles/orchard)" = succeeded ]'
  assert both_pages_are_in_the_library 'untilt "library_has Tarn && library_has Brenna" 90'
  read -r mill document <<<"$(item_of Tarn)"
  capture=$(operation_of capture-mill)
  assert a_question_is_answered_from_the_page '[ "$(ask mill "Which wood did the carpenter use to rebuild the sails of the windmill?")" = answered ]'
  question=$(jq -r .question_id "$EV/question-mill.json")
  assert the_page_left_its_text_in_both_services '[ "$(rows_with knowledge larch)" -gt 0 ] && [ "$(files_with knowledge larch)" -gt 0 ] && [ "$(files_with extractor larch)" -gt 0 ]' "$(traces_of larch)"

  assert a_deletion_needs_an_idempotency_key '[ "$(call delete-no-key DELETE "$EDGE/v1/library/items/$mill" "$BROWSER")" = 400 ]'
  expect another_user_cannot_delete_it '[ "$(delete_item foreign "$mill" "$MEMBER")" = "$MISSING" ]' delete-foreign.resp.body
  expect the_owner_can_delete_it '[ "$(delete_item mill "$mill")" = 202 ]' delete-mill.resp.body
  deletion=$(operation_of delete-mill)
  expect the_deletion_succeeds '[ "$(ended delete-mill)" = succeeded ] && [ "$(jq -r .kind "$EV/op-delete-mill.json")" = library.item.delete ]' op-delete-mill.json
  assert the_same_request_again_names_the_same_deletion '[ "$(delete_item mill "$mill")" = 202 ] && [ "$(operation_of delete-mill)" = "$deletion" ]'

  assert the_search_finds_it_no_more 'library_lacks Tarn'
  assert its_pages_are_gone '[ "$(code -H "Authorization: Bearer $BROWSER" "$EDGE/v1/library/items/$mill")" = 404 ] && [ "$(code -H "Authorization: Bearer $BROWSER" "$EDGE/v1/library/items/$mill/document")" = 404 ]'
  assert no_service_holds_its_text 'no_trace_of larch' "$(traces_of larch)"
  curl -s -H "Authorization: Bearer $BROWSER" "$EDGE/v1/library/questions/$question" >"$EV/question-after.json"
  expect the_answer_from_it_is_withdrawn '[ "$(jq -r .state "$EV/question-after.json")" = withdrawn ] && ! grep -qi larch "$EV/question-after.json"' question-after.json
  assert its_capture_says_that_the_item_is_gone '[ "$(curl -s -H "Authorization: Bearer $BROWSER" "$EDGE/v1/operations/$capture" | jq .item_removed)" = true ]'
  assert the_removals_name_the_capture '[ "$(removals)" = "[\"$capture\"]" ]' "$(removals)"
  assert another_user_sees_no_removal '[ "$(curl -s -H "Authorization: Bearer $MEMBER" "$EDGE/v1/library/removals" | jq -c .items)" = "[]" ]'
  assert the_other_page_stays 'library_has Brenna'
  expect an_article_has_no_return '[[ "$(bring_back article "$document" mill)" == 400* ]]' return-mill.resp.body

  info "the same link with the same key is a new capture"
  assert the_link_is_captured_again '[ "$(capture_page mill /articles/windmill)" = succeeded ] && [ "$(operation_of capture-mill)" != "$capture" ] && [ "$(site_hits site /articles/windmill)" = 2 ]' "page read $(site_hits site /articles/windmill) times"
  assert it_is_in_the_library_again 'untilt "library_has Tarn" 90'
  assert the_new_capture_is_no_removal '[ "$(removals)" = "[\"$capture\"]" ] && [ "$(curl -s -H "Authorization: Bearer $BROWSER" "$EDGE/v1/operations/$(operation_of capture-mill)" | jq .item_removed)" = false ]'
}

leg_services_are_down() {
  info "a deletion waits for a service that is down"
  local mill
  read -r mill _ <<<"$(item_of Tarn)"
  svc_stop extractor
  expect the_deletion_is_accepted_without_the_extractor '[ "$(delete_item mill-2 "$mill")" = 202 ]' delete-mill-2.resp.body
  assert the_item_leaves_the_library_at_once 'untilt "library_lacks Tarn" 20'
  untilt '[ "$(stage_of "$(operation_of delete-mill-2)")" = running/erasing_files ]' 20
  assert the_operation_waits_for_the_files '[ "$(stage_of "$(operation_of delete-mill-2)")" = running/erasing_files ]' "$(stage_of "$(operation_of delete-mill-2)")"
  svc_start extractor
  assert the_deletion_ends_when_the_extractor_is_back 'svc_wait_ready extractor 60 && [ "$(ended delete-mill-2 120)" = succeeded ]'
  assert the_files_are_gone_too 'no_trace_of larch' "$(traces_of larch)"

  # A capture of a post waits for Knowledge, so it runs while Knowledge is down.
  svc_stop knowledge
  capture_post waiting x "https://x.com/ada/status/1700000000000000881" "A short smokewort note about a periwinkle fence." >"$EV/capture-waiting.status"
  untilt '[ "$(stage_of "$(operation_of capture-waiting)")" = running/analysis ]' 60
  expect a_running_capture_cannot_be_deleted '[ "$(delete_capture waiting "$(operation_of capture-waiting)")" = "409 platform.library.capture_running" ]' delete-waiting.resp.body
  expect a_deletion_by_capture_does_not_need_knowledge '[ "$(delete_capture orchard-capture "$(operation_of capture-orchard)")" = 202 ]' delete-orchard-capture.resp.body
  svc_start knowledge
  assert it_is_carried_out_when_knowledge_is_back 'svc_wait_ready knowledge 90 && [ "$(ended delete-orchard-capture 120)" = succeeded ] && library_lacks Brenna'
  assert the_waiting_capture_ends_with_its_analysis '[ "$(pollop "$(operation_of capture-waiting)" "$BROWSER" 90 waiting)" = succeeded ]'
}

leg_without_analysis() {
  info "an item whose analysis did not come"
  local status
  printf '402 45\n' >"$S/run/fake-status"
  status=$(capture_page lantern /articles/lantern)
  assert a_page_is_stored_without_its_analysis '[ "$status" = partially_succeeded ] && library_lacks Ildra && [ "$(files_with extractor Ildra)" -gt 0 ]' "$status, $(traces_of Ildra)"
  expect its_capture_can_be_deleted '[ "$(delete_capture lantern "$(operation_of capture-lantern)")" = 202 ] && [ "$(ended delete-lantern)" = succeeded ]' delete-lantern.resp.body
  assert nothing_of_the_page_is_left 'no_trace_of Ildra' "$(traces_of Ildra)"
  expect a_second_deletion_finds_nothing '[ "$(delete_capture lantern-again "$(operation_of capture-lantern)")" = "$MISSING" ]' delete-lantern-again.resp.body
  rm -f "$S/run/fake-status"
}

entry() { entries known >/dev/null; jq -r --arg t "$1" ".items[] | select(.title == \$t) | $2" "$EV/entries.resp.body"; }

leg_feed() {
  info "a feed does not bring a deleted page back"
  local ferry
  # The capture before this one waits for the budget of the models, and Edge captures nothing for a feed until a later one gets its analysis.
  assert the_first_page_is_captured_once_more '[ "$(capture_page mill /articles/windmill)" = succeeded ] && untilt "library_has Tarn" 90'
  printf 'orchard\n' >"$S/run/feed-entries"
  assert edge_offers_feeds 'untilt "curl -s -H \"Authorization: Bearer $BROWSER\" $EDGE/v1/capabilities | grep -q feeds.manage" 90'
  assert the_feed_is_taken '[ "$(call feed-add POST "$EDGE/v1/feeds" "$BROWSER" "{\"address\":\"http://$SITE_ADDRESS/feed.xml\"}")" = 201 ]'
  FEED=$(jq -r .feed_id "$EV/feed-add.resp.body")
  untilt '[[ $(feed_state) == active ]]' 60
  printf 'lantern\nferry\norchard\n' >"$S/run/feed-entries"
  assert the_feed_is_read_again read_the_feed_again
  assert the_new_page_is_captured 'untilt "library_has Lumen" 120'
  untilt '[ "$(entry "The lantern tower of Ildra" .state)" = skipped ]' 60
  assert the_deleted_page_is_skipped '[ "$(entry "The lantern tower of Ildra" .state)" = skipped ] && [ "$(site_hits site /articles/lantern)" = 1 ]' "$(entry "The lantern tower of Ildra" .)"

  read -r ferry _ <<<"$(item_of Lumen)"
  expect a_page_of_the_feed_can_be_deleted '[ "$(delete_item ferry "$ferry")" = 202 ] && [ "$(ended delete-ferry)" = succeeded ]' delete-ferry.resp.body
  assert its_entry_says_so '[ "$(entry "The ferry of Lumen" "\"\(.item_removed) \(.analysis_id)\"")" = "true null" ]' "$(entry "The ferry of Lumen" .)"
  printf 'ferry\nlantern\norchard\n' >"$S/run/feed-entries"
  assert the_feed_is_read_a_third_time read_the_feed_again
  sleep 5
  assert the_feed_does_not_capture_it_again '[ "$(site_hits site /articles/ferry)" = 1 ] && library_lacks Lumen'

  expect a_click_captures_the_skipped_page '[ "$(call entry-capture POST "$EDGE/v1/feeds/$FEED/entries/$(entry "The lantern tower of Ildra" .entry_id)/capture" "$BROWSER")" = 202 ]' entry-capture.resp.body
  assert the_click_brings_it_back 'untilt "library_has Ildra" 120'
}

# analyse_again TAG ANALYSIS [TOKEN]: asks for a new analysis and prints the answer.
analyse_again() { answer_of "again-$1" "$(call "again-$1" POST "$EDGE/v1/library/items/$2/reanalysis" "${3:-$BROWSER}" "" "smoke-again-$1")"; }

leg_new_analysis() {
  info "a new analysis on request"
  local old new calls operation
  read -r old _ <<<"$(item_of Ildra)"
  call favorite PUT "$EDGE/v1/library/items/$old/favorite" "$BROWSER" '{"favorite":true}' >"$EV/favorite.status"
  calls=$(model_calls)
  expect another_user_cannot_ask_for_it '[ "$(analyse_again foreign "$old" "$MEMBER")" = "$MISSING" ]' again-foreign.resp.body
  expect a_new_analysis_is_accepted '[ "$(analyse_again lantern "$old")" = 202 ]' again-lantern.resp.body
  operation=$(operation_of again-lantern)
  expect its_operation_succeeds '[ "$(ended again-lantern 90)" = succeeded ]' op-again-lantern.json
  new=$(jq -r '.results[] | select(.result_kind == "knowledge.analysis") | .target | sub("^analysis:"; "")' "$EV/op-again-lantern.json")
  assert the_search_shows_the_new_one '[ -n "$new" ] && [ "$new" != "$old" ] && [ "$(item_of Ildra | cut -d" " -f1)" = "$new" ]' "$old -> $new"
  assert the_old_one_names_the_new_one '[ "$(curl -s -H "Authorization: Bearer $BROWSER" "$EDGE/v1/library/items/$old" | jq -r .newer_analysis_id)" = "$new" ]'
  assert the_favorite_went_to_the_new_one '[ "$(curl -s -H "Authorization: Bearer $BROWSER" "$EDGE/v1/library/items/$new" | jq .favorite)" = true ]'
  assert the_same_request_again_starts_nothing '[ "$(analyse_again lantern "$old")" = 202 ] && [ "$(operation_of again-lantern)" = "$operation" ] && sleep 8 && [ "$(model_calls)" = $((calls + 1)) ]' "calls: $calls -> $(model_calls)"

  printf '401 60\n' >"$S/run/fake-status"
  expect a_refused_provider_ends_it_at_once '[ "$(analyse_again refused "$new")" = 202 ] && [ "$(ended again-refused 45)" = failed ] && [ "$(jq -r ".errors[0].code" "$EV/op-again-refused.json")" = knowledge.reanalysis.provider_unavailable ]' op-again-refused.json
  rm -f "$S/run/fake-status"
  assert the_analysis_before_it_stays '[ "$(item_of Ildra | cut -d" " -f1)" = "$new" ]'
}

# capture_post NAME PROVIDER URL TEXT: a capture of the browser extension with the text of the post.
capture_post() {
  call "capture-$1" POST "$EDGE/v1/captures" "$DEV" "$(jq -nc --arg url "$3" --arg p "$2" --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg text "$4" '{social:{acquisition:"browser_extension",captured_at:$at,provider:$p,saved_authority:"explicit_user_capture",text:$text},url:$url}')" "smoke-$1"
}

# notes_call TAG METHOD PATH [BODY]: a request of the Obsidian plugin about the vault.
notes_call() { call "notes-$1" "$2" "$EDGE/v1/notes/connections$3" "$PLUGIN" "${4:-}" "smoke-notes-$1"; }
# upload_note FILE: sends the bytes of a note. vault_is FILE...: says that these are all files of the vault.
upload_note() {
  local file=$S/fx/vault/$1 token
  notes_call "open-$1" POST "/$VAULT/blobs" "$(jq -nc --arg s "$(sha256_file "$file")" --argjson n "$(wc -c <"$file")" '{declared_size_bytes:$n,media_type:"text/markdown",digest:{algorithm:"sha256",hex:$s},chunk_size_bytes:65536}')" >/dev/null
  token=$(jq -r .resumption_token "$EV/notes-open-$1.resp.body")
  curl -s -o /dev/null -X PUT -H "Authorization: Bearer $PLUGIN" -H 'Content-Type: application/octet-stream' --data-binary "@$file" "$EDGE/v1/notes/connections/$VAULT/blobs/$token/chunks/0"
  notes_call "finalize-$1" POST "/$VAULT/blobs/$token/finalize" "$(jq -nc --arg t "$token" '{resumption_token:$t}')" >/dev/null
}
vault_is() {
  local file entries='[]'
  for file in "$@"; do entries=$(jq -c --arg p "$file" --arg s "$(sha256_file "$S/fx/vault/$file")" --argjson n "$(wc -c <"$S/fx/vault/$file")" '. + [{path:$p,sha256:$s,length_bytes:$n}]' <<<"$entries"); done
  notes_call "manifest-$#" POST "/$VAULT/manifest" "$(jq -nc --argjson e "$entries" '{entries:$e}')"
}

# seed_device KIND TOKEN: a paired device of user 1 and its session.
seed_device() {
  local device
  device=$(q ratatoskr "insert into identity.registered_devices (device_id, user_id, kind, display_name, secret_hash, created_at) values (gen_random_uuid(), '$U1', '$1', 'seeded device', sha256('seeded'), now()) returning device_id")
  q ratatoskr "insert into identity.sessions (session_id, user_id, kind, device_id, audience, issued_at, expires_at, token_hash) values (gen_random_uuid(), '$U1', 'device', '$device', 'edge', now(), now() + interval '6 hours', decode('$(sha256_text "$2")', 'hex'))"
}

leg_sources_arrive() {
  info "a source from each of the seven owner services"
  local agent status word
  capture_post x x "https://x.com/ada/status/1700000000000000771" "A smokewort note about a nasturtium café." >"$EV/x.status"
  capture_post instagram instagram "https://www.instagram.com/p/Csmokelib1/" "A smokewort note about a larkspur café." >"$EV/instagram.status"
  capture_post threads threads "https://www.threads.net/@ada/post/Csmokelib1" "A smokewort note about a foxglove café." >"$EV/threads.status"
  status=$(call track POST "$EDGE/v1/gh/repositories/actions" "$BROWSER" '{"mode":"track","target":{"github_repository_numeric_id":42,"repository_full_name":"owner/repository","canonical_url":"https://github.com/owner/repository"},"confirmation_evidence_ref":"telegram-confirmation:018f0000-0000-7000-8000-000000000613","idempotency_key":"f9-track"}' f9-track)
  assert the_repository_is_tracked '[ "$status" = 200 ]' "http=$status $(head -c 300 "$EV/track.resp.body")"
  "$PY" -I "$NATIVE_ROOT/fixtures/archives.py" "$S/fx" >/dev/null
  agent=$(secret agent)
  seed_device export_agent "$agent"
  upload_archive chatgpt "$S/fx/chatgpt-conversations-only.zip" "$agent" ai-archives chatgpt
  assert the_chatgpt_archive_is_imported '[ "$ARCHIVE_STATUS" = succeeded ]' "$ARCHIVE_STATUS"
  upload_archive claude "$S/fx/claude-library.zip" "$agent" ai-archives claude
  assert the_claude_archive_is_imported '[ "$ARCHIVE_STATUS" = succeeded ]' "$ARCHIVE_STATUS"

  seed_device obsidian_plugin "$PLUGIN"
  mkdir -p "$S/fx/vault"
  printf '# Herb garden\n\nThe saffron beds need sand, and the bulbs go in at the end of August.\n' >"$S/fx/vault/herbs.md"
  printf '# Cellar\n\nThe juniper barrel stands on the left, behind the empty crates.\n' >"$S/fx/vault/cellar.md"
  status=$(notes_call connect POST "" '{"channel":"plugin","vault_key":"smoke-vault","vault_display_name":"Smoke vault"}')
  VAULT=$(jq -r '.connection.connection_id // .connection_id' "$EV/notes-connect.resp.body")
  upload_note herbs.md
  upload_note cellar.md
  assert the_vault_is_connected '[ "$status" = 202 ] && [ "$(vault_is herbs.md cellar.md)" = 200 ]' "http=$status $(head -c 300 "$EV/notes-connect.resp.body") $(head -c 300 "$EV/notes-manifest-2.resp.body")"
  for word in nasturtium larkspur foxglove loopback marmot bracken teasel saffron juniper; do
    assert "the_library_has_$word" 'untilt "library_has $word" 90'
  done
}

# comes_back NAME WORD FAMILY OWNER_ROUTE [MEANWHILE]: deletes the item that WORD finds, looks whether its service still has the source and whether the item stays away, and brings it back. MEANWHILE is a function that changes something while the item is away.
comes_back() {
  local name=$1 word=$2 family=$3 route=$4 analysis source calls
  info "$name: deleted and brought back"
  read -r analysis source <<<"$(item_of "$word")"
  expect "${name}_leads_from_its_source_to_the_analysis" '[ "$(by_source "$family" "$source" "$name")" = 200 ] && [ "$(jq -r .analysis_id "$EV/source-$name.resp.body")" = "$analysis" ]' "source-$name.resp.body"
  expect "${name}_is_deleted" '[ "$(delete_item "$name" "$analysis")" = 202 ] && [ "$(ended "delete-$name")" = succeeded ]' "delete-$name.resp.body"
  assert "${name}_is_out_of_the_library" 'library_lacks "$word" && [ "$(by_source "$family" "$source" "$name")" = "$REMOVED" ] && [ "$(rows_with knowledge "$word") $(files_with knowledge "$word")" = "0 0" ]' "$(traces_of "$word")"
  expect "${name}_stays_in_its_own_service" '[ "$(call "owner-$name" GET "$EDGE${route//SOURCE/$source}" "$BROWSER")" = 200 ]' "owner-$name.resp.body"
  [[ -z "${5:-}" ]] || "$5" "$source"
  calls=$(model_calls)
  expect "${name}_return_is_requested" '[ "$(bring_back "$family" "$source" "$name")" = requested ]' "return-$name.resp.body"
  expect "${name}_is_in_the_library_again" 'untilt "library_has $word" 90 && [ "$(by_source "$family" "$source" "$name")" = 200 ] && [ "$(jq -r .analysis_id "$EV/source-$name.resp.body")" != "$analysis" ]' "source-$name.resp.body"
  assert "${name}_return_is_one_call_to_the_model" '[ "$(model_calls)" = $((calls + 1)) ]' "calls: $calls -> $(model_calls)"
}

# The repository changes at GitHub while its item is away, and the observer sees it.
repository_changes() {
  local refused="select count(*) from github_catalog.repository_analysis_requests where failure_code = 'not_authorized'"
  printf 'A loopback repository about marmalade makers' >"$S/run/github-description"
  untilt '[ "$(q ratatoskr "$refused")" -ge 1 ]' 60
  assert a_changed_repository_does_not_return_by_itself '[ "$(q ratatoskr "$refused")" -ge 1 ] && library_lacks marmalade && [ "$(rows_with knowledge marmalade)" = 0 ]' "refused requests: $(q ratatoskr "$refused")"
}

leg_returns() {
  comes_back github loopback repository "/v1/gh/repositories/SOURCE" repository_changes
  assert the_returned_repository_has_its_present_text 'library_has marmalade'
  comes_back x nasturtium social "/v1/x/posts/SOURCE"
  comes_back instagram larkspur social "/v1/instagram/posts/SOURCE"
  comes_back threads foxglove social "/v1/threads/posts/SOURCE"
  comes_back chatgpt marmot ai_archive_conversation "/v1/chatgpt/conversations/SOURCE"
  comes_back claude bracken ai_archive_conversation "/v1/claude/conversations/SOURCE"
  comes_back claude_project teasel ai_archive_project "/v1/claude/projects/SOURCE"
  comes_back notes saffron note "/v1/notes/connections/$VAULT/files/herbs.md"
}

leg_other_answers() {
  info "the other answers of a return"
  local analysis source calls
  read -r analysis source <<<"$(item_of juniper)"
  expect a_source_that_was_never_deleted_has_no_return '[ "$(bring_back note "$source" never)" = "$MISSING" ]' return-never.resp.body
  read -r analysis source <<<"$(item_of larkspur)"
  calls=$(model_calls)
  expect a_second_return_is_harmless '[ "$(bring_back social "$source" second)" = requested ]' return-second.resp.body
  sleep 10
  assert it_costs_nothing_and_changes_nothing '[ "$(model_calls)" = "$calls" ] && [ "$(item_of larkspur)" = "$analysis $source" ]' "calls: $calls -> $(model_calls), $analysis -> $(item_of larkspur)"
  delete_item instagram-2 "$analysis" >/dev/null
  ended delete-instagram-2 >/dev/null
  library_lacks larkspur || info "the post of Instagram was still in the library"
  capture_post instagram-again instagram "https://www.instagram.com/p/Csmokelib1/" "A smokewort note about a larkspur café." >"$EV/instagram-again.status"
  assert a_post_that_is_sent_again_returns_without_the_button '[ "$(pollop "$(operation_of capture-instagram-again)" "$BROWSER" 90 instagram-again)" = succeeded ] && untilt "library_has larkspur" 60'

  read -r analysis source <<<"$(item_of foxglove)"
  delete_item threads-2 "$analysis" >/dev/null
  ended delete-threads-2 >/dev/null
  svc_stop threads
  expect a_return_waits_for_a_service_that_is_down '[ "$(bring_back social "$source" threads-down)" = waiting ] && library_lacks foxglove' return-threads-down.resp.body
  svc_start threads
  assert it_goes_on_without_a_second_click 'svc_wait_ready threads 60 && untilt "library_has foxglove" 120'

  read -r analysis source <<<"$(item_of juniper)"
  delete_item cellar "$analysis" >/dev/null
  ended delete-cellar >/dev/null
  vault_is herbs.md >/dev/null
  expect a_note_that_left_the_vault_is_gone '[ "$(bring_back note "$source" cellar)" = source_gone ]' return-cellar.resp.body

  read -r analysis source <<<"$(item_of marmalade)"
  call untrack POST "$EDGE/v1/gh/repositories/actions" "$BROWSER" '{"mode":"untrack","target":{"github_repository_numeric_id":42,"repository_full_name":"owner/repository","canonical_url":"https://github.com/owner/repository"},"idempotency_key":"f9-untrack"}' f9-untrack >"$EV/untrack.status"
  expect the_repository_is_not_tracked_any_more '[ "$(cat "$EV/untrack.status")" = 200 ] && [ "$(jq -r .watch.status "$EV/untrack.resp.body")" = succeeded ]' untrack.resp.body
  delete_item github-2 "$analysis" >/dev/null
  ended delete-github-2 >/dev/null
  expect a_repository_without_a_watch_is_not_available '[ "$(bring_back repository "$source" untracked)" = not_available ]' return-untracked.resp.body
}

# bot_answers NAME SEQ TEXT: an assertion that the first message after call SEQ holds a text within 30 seconds.
bot_answers() {
  local seq=$2 text=$3
  untilt 'reply_says "$seq" 1 "$text"' 30
  assert "$1" 'reply_says "$seq" 1 "$text"' "$(shown "$(sent_after "$seq" 1)" .text | tr '\n' ' ')"
}
# bot_deleted NAME MESSAGE...: an assertion that each of these messages says within 150 seconds that the item is gone. The bot asks Edge once a minute.
bot_deleted() {
  local name=$1 message; shift
  local messages=("$@")
  all_deleted() { for message in "${messages[@]}"; do says "$message" "Deleted from the library" || return 1; done; }
  untilt all_deleted 150
  assert "$name" all_deleted "$(for message in "${messages[@]}"; do shown "$message" .text | head -1; done | tr '\n' '|')"
}

leg_bot() {
  info "the two buttons under an analysis in the bot"
  bot_up || return
  local seq first again second question old repeat calls data deletions
  seq=$(bot_seq)
  assert the_bot_takes_a_link '[ "$(post_bot_text message 9001 "http://$SITE_ADDRESS/articles/notice")" = 200 ]'
  assert the_analysis_comes_with_two_buttons 'untilt "reply_has_buttons $seq 1" 120'
  first=$(sent_after "$seq" 1) old=$(shown "$(sent_after "$seq" 1)" .text)
  assert it_shows_the_page 'says "$first" Karsen && library_has Karsen' "$old"

  repeat=$(shown "$first" '.data[0]') calls=$(model_calls) seq=$(bot_seq)
  assert the_button_for_a_new_analysis_is_pressed_twice '[ "$(press_button 9002 "$first" "$repeat")$(press_button 9003 "$first" "$repeat")" = 200200 ]'
  assert the_new_analysis_gets_a_message_of_its_own 'untilt "reply_has_buttons $seq 1" 120'
  again=$(sent_after "$seq" 1)
  untilt '[ "$(sent_after "$seq" 2)" != 0 ]' 30
  assert the_second_press_starts_nothing '[ "$(model_calls)" = "$((calls + 1))" ] && { reply_says "$seq" 2 "on its way already" || reply_says "$seq" 2 "newer analysis"; }' "calls: $calls -> $(model_calls), $(shown "$(sent_after "$seq" 2)" .text)"
  assert the_first_message_stays_as_it_was '[ "$(shown "$first" .text)" = "$old" ]'
  seq=$(bot_seq)
  press_button 9004 "$first" "$repeat" >/dev/null
  bot_answers an_old_analysis_is_not_repeated "$seq" "newer analysis"
  assert it_costs_nothing '[ "$(model_calls)" = "$((calls + 1))" ]' "calls: $calls -> $(model_calls)"

  info "a second address of the same page"
  seq=$(bot_seq)
  post_bot_text message 9005 "http://$SITE_ADDRESS/articles/notice?utm_source=chat" >/dev/null
  assert it_shows_the_same_item_with_buttons 'untilt "reply_has_buttons $seq 1" 120 && [ "$(library_count Karsen)" = 1 ]'
  second=$(sent_after "$seq" 1) seq=$(bot_seq)
  press_button 9006 "$second" "$(shown "$second" '.data[1]')" >/dev/null
  bot_answers its_buttons_work_too "$seq" "There is no undo"
  question=$(sent_after "$seq" 1)
  assert nothing_is_deleted_by_the_question 'library_has Karsen'
  press_button 9007 "$question" "$(shown "$question" '.data[1]')" >/dev/null
  untilt 'says "$question" "stays in the library"' 30
  assert the_item_can_be_kept 'says "$question" "stays in the library" && library_has Karsen' "$(shown "$question" .text)"

  info "the deletion in the bot"
  seq=$(bot_seq) deletions=$(q ratatoskr "select count(*) from operations.library_deletions")
  press_button 9008 "$first" "$(shown "$first" '.data[1]')" >/dev/null
  bot_answers the_first_message_asks_too "$seq" "There is no undo"
  question=$(sent_after "$seq" 1) data=$(shown "$(sent_after "$seq" 1)" '.data[0]')
  assert the_deletion_is_confirmed_twice '[ "$(press_button 9009 "$question" "$data")$(press_button 9010 "$question" "$data")" = 200200 ]'
  bot_deleted each_message_of_the_item_says_that_it_is_gone "$first" "$again" "$second" "$question"
  assert one_deletion_was_asked_for '[ "$(q ratatoskr "select count(*) from operations.library_deletions")" = "$((deletions + 1))" ]'
  assert the_item_is_gone 'library_lacks Karsen && no_trace_of Karsen && [ "$(rows_with telegram Karsen)" = 0 ]' "$(traces_of Karsen), telegram $(rows_with telegram Karsen)"
  seq=$(bot_seq)
  press_button 9011 "$first" "$repeat" >/dev/null
  bot_answers an_old_button_says_that_the_item_is_gone "$seq" "not in the library any more"

  info "the web deletes an item while the bot asks"
  seq=$(bot_seq)
  post_bot_text message 9012 "http://$SITE_ADDRESS/articles/notice" >/dev/null
  assert the_link_brings_the_page_back 'untilt "reply_has_buttons $seq 1" 120 && library_has Karsen'
  first=$(sent_after "$seq" 1) seq=$(bot_seq)
  press_button 9013 "$first" "$(shown "$first" '.data[1]')" >/dev/null
  bot_answers the_bot_asks_again "$seq" "There is no undo"
  question=$(sent_after "$seq" 1) data=$(shown "$(sent_after "$seq" 1)" '.data[0]')
  expect the_browser_deletes_the_item '[ "$(delete_item web "$(item_of Karsen | cut -d" " -f1)")" = 202 ]' delete-web.resp.body
  bot_deleted the_question_ends_too "$first" "$question"
  seq=$(bot_seq)
  press_button 9014 "$question" "$data" >/dev/null
  bot_answers its_button_deletes_nothing_more "$seq" "not in the library any more"
}

flow_run() {
  infra_fresh || { assert infra_up 'false' "PostgreSQL or NATS did not start"; return; }
  edge_up "$("$S/bin/ratatoskr-telegram-webhook" assertion-key generate "$S/keys/telegram-signing-key")" || { assert edge_started 'false' "Edge did not become ready"; return; }
  seed_principals
  BROWSER=$(secret browser1) MEMBER=$(secret browser2) DEV=$(secret device) PLUGIN=$(secret plugin)
  local repo name
  for repo in knowledge extractor github notes x instagram threads chatgpt claude; do
    pg_role "$repo" "ratatoskr_$repo" || { assert "role_$repo" 'false' "role.sql failed"; return; }
  done
  : >"$S/logs/site.jsonl"
  fake_start site reader_site.py "$SITE_ADDRESS" "$PRIVATE_ADDRESS" 80 "$S/logs/site.jsonl" "$S/run"
  fake_start fake-openrouter fake_openrouter.py "$FAKE_OPENROUTER_PORT" "$S/logs/fake-openrouter.jsonl" "$S/run"
  fake_start fake-github fake_github.py "$FAKE_GITHUB_PORT" "$S/logs/fake-github.jsonl" "$S/run"
  mkdir -p "$S/blobs/knowledge" "$S/blobs/extractor" "$S/blobs/telegram"
  conf_notes && conf_knowledge false "--uncomment RATATOSKR__QUESTIONS__ENABLED=true" "--set RATATOSKR__BLOBS__NOTES_ROOT=$S/blobs/notes" \
    && conf_extractor "--uncomment RATATOSKR__API__FEED_READER_SERVICE_SECRET=$(secret feeds)" \
    && conf_github 10 && conf_x && conf_instagram && conf_threads && conf_chatgpt && conf_claude || return
  for name in knowledge extractor github notes x instagram threads chatgpt claude; do svc_start "$name"; done
  for name in knowledge extractor github notes x instagram threads chatgpt claude; do
    assert "${name}_is_ready" 'svc_wait_ready "$name" 90' "$(tail -n 2 "$S/logs/$name.log" | cut -c1-300)"
  done
  untilt '[ "$(curl -s -H "Authorization: Bearer $BROWSER" "$EDGE/v1/capabilities" | jq "[.services[]? | select(.stale | not)] | length")" -ge 9 ]' 90

  leg_article
  leg_services_are_down
  leg_without_analysis
  leg_feed
  leg_new_analysis
  leg_sources_arrive
  leg_returns
  leg_other_answers
  leg_bot
}
