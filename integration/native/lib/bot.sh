#!/usr/bin/env bash
# shellcheck disable=SC2034
# What the flows F8 and F9 do with the bot: the webhook and the dispatcher as shipped, against fixtures/fake_bot_api.py. Source after lib/services.sh; it runs nothing. The flow gives the public key of $S/keys/telegram-signing-key to Edge first.

OWNER_CHAT=900700601

# bot_up: starts the fake, the webhook and the dispatcher, and makes user 1 the owner of the chat. Edge then knows the owner as the user of this Telegram account, so the bot and the browser act for one user.
bot_up() {
  pg_role telegram ratatoskr_telegram || { assert role_ratatoskr_telegram 'false' "role.sql failed"; return 1; }
  mkdir -p "$S/fx/botfiles" "$S/blobs/telegram"
  fake_start fake-bot fake_bot_api.py "$FAKE_BOT_PORT" "$S/logs/fake-bot.jsonl" "$S/fx/botfiles"
  fake_start tap tap_proxy.py "$FAKE_TAP_PORT" 8080 "$S/logs/tap.jsonl"
  conf_telegram || return 1
  svc_start webhook
  svc_wait_ready webhook 60
  svc_start dispatcher
  svc_wait_ready dispatcher 60
  q ratatoskr "insert into identity.identities values (gen_random_uuid(), '$U1', 'telegram', '$OWNER_CHAT', now(), null)" >/dev/null
  q ratatoskr "insert into telegram.identities (telegram_user_id, internal_user_id) values ($OWNER_CHAT, '$U1') on conflict (telegram_user_id) do update set internal_user_id = excluded.internal_user_id; insert into telegram.chats (chat_id, type) values ($OWNER_CHAT, 'private'); insert into telegram.private_chat_bindings values ($OWNER_CHAT, $OWNER_CHAT, now()); insert into telegram.notification_preferences (telegram_user_id, chat_id) values ($OWNER_CHAT, $OWNER_CHAT)" >/dev/null
}

post_to_webhook() { curl -s -o /dev/null -w '%{http_code}' -X POST -H 'Content-Type: application/json' -H "X-Telegram-Bot-Api-Secret-Token: $(cat "$S/keys/webhook-secret")" --data "$1" http://127.0.0.1:8182/webhook; }

# post_bot_text KIND ID TEXT: a text of the owner. KIND is message or edited_message, and ID is the number of the update and of the message. Prints the status.
post_bot_text() {
  post_to_webhook "$(jq -nc --arg kind "$1" --argjson id "$2" --arg text "$3" --argjson owner "$OWNER_CHAT" '{update_id:$id,($kind):({message_id:$id,from:{id:$owner,is_bot:false,first_name:"Synthetic"},date:1787904000,chat:{id:$owner,type:"private",first_name:"Synthetic"},text:$text} + (if $text | startswith("/") then {entities:[{type:"bot_command",offset:0,length:($text | split(" ")[0] | length)}]} else {} end))}')"
}

# press_button ID MESSAGE DATA: the owner presses the button with DATA under a message of the bot. ID is the number of the update. Prints the status.
press_button() {
  post_to_webhook "$(jq -nc --argjson id "$1" --argjson message "$2" --arg data "$3" --argjson owner "$OWNER_CHAT" '{update_id:$id,callback_query:{id:"callback-\($id)",from:{id:$owner,is_bot:false,first_name:"Synthetic"},chat_instance:"private",data:$data,message:{message_id:$message,from:{id:700100200,is_bot:true,first_name:"Ratatoskr"},date:1787904000,chat:{id:$owner,type:"private",first_name:"Synthetic"},text:"synthetic"}}}')"
}

bot_seq() { jq -s 'map(.seq) | max // 0' "$S/logs/fake-bot.jsonl"; }
# bot_replies SEQ: the messages that the bot sent or edited after call SEQ, one JSON object on each line. The fake numbers the messages from 101, so the number of a sent message follows from the count of the messages before it. button is the address of the first button, and data has what the others carry.
bot_replies() {
  jq -sc --argjson seq "$1" '[foreach .[] as $call ({sent: 100}; (if ($call.method | ascii_downcase) == "sendmessage" then .sent += 1 else . end); ($call.request.reply_markup | if type == "string" then fromjson else . end | .inline_keyboard // []) as $rows | {seq: $call.seq, method: ($call.method | ascii_downcase), text: ($call.request.text // ""), message: (if ($call.method | ascii_downcase) == "sendmessage" then .sent else ($call.request.message_id | tonumber? // 0) end), button: ($rows[0][0].url? // ""), data: [$rows[][] | .callback_data // empty]})] | .[] | select(.seq > $seq and (.method | IN("sendmessage", "editmessagetext")))' "$S/logs/fake-bot.jsonl"
}
# bot_messages TEXT: the messages that hold a text, one on each line.
bot_messages() { [[ -f "$S/logs/fake-bot.jsonl" ]] && jq -rs --arg title "$1" '[.[] | select((.method | ascii_downcase) == "sendmessage") | .request.text // "" | select(contains($title)) | gsub("\n"; " ")] | .[]' "$S/logs/fake-bot.jsonl"; }
# sent_after SEQ N: the number of the Nth message that the bot sent after call SEQ.
sent_after() { bot_replies "$1" | jq -sr --argjson n "$2" '[.[] | select(.method == "sendmessage")][$n - 1].message // 0'; }
# shown MESSAGE FILTER: what jq reads from a message as the chat shows it now. says MESSAGE TEXT: whether it holds a text.
shown() { bot_replies 0 | jq -sr --argjson message "$1" "map(select(.message == \$message)) | last | $2"; }
says() { [[ "$(shown "$1" .text)" == *"$2"* ]]; }
# reply_says SEQ N TEXT, reply_has_buttons SEQ N: the same for the Nth message after call SEQ, for untilt.
reply_says() { says "$(sent_after "$1" "$2")" "$3"; }
reply_has_buttons() { [[ "$(shown "$(sent_after "$1" "$2")" '.data | length')" == 2 ]]; }
