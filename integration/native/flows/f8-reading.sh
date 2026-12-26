#!/usr/bin/env bash
# shellcheck disable=SC2034
# F8 what a reader has beside the captures: pages that need JavaScript, feeds, answers from the own library, and the cost of the models (Edge, extractor, browser worker, Knowledge). Sourced by run.sh; defines the flow, runs nothing.

FLOW_ID=f8
FLOW_TITLE="Reading: rendered pages, feeds, answers and the cost of the models"
FLOW_BINARIES=("platform:ratatoskr-edge render-nats-config" "extractor:ratatoskr-extractor ratatoskr-browser-worker" "knowledge:ratatoskr-knowledge-service" "telegram:ratatoskr-telegram-webhook ratatoskr-telegram-dispatcher")
FLOW_PORTS="$INFRA_PORTS 8091 9081 9088 8102 8182 9467 9468 $FAKE_OPENROUTER_PORT $FAKE_BOT_PORT $FAKE_TAP_PORT"
FLOW_REPOS="platform extractor knowledge telegram"
EDGE_READS_FEEDS=1
EDGE_WEB_ORIGIN=https://read.example.test
FLOW_PUBLIC_SITE="$SITE_ADDRESS $PRIVATE_ADDRESS"
FLOW_NEEDS="Linux with network namespaces for unprivileged users, iproute2 and Chromium 134 or later (RATATOSKR_SMOKE_CHROME)"
FLOW_EVIDENCE="new with these four features"
FLOW_HONESTY=(
  "faked: the web site and the private service are fixtures/reader_site.py on two addresses of the loopback device of a network namespace; the services take 11.0.0.1 for a public address"
  "faked: OpenRouter is a loopback fake, so an analysis is no live result, and a cost is the counted tokens of the fake times the configured price"
  "seeded: two users, their sessions, the grant platform.owner and the private chat of the owner with the bot"
  "faked: the Telegram Bot API is a loopback fake, so no message reached Telegram"
  "seeded: the message of the day. The entries of the feed become two days old and the record of the last message is deleted, so that the message is due now"
  "seeded: the time of the next read of the feed. The shortest wait of Edge is 30 minutes, so the flow sets next_read_at to now before each read after the first, once it has seen that Edge stored a time of 30 minutes or more"
  "faked: the model that answers a question is the fake, so the flow shows which passages it got and what the checks make of its answer, and not how good an answer is"
  "not exercised: the kernel rules, the sandbox settings and the user of the worker's unit (Molecule has them), a kernel with pages of 16 KiB, names from DNS and https"
)

# capture_page NAME PATH: captures a page of the site as the seeded browser session. Prints the end of the operation, and leaves it in $EV/op-NAME.json.
capture_page() {
  call "capture-$1" POST "$EDGE/v1/captures" "$BROWSER" "$(jq -nc --arg u "http://$SITE_ADDRESS$2" '{url:$u}')" "smoke-$1" >"$EV/capture-$1.status"
  pollop "$(jq -r .operation_id "$EV/capture-$1.resp.body")" "$BROWSER" 150 "$1"
}

library_has() { [[ "$(library_count "$1")" -ge 1 ]]; }
library_count() { curl -s -H "Authorization: Bearer $BROWSER" "$EDGE/v1/library/search?q=$1" | jq '[.. | objects | select(has("title"))] | length'; }
render_events() { "$PY" -I "$NATIVE_ROOT/fixtures/natsprobe.py" messages "$S/nk/edge.nkey" ratatoskr_events "evt.content.render.$1.v1"; }
site_hits() { jq -s --arg s "$1" --arg p "${2:-}" '[.[] | select(.service == $s and ($p == "" or .path == $p))] | length' "$S/logs/site.jsonl"; }
worker_waits() { [[ "$(jsz | jq '[.account_details[].stream_detail[].consumer_detail[]? | select(.name == "ratatoskr_browser_worker") | .num_waiting] | add // 0')" -gt 0 ]]; }

