#!/usr/bin/env bash
# shellcheck disable=SC2034
# What the flows with a reader do through Edge as the browser session of user 1 ($BROWSER): captures of pages of fixtures/reader_site.py, the search, the feeds and the questions. Source after lib/assert.sh; it runs nothing.

# capture_page NAME PATH: captures a page of the site. Prints the end of the operation, and leaves it in $EV/op-NAME.json.
capture_page() {
  call "capture-$1" POST "$EDGE/v1/captures" "$BROWSER" "$(jq -nc --arg u "http://$SITE_ADDRESS$2" '{url:$u}')" "smoke-$1" >"$EV/capture-$1.status"
  pollop "$(jq -r .operation_id "$EV/capture-$1.resp.body")" "$BROWSER" 150 "$1"
}

library_has() { [[ "$(library_count "$1")" -ge 1 ]]; }
library_count() { curl -s -H "Authorization: Bearer $BROWSER" "$EDGE/v1/library/search?q=$1" | jq '[.. | objects | select(has("title"))] | length'; }
site_hits() { jq -s --arg s "$1" --arg p "${2:-}" '[.[] | select(.service == $s and ($p == "" or .path == $p))] | length' "$S/logs/site.jsonl"; }

# The feed of the site, after a flow has set FEED to its id.
feed_state() { call feeds GET "$EDGE/v1/feeds" "$BROWSER" >/dev/null; jq -r '.items[0].state' "$EV/feeds.resp.body"; }
# entries STATE: how many entries of the feed have a state.
entries() { call entries GET "$EDGE/v1/feeds/$FEED/entries" "$BROWSER" >/dev/null; jq --arg s "$1" '[.items[] | select(.state == $s)] | length' "$EV/entries.resp.body"; }
reads() { site_hits site /feed.xml; }

# read_the_feed_again: makes the feed due and waits until Edge has read it.
read_the_feed_again() {
  local before
  before=$(reads)
  q ratatoskr "update platform_ingest.feeds set next_read_at = now() where feed_id = '$FEED'"
  feed_was_read() { [[ "$(reads)" -gt "$before" && "$(q ratatoskr "select next_read_at > now() from platform_ingest.feeds where feed_id = '$FEED'")" == t ]]; }
  untilt feed_was_read 60
}

# ask NAME QUESTION: asks as the browser session, waits for the end, and prints the state. The question is in $EV/question-NAME.json.
ask() {
  local id
  call "ask-$1" POST "$EDGE/v1/library/questions" "$BROWSER" "$(jq -nc --arg q "$2" '{question:$q}')" "smoke-question-$1" >"$EV/ask-$1.status"
  id=$(jq -r .question_id "$EV/ask-$1.resp.body")
  untilt "curl -s -H 'Authorization: Bearer $BROWSER' $EDGE/v1/library/questions/$id >$EV/question-$1.json; jq -e .finished_at $EV/question-$1.json >/dev/null" 60
  jq -r .state "$EV/question-$1.json"
}
