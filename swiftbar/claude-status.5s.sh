#!/bin/bash
# <xbar.title>Claude 任務狀態</xbar.title>
# <xbar.desc>顯示本機正在執行的 Claude Code session 與進度</xbar.desc>
# <swiftbar.hideAbout>true</swiftbar.hideAbout>
# <swiftbar.hideRunInTerminal>true</swiftbar.hideRunInTerminal>
# <swiftbar.hideDisablePlugin>true</swiftbar.hideDisablePlugin>
# <swiftbar.hideSwiftBar>true</swiftbar.hideSwiftBar>
#
# 檔名中的 5s 是刷新間隔，想改就改檔名（例如 claude-status.2s.sh）。

DIR="$HOME/.claude/claude-status/sessions"
APPDIR="$HOME/Library/Application Support/Claude/claude-code-sessions"
JQ=""
for c in /usr/bin/jq /opt/homebrew/bin/jq /usr/local/bin/jq; do
  [ -x "$c" ] && JQ="$c" && break
done
if [ -z "$JQ" ]; then echo "✳︎ !"; echo "---"; echo "找不到 jq，請先安裝：brew install jq"; exit 0; fi
mkdir -p "$DIR" 2>/dev/null

# 選單裡「清除已結束的紀錄」會帶 clear 參數呼叫自己
if [ "$1" = "clear" ]; then
  for f in "$DIR"/*.json; do
    [ -f "$f" ] || continue
    s=$("$JQ" -r '.status // ""' "$f" 2>/dev/null)
    [ "$s" = "running" ] || [ "$s" = "waiting" ] || rm -f "$f" "${f%.json}.link"
  done
  exit 0
fi

# 超過一天沒動的紀錄直接丟掉（session 被強制關掉時不會收到結束事件）
find "$DIR" -name '*.json' -mmin +1440 -delete 2>/dev/null
find "$DIR" -name '*.tmp' -mmin +5 -delete 2>/dev/null

shopt -s nullglob
files=("$DIR"/*.json)

# 沒有對應狀態檔的 .link 快取一併清掉
for l in "$DIR"/*.link; do
  [ -f "${l%.link}.json" ] || rm -f "$l"
done

if [ ${#files[@]} -eq 0 ]; then
  echo "✳︎"
  echo "---"
  echo "目前沒有 Claude session"
  echo "---"
  echo "重新整理 | refresh=true"
  exit 0
fi

# 找出每個 session 在桌面 app 裡的對應檔，取得 app 內編號（跳轉用）與對話標題。
# 對應檔路徑快取在 <session>.link；"-" 代表不是桌面 app 的 session（例如終端機 CLI）。
now=$(date +%s)
meta='{}'
for f in "${files[@]}"; do
  sid=$(basename "$f" .json)
  link="$DIR/$sid.link"
  lf=""
  [ -f "$link" ] && lf=$(cat "$link")
  if [ "$lf" != "-" ] && { [ -z "$lf" ] || [ ! -f "$lf" ]; }; then
    lf=""
    [ -d "$APPDIR" ] && lf=$(grep -rlF --include='local_*.json' "\"$sid\"" "$APPDIR" 2>/dev/null | head -1)
    if [ -n "$lf" ]; then
      printf '%s' "$lf" >"$link"
    elif [ $((now - $(stat -f %B "$f" 2>/dev/null || echo "$now"))) -gt 30 ]; then
      printf '%s' "-" >"$link"
    fi
  fi
  if [ -n "$lf" ] && [ "$lf" != "-" ] && [ -f "$lf" ]; then
    m=$("$JQ" -c --arg sid "$sid" --argjson m "$meta" \
      '$m + {($sid): {local: (.sessionId // ""), title: (.title // "")}}' "$lf" 2>/dev/null) && meta="$m"
  fi
done

"$JQ" -s -r --argjson now "$now" --argjson meta "$meta" --arg self "$0" '
  def ago($s):
    if $s < 60 then "\($s) 秒"
    elif $s < 3600 then "\($s / 60 | floor) 分"
    else "\($s / 3600 | floor) 小時 \(($s % 3600) / 60 | floor) 分" end;
  def clean: tostring | gsub("[|\\n\\r]"; " ");
  def toolname: sub("^mcp__.*__"; "");
  def order: {"waiting": 0, "running": 1, "stale": 2, "done": 3, "idle": 4}[.status] // 5;
  # 組一行：文字 + 參數（去掉空的）
  def line($text; $params): ([$params[] | select(. != "")] | join(" ")) as $p
    | if $p == "" then $text else "\($text) | \($p)" end;

  map(select(type == "object" and .updated != null))
  | map(. + {age: ($now - .updated)})
  | map(if .status == "running" and .age > 7200 then .status = "stale" else . end)
  | map(select((.status == "idle" | not) and ((.status == "done" and .age > 10800) | not)))
  | sort_by([order, .age]) as $s
  | ([$s[] | select(.status == "running")] | length) as $run
  | ([$s[] | select(.status == "waiting")] | length) as $wait
  | (
      if $wait > 0 and $run > 0 then "✳︎ ▶\($run) ⏸\($wait) | color=orange"
      elif $wait > 0 then "✳︎ ⏸\($wait) | color=orange"
      elif $run > 0 then "✳︎ ▶\($run)"
      else "✳︎" end
    ),
    "---",
    ( ("active", "done") as $sec
      | ($s | map(select((.status == "done") == ($sec == "done")))) as $list
      | (if $sec == "done" and ($list | length) > 0 then "---" else empty end),
        (if $sec == "active" then "執行中（\($list | length)） | size=12"
         elif ($list | length) > 0 then "已完成（\($list | length)） | size=12"
         else empty end),
        (if $sec == "active" and ($list | length) == 0 then "沒有執行中的任務 | color=gray" else empty end),
        ( $list[]
          | ($meta[.session_id] // {}) as $m
          | (.cwd // "" | split("/") | last // "?" | clean) as $folder
          | (if ($m.title // "") != "" then ($m.title | clean) else $folder end) as $name
          | (if (.total // 0) > 0 then "  \([.done // 0, .total] | min)/\(.total)" else "" end) as $prog
          # 桌面 app 的 session：點了跳到該對話；其他（終端機 CLI）：點了打開資料夾
          | (if ($m.local // "") | test("^local_[A-Za-z0-9-]{1,64}$") then
               "bash=/usr/bin/open param1=claude://code/continue?session=\($m.local) terminal=false"
             elif (.cwd // "") != "" then
               "bash=/usr/bin/open param1=\"\(.cwd)\" terminal=false"
             else "" end) as $action
          | (
              if .status == "waiting" then
                line("⏸ \($name) — 等你回應\($prog)"; ["color=orange", $action])
              elif .status == "running" then
                line("▶ \($name) — 執行中\($prog)"
                     + (if (.tool // "") != "" then " · \(.tool | toolname | clean)" else "" end)
                     + (if .started then " · 已跑 \(ago($now - .started))" else "" end); [$action])
              elif .status == "stale" then
                line("… \($name) — 超過 2 小時沒動靜"; ["color=gray", $action])
              else
                line("✓ \($name) — 已完成\($prog) · \(ago(.age))前"; [$action])
              end
            ),
            (if (.status == "waiting") and ((.message // "") != "") then "\(.message | clean) | size=11 color=orange" else empty end),
            (if (.status == "running") and ((.step // "") != "") then "目前步驟：\(.step | clean) | size=11" else empty end),
            (if (.prompt // "") != "" then "\(.prompt | clean) | size=11 color=gray" else empty end)
        )
    ),
    "---",
    "清除已結束的紀錄 | bash=\"\($self)\" param1=clear terminal=false refresh=true",
    "重新整理 | refresh=true"
' "${files[@]}" 2>/dev/null || { echo "✳︎ !"; echo "---"; echo "狀態檔讀取失敗"; }