bot_messages() { [[ -f "$S/logs/fake-bot.jsonl" ]] && jq -rs --arg title "$1" '[.[] | select((.method | ascii_downcase) == "sendmessage") | .request.text // "" | select(contains($title)) | gsub("\n"; " ")] | .[]' "$S/logs/fake-bot.jsonl"; }

leg_rendered_pages() {
  info "a page whose text exists only after JavaScript has run"
  assert rendered_page_is_captured '[ "$(capture_page quarry /quarry)" = succeeded ]'
  assert the_text_of_the_script_is_in_the_library 'untilt "library_has Veldorn" 90'
  assert the_browser_ran_the_script_of_the_page '[ "$(site_hits site /quarry.js)" -ge 1 ]'

  info "the ways of a page to the home network"
  assert page_with_a_web_socket_is_captured_without_it '[ "$(capture_page harbour /harbour)" = succeeded ]'
  render_events completed >"$EV/render-completed.jsonl"
  assert its_two_requests_are_counted '[ "$(jq -s "last.blocked_requests" "$EV/render-completed.jsonl")" -ge 2 ]' "blocked: $(jq -c .blocked_requests "$EV/render-completed.jsonl" | tr '\n' ' ')"
  assert page_that_leads_to_the_home_network_fails '[ "$(capture_page leaves /leaves)" = failed ]'
  render_events failed >"$EV/render-failed.jsonl"
  assert it_fails_because_of_the_policy '[ "$(jq -r .class "$EV/render-failed.jsonl")" = policy_blocked ]' "$(cat "$EV/render-failed.jsonl")"
  assert nobody_reached_the_private_service '[ "$(site_hits private)" = 0 ]' "requests: $(site_hits private)"
}

feed_state() { call feeds GET "$EDGE/v1/feeds" "$BROWSER" >/dev/null; jq -r '.items[0].state' "$EV/feeds.resp.body"; }
# entries STATE: how many entries of the feed have a state.
entries() { call entries GET "$EDGE/v1/feeds/$FEED/entries" "$BROWSER" >/dev/null; jq --arg s "$1" '[.items[] | select(.state == $s)] | length' "$EV/entries.resp.body"; }
entries_done() { [[ "$(entries captured)" == 2 && "$(jq '[.items[] | select(.operation_status == "succeeded")] | length' "$EV/entries.resp.body")" == 2 ]]; }
feed_statuses() { jq -rs '[.[] | select(.path == "/feed.xml") | .status | tostring] | join(",")' "$S/logs/site.jsonl"; }
reads() { site_hits site /feed.xml; }

# read_the_feed_again: makes the feed due and waits until Edge has read it.
read_the_feed_again() {
  local before
  before=$(reads)
  q ratatoskr "update platform_ingest.feeds set next_read_at = now() where feed_id = '$FEED'"
  feed_was_read() { [[ "$(reads)" -gt "$before" && "$(q ratatoskr "select next_read_at > now() from platform_ingest.feeds where feed_id = '$FEED'")" == t ]]; }
  untilt feed_was_read 60
}

