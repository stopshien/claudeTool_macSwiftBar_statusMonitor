#!/bin/bash
# Claude Code hook：把每個 session 的狀態寫成一個 JSON 檔，給 SwiftBar 腳本讀。
# 從 stdin 收 hook 事件，永遠安靜結束（exit 0、不輸出），不影響 Claude 本身。

DIR="$HOME/.claude/claude-status/sessions"
JQ=""
for c in /usr/bin/jq /opt/homebrew/bin/jq /usr/local/bin/jq; do
  [ -x "$c" ] && JQ="$c" && break
done
[ -z "$JQ" ] && exit 0
mkdir -p "$DIR" 2>/dev/null

input=$(cat)
sid=$("$JQ" -r '.session_id // empty' <<<"$input" 2>/dev/null)
[ -z "$sid" ] && exit 0
case "$sid" in *[!A-Za-z0-9_-]*) exit 0 ;; esac

f="$DIR/$sid.json"
event=$("$JQ" -r '.hook_event_name // empty' <<<"$input" 2>/dev/null)

if [ "$event" = "SessionEnd" ]; then
  rm -f "$f" "$DIR/$sid.link"
  exit 0
fi

prev='{}'
if [ -f "$f" ] && "$JQ" -e 'type == "object"' "$f" >/dev/null 2>&1; then
  prev=$(cat "$f")
fi

tmp="$f.$$.tmp"
"$JQ" -n --argjson i "$input" --argjson prev "$prev" --argjson now "$(date +%s)" '
  def count_done: [.[]? | select(.status == "completed")] | length;
  def current: ([.[]? | select(.status == "in_progress")][0] // {}) | (.content // .activeForm // "");

  ($i.hook_event_name // "") as $e
  | ($i.tool_name // "") as $t
  | ($i.tool_input // {}) as $ti
  | $prev
  | .session_id = $i.session_id
  | .cwd = ($i.cwd // .cwd // "")
  | .updated = $now
  | if $e == "SessionStart" then
      .status = (.status // "idle")
    elif $e == "UserPromptSubmit" then
      .status = "running" | .tool = "" | .message = "" | .started = $now
      # 系統自動送進來的事件（<task-notification> 之類）不是你打的字，保留上一句
      | (($i.prompt // "") | gsub("\\s+"; " ") | sub("^ "; "")) as $p
      | if ($p | startswith("<")) and ((.prompt // "") != "") then . else .prompt = ($p | .[0:70]) end
    elif $e == "PreToolUse" then
      .status = "running" | .tool = $t | .message = ""
      | if $t == "TodoWrite" and ($ti.todos | type) == "array" then
          .total = ($ti.todos | length) | .done = ($ti.todos | count_done) | .step = ($ti.todos | current)
        elif ($t | endswith("update_plan")) then
          if ($ti.items | type) == "array" then
            .total = ($ti.items | length) | .done = ($ti.items | count_done) | .step = ($ti.items | current)
          elif $ti.advance == true then
            .done = ((.done // 0) + 1) | .step = ""
          elif ($ti.done | type) == "array" then
            .done = ((.done // 0) + ($ti.done | length)) | .step = ""
          else . end
        elif $t == "TaskCreate" then
          .total = ((.total // 0) + 1)
        elif $t == "TaskUpdate" and $ti.status == "completed" then
          .done = ((.done // 0) + 1)
        else . end
    elif $e == "PostToolUse" then
      .status = "running" | .tool = "" | .message = ""
    elif $e == "Notification" then
      if ($i.notification_type // "") == "idle_prompt"
         or (($i.message // "") | test("waiting for your input"; "i")) then
        .status = "done" | .tool = ""
      else
        .status = "waiting" | .message = (($i.message // "") | gsub("\\s+"; " ") | .[0:90])
      end
    elif $e == "Stop" then
      .status = "done" | .tool = "" | .message = ""
    else . end
' >"$tmp" 2>/dev/null && mv -f "$tmp" "$f" || rm -f "$tmp"

exit 0