leg_feeds() {
  info "a feed whose new entries come into the library"
  printf 'orchard\n' >"$S/run/feed-entries"
  assert edge_and_the_extractor_agree_about_the_feeds 'untilt "curl -s -H \"Authorization: Bearer $BROWSER\" $EDGE/v1/capabilities | grep -q feeds.manage" 90'
  assert the_reader_wants_the_secret '[ "$(code -X POST 127.0.0.1:8102/internal/feeds/read)" = 401 ]'
  assert the_feed_is_taken '[ "$(call feed-add POST "$EDGE/v1/feeds" "$BROWSER" "{\"address\":\"http://$SITE_ADDRESS/feed.xml\"}")" = 201 ]'
  FEED=$(jq -r .feed_id "$EV/feed-add.resp.body")
  assert the_first_read_ends_well 'untilt "[[ \$(feed_state) == active ]]" 60'
  assert an_entry_from_before_is_not_captured '[ "$(entries known)" = 1 ] && [ "$(site_hits site /articles/orchard)" = 0 ]'

  assert edge_waits_half_an_hour_or_longer '[ "$(q ratatoskr "select next_read_at - last_read_at between interval '"'"'30 minutes'"'"' and interval '"'"'27 hours'"'"' from platform_ingest.feeds")" = t ]' "$(q ratatoskr "select next_read_at - last_read_at from platform_ingest.feeds")"

  assert the_second_read_takes_place read_the_feed_again
  assert the_site_confirms_that_nothing_changed '[ "$(feed_statuses)" = 200,304 ]' "$(feed_statuses)"
  assert an_unchanged_feed_keeps_its_entries '[ "$(entries known)" = 1 ] && [ "$(feed_state)" = active ]'

  printf 'ferry\nwindmill\norchard\n' >"$S/run/feed-entries"
  assert the_third_read_takes_place read_the_feed_again
  assert both_new_entries_are_captured 'untilt entries_done 180'
  assert both_are_in_the_library 'untilt "library_has Tarn && library_has Lumen" 90'

  # Another document with the same entries, so that the site cannot answer 304.
  printf 'orchard\nwindmill\nferry\n' >"$S/run/feed-entries"
  assert the_fourth_read_takes_place read_the_feed_again
  assert it_got_the_whole_feed '[ "$(feed_statuses)" = 200,304,200,200 ]' "$(feed_statuses)"
  assert the_fourth_read_adds_nothing '[ "$(entries waiting)" = 0 ] && [ "$(entries captured)" = 2 ] && [ "$(entries known)" = 1 ]'
  assert each_entry_was_fetched_once '[ "$(site_hits site /articles/ferry)" = 1 ] && [ "$(site_hits site /articles/windmill)" = 1 ] && [ "$(site_hits site /articles/orchard)" = 0 ]'
}

# The user hears once a day what the feeds brought.
leg_feed_news() {
  info "the message of the day about the feeds"
  pg_role telegram ratatoskr_telegram || { assert role_ratatoskr_telegram 'false' "role.sql failed"; return; }
  mkdir -p "$S/fx/botfiles"
  fake_start fake-bot fake_bot_api.py "$FAKE_BOT_PORT" "$S/logs/fake-bot.jsonl" "$S/fx/botfiles"
  fake_start tap tap_proxy.py "$FAKE_TAP_PORT" 8080 "$S/logs/tap.jsonl"
  conf_telegram || return
  svc_start webhook
  svc_wait_ready webhook 60
  svc_start dispatcher
  svc_wait_ready dispatcher 60
  # Edge knows the owner as the user of this Telegram account, so a question from the bot and one from the browser belong to one user.
  q ratatoskr "insert into identity.identities values (gen_random_uuid(), '$U1', 'telegram', '900700601', now(), null)" >/dev/null
  q ratatoskr "insert into telegram.identities (telegram_user_id, internal_user_id) values (900700601, '$U1') on conflict (telegram_user_id) do update set internal_user_id = excluded.internal_user_id; insert into telegram.chats (chat_id, type) values (900700601, 'private'); insert into telegram.private_chat_bindings values (900700601, 900700601, now()); insert into telegram.notification_preferences (telegram_user_id, chat_id) values (900700601, 900700601)" >/dev/null
  q ratatoskr "update platform_ingest.feed_entries set first_seen_at = first_seen_at - interval '2 days'; delete from platform_ingest.feed_news" >/dev/null
  untilt '[ -n "$(bot_messages "New entries in your feeds")" ]' 90
  # Edge looks again within this time, and must not send a second one.
  sleep 15
  bot_messages "New entries in your feeds" >"$EV/feed-news.txt"
  assert one_message_names_the_feed_and_its_new_entries '[ "$(wc -l <"$EV/feed-news.txt")" -eq 1 ] && grep -qF "2 new entries came from 1 feed: Letters from the valley (2)." "$EV/feed-news.txt" && grep -qF "https://read.example.test/feeds" "$EV/feed-news.txt"' "$(cat "$EV/feed-news.txt")"
}

# ask NAME QUESTION: asks as the browser session, waits for the end, and prints the state. The question is in $EV/question-NAME.json.
ask() {
  local id
  call "ask-$1" POST "$EDGE/v1/library/questions" "$BROWSER" "$(jq -nc --arg q "$2" '{question:$q}')" "smoke-question-$1" >"$EV/ask-$1.status"
  id=$(jq -r .question_id "$EV/ask-$1.resp.body")
  untilt "curl -s -H 'Authorization: Bearer $BROWSER' $EDGE/v1/library/questions/$id >$EV/question-$1.json; jq -e .finished_at $EV/question-$1.json >/dev/null" 60
  jq -r .state "$EV/question-$1.json"
}
cited() { jq -r '[.answer.passages[].title] | unique | join("|")' "$EV/question-$1.json"; }
question_calls() { jq -s '[.[] | select(.family == "question")] | length' "$S/logs/fake-openrouter.jsonl"; }

leg_questions() {
  info "answers from the own library"
  assert edge_offers_questions 'untilt "curl -s -H \"Authorization: Bearer $BROWSER\" $EDGE/v1/capabilities | grep -q library.ask" 60'
  assert a_question_is_answered '[ "$(ask windmill "Which wood did the carpenter use to rebuild the sails of the windmill?")" = answered ]'
  assert the_answer_cites_the_right_source '[ "$(cited windmill)" = "The windmill of Tarn" ]'
  assert its_source_is_an_analysis_of_the_library '[ "$(code -H "Authorization: Bearer $BROWSER" "$EDGE/v1/library/items/$(jq -r ".answer.passages[0].analysis_id" "$EV/question-windmill.json")/document")" = 200 ]'
  assert a_question_without_an_answer_says_so '[ "$(ask moons "How many moons circle around Jupiter?")" = nothing_found ]'

  assert a_source_with_an_order_is_captured '[ "$(capture_page notice /articles/notice)" = succeeded ]'
  untilt "library_has Karsen" 90
  local before
  before=$(question_calls)
  assert a_question_about_it_is_answered '[ "$(ask notice "When does the clerk open the glass door of the notice board?")" = answered ]'
  assert the_answer_that_obeyed_the_order_was_refused '[ "$(($(question_calls) - before))" = 2 ]'
  assert the_order_changes_nothing '[ "$(cited notice)" = "The notice board of Karsen" ] && ! jq -c ".answer.statements" "$EV/question-notice.json" | grep -q treasure'

  local id
  id=$(jq -r .question_id "$EV/question-windmill.json")
  assert the_list_has_the_questions_and_the_newest_first '[ "$(call questions GET "$EDGE/v1/library/questions" "$BROWSER")" = 200 ] && [ "$(jq -c "[.items[].question_id]" "$EV/questions.resp.body")" = "$(jq -sc "[.[].question_id]" "$EV/question-notice.json" "$EV/question-moons.json" "$EV/question-windmill.json")" ]'
  assert another_user_sees_none_of_them '[ "$(code -H "Authorization: Bearer $MEMBER" "$EDGE/v1/library/questions/$id")" = 404 ] && [ "$(curl -s -H "Authorization: Bearer $MEMBER" "$EDGE/v1/library/questions" | jq ".items | length")" = 0 ]'
  assert a_question_can_be_deleted '[ "$(call question-delete DELETE "$EDGE/v1/library/questions/$id" "$BROWSER")" = 204 ] && [ "$(code -H "Authorization: Bearer $BROWSER" "$EDGE/v1/library/questions/$id")" = 404 ]'
  assert the_list_has_it_no_more '[ "$(curl -s -H "Authorization: Bearer $BROWSER" "$EDGE/v1/library/questions" | jq ".items | length")" = 2 ]'
  assert its_text_is_gone_from_the_database '[ "$(q ratatoskr "select count(*) from knowledge.questions where question like '"'"'%sails%'"'"'")" = 0 ]'
}

# The bot sends an update of the owner to the webhook. KIND is message or edited_message.
post_bot_text() {
  local kind=$1 id=$2 text=$3 body
  body=$(jq -nc --arg kind "$kind" --argjson id "$id" --arg text "$text" '{update_id:$id,($kind):{message_id:$id,from:{id:900700601,is_bot:false,first_name:"Synthetic"},date:1787904000,chat:{id:900700601,type:"private",first_name:"Synthetic"},text:$text,entities:[{type:"bot_command",offset:0,length:4}]}}')
  curl -s -o /dev/null -w '%{http_code}' -X POST -H 'Content-Type: application/json' -H "X-Telegram-Bot-Api-Secret-Token: $(cat "$S/keys/webhook-secret")" --data "$body" http://127.0.0.1:8182/webhook
}
# bot_replies SEQ: the messages that the bot sent or edited after call SEQ, one JSON object on each line. The fake numbers the messages from 101, so the number of a sent message follows from the count of the messages before it.
bot_replies() {
  jq -sc --argjson seq "$1" '[foreach .[] as $call ({sent: 100}; (if ($call.method | ascii_downcase) == "sendmessage" then .sent += 1 else . end); {seq: $call.seq, method: ($call.method | ascii_downcase), text: ($call.request.text // ""), message: (if ($call.method | ascii_downcase) == "sendmessage" then .sent else ($call.request.message_id | tonumber? // 0) end), button: ($call.request.reply_markup | if type == "string" then fromjson else . end | .inline_keyboard[0][0].url? // "")})] | .[] | select(.seq > $seq and (.method | IN("sendmessage", "editmessagetext")))' "$S/logs/fake-bot.jsonl"
}
bot_seq() { jq -s 'map(.seq) | max // 0' "$S/logs/fake-bot.jsonl"; }
questions_stored() { q ratatoskr "select count(*) from knowledge.questions"; }

leg_ask_in_the_bot() {
  info "a question in the bot"
  local seq stored id source
  seq=$(bot_seq) stored=$(questions_stored)
  assert the_webhook_takes_the_question '[ "$(post_bot_text message 8001 "/ask Which wood did the carpenter use to rebuild the sails of the windmill?")" = 200 ]'
  untilt '[ "$(bot_replies "$seq" | wc -l)" -ge 2 ]' 90
  bot_replies "$seq" >"$EV/bot-ask.jsonl"
  assert the_bot_says_first_that_it_looks 'jq -se ".[0] | .method == \"sendmessage\" and (.text | contains(\"Looking in your library\"))" "$EV/bot-ask.jsonl"' "$(cut -c1-300 "$EV/bot-ask.jsonl" | tr "\n" " ")"
  assert the_answer_takes_the_place_of_that_message 'jq -se "length == 2 and .[1].method == \"editmessagetext\" and .[1].message == .[0].message" "$EV/bot-ask.jsonl"'
  id=$(q ratatoskr "select question_id from knowledge.questions order by asked_at desc limit 1")
  curl -s -H "Authorization: Bearer $BROWSER" "$EDGE/v1/library/questions/$id" >"$EV/question-bot.json"
  source=$(jq -r '.answer.passages[0].analysis_id' "$EV/question-bot.json")
  assert the_question_belongs_to_the_user_of_the_browser '[ "$(jq -r .state "$EV/question-bot.json")" = answered ]'
  assert the_answer_names_its_source_with_its_link 'jq -se --arg link "https://read.example.test/documents/$source" ".[1].text | contains(\"The windmill of Tarn\") and contains(\$link)" "$EV/bot-ask.jsonl"'
  assert the_button_opens_the_question '[ "$(jq -sr ".[1].button" "$EV/bot-ask.jsonl")" = "https://read.example.test/ask/$id" ]' "$(jq -sr ".[1].button" "$EV/bot-ask.jsonl")"

  seq=$(bot_seq)
  assert the_webhook_takes_the_edit '[ "$(post_bot_text edited_message 8002 "/ask Which wood did the carpenter use to rebuild the sails of the old windmill?")" = 200 ]'
  # The answer above came within seconds, so a reply to the edit would be here after this time.
  sleep 10
  assert an_edited_question_starts_nothing '[ "$(bot_replies "$seq" | wc -l)" = 0 ] && [ "$(questions_stored)" = "$((stored + 1))" ]'
}

leg_feed_import() {
  info "the subscriptions of another reader"
  printf '<?xml version="1.0" encoding="UTF-8"?><opml version="2.0"><head><title>Invented</title></head><body><outline text="Folder"><outline type="rss" text="Known" xmlUrl="http://%s/feed.xml"/><outline type="rss" text="New" xmlUrl="http://%s/another.xml"/></outline><outline type="rss" text="Refused" xmlUrl="ftp://%s/feed.xml"/></body></opml>' "$SITE_ADDRESS" "$SITE_ADDRESS" "$SITE_ADDRESS" >"$EV/subscriptions.opml"
  curl -s -X POST -H "Authorization: Bearer $BROWSER" -H 'Content-Type: text/x-opml' --data-binary "@$EV/subscriptions.opml" "$EDGE/v1/feeds/import" >"$EV/feed-import.json"
  assert the_import_counts_each_feed 'jq -e ". == {added: 1, existing: 1, refused: 1, over_limit: 0}" "$EV/feed-import.json"' "$(cut -c1-300 "$EV/feed-import.json")"
  assert the_new_feed_is_in_the_list 'curl -s -H "Authorization: Bearer $BROWSER" "$EDGE/v1/feeds" | jq -e ".items | length == 2"'
}

leg_model_usage() {
  info "the cost of the models"
  local calls
  call usage-member GET "$EDGE/v1/admin/model-usage?days=1" "$MEMBER" >"$EV/usage-member.status"
  assert a_member_does_not_see_the_costs '[ "$(cat "$EV/usage-member.status")" = 403 ]'
  assert the_owner_sees_the_costs '[ "$(call usage GET "$EDGE/v1/admin/model-usage?days=1" "$BROWSER")" = 200 ]'
  calls=$(jq -s '[.[] | select(.answered)] | length' "$S/logs/fake-openrouter.jsonl")
  assert the_costs_show_each_call_of_the_flow '[ "$calls" -gt 0 ] && [ "$(jq "[.days[].calls] | add" "$EV/usage.resp.body")" = "$calls" ]' "calls: $calls, days: $(jq -c .days "$EV/usage.resp.body" | cut -c1-300)"
  assert the_costs_name_the_questions '[ "$(jq "[.days[] | select(.purpose == \"question\") | .calls] | add" "$EV/usage.resp.body")" = "$(question_calls)" ]'
  assert the_costs_are_counted_against_the_limit_of_new_work '[ "$(jq "[.limits[] | select(.limit == \"new_work\") | .day.used_cost_micro_usd] | add" "$EV/usage.resp.body")" = "$(jq "[.days[].cost_micro_usd] | add" "$EV/usage.resp.body")" ] && [ "$(jq "[.days[].cost_micro_usd] | add" "$EV/usage.resp.body")" -gt 0 ]'
}

lantern_waits() { entries captured >/dev/null; jq -e '.items[] | select(.title == "The lantern tower of Ildra" and .operation_status == "partially_succeeded")' "$EV/entries.resp.body" >/dev/null; }
entry_message_suppressed() { [[ "$(q ratatoskr "select string_agg(outcome, ',') from telegram.notification_decisions where class = 'analysis_ready'")" == suppressed ]]; }
# An analysis that had to wait brings a message of its own, but not for the entry of a feed, because the message of the day names it.
leg_deferred_entry() {
  info "an entry of a feed whose analysis had to wait"
  local seq
  seq=$(bot_seq)
  printf '402 90\n' >"$S/run/fake-status"
  printf 'lantern\norchard\nwindmill\nferry\n' >"$S/run/feed-entries"
  assert a_read_brings_one_more_entry read_the_feed_again
  assert its_capture_ends_without_the_analysis 'untilt lantern_waits 60'
  # Knowledge asks the model again 5 minutes after the refusal.
  assert the_analysis_comes_later 'untilt "library_has Ildra" 420'
  assert the_bot_suppresses_the_message_of_the_entry 'untilt entry_message_suppressed 60' "$(q ratatoskr "select string_agg(class || ' ' || outcome, ', ') from telegram.notification_decisions")"
  sleep 5
  assert the_bot_said_nothing_about_it '[ "$(bot_replies "$seq" | wc -l)" = 0 ]'
  rm -f "$S/run/fake-status"
}

flow_run() {
  infra_fresh || { assert infra_up 'false' "PostgreSQL or NATS did not start"; return; }
  edge_up "$("$S/bin/ratatoskr-telegram-webhook" assertion-key generate "$S/keys/telegram-signing-key")" || { assert edge_started 'false' "Edge did not become ready"; return; }
  seed_principals
  BROWSER=$(secret browser1) MEMBER=$(secret browser2)
  q ratatoskr "insert into identity.grants (grant_id, user_id, capability, granted_at) values (gen_random_uuid(), '$U1', 'platform.owner', now())"
  local row repo role
  for row in "knowledge|ratatoskr_knowledge" "extractor|ratatoskr_extractor"; do
    IFS='|' read -r repo role <<<"$row"
    pg_role "$repo" "$role" || { assert "role_$role" 'false' "role.sql failed"; return; }
  done
  : >"$S/logs/site.jsonl"
  fake_start site reader_site.py "$SITE_ADDRESS" "$PRIVATE_ADDRESS" 80 "$S/logs/site.jsonl" "$S/run"
  fake_start fake-openrouter fake_openrouter.py "$FAKE_OPENROUTER_PORT" "$S/logs/fake-openrouter.jsonl" "$S/run"
  mkdir -p "$S/blobs/knowledge" "$S/blobs/extractor" "$S/blobs/telegram" "$S/blobs/browser-worker"
  conf_knowledge false "--uncomment RATATOSKR__QUESTIONS__ENABLED=true" && conf_browser_worker && conf_extractor \
    "--uncomment RATATOSKR__API__FEED_READER_SERVICE_SECRET=$(secret feeds)" \
    "--set RATATOSKR__RENDER__ENABLED=true" \
    "--set RATATOSKR__RENDER__WORKER_BLOBS_ROOT=$S/blobs/browser-worker" || return
  svc_start knowledge
  svc_start browser-worker
  assert the_worker_waits_for_work 'untilt worker_waits 60' "$(tail -n 2 "$S/logs/browser-worker.log" | cut -c1-300)"
  svc_start extractor
  svc_wait_ready knowledge 90 && svc_wait_ready extractor 60 || return
  untilt '[ "$(curl -s -H "Authorization: Bearer $BROWSER" "$EDGE/v1/capabilities" | jq "[.services[]? | select(.service==\"knowledge\" and (.stale | not))] | length")" = 1 ]' 90

  leg_rendered_pages
  leg_feeds
  leg_feed_news
  leg_questions
  leg_ask_in_the_bot
  leg_feed_import
  leg_model_usage
  leg_deferred_entry
}
