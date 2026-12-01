#!/bin/bash
# 安裝 Claude 狀態選單列工具。可重複執行，不會重複加入 hook。
#   ./install.sh               一般安裝
#   ./install.sh --no-swiftbar 只裝腳本與 hooks，不碰 SwiftBar（測試用）
set -e

SRC="$(cd "$(dirname "$0")" && pwd)"
DEST="$HOME/.claude/claude-status"
SETTINGS="$HOME/.claude/settings.json"
HOOK="$DEST/hook.sh"
PLUGIN_NAME="claude-status.5s.sh"
WITH_SWIFTBAR=1
[ "$1" = "--no-swiftbar" ] && WITH_SWIFTBAR=0

say() { printf '%s\n' "$*"; }
die() { printf '錯誤：%s\n' "$*" >&2; exit 1; }

[ "$(uname)" = "Darwin" ] || die "這個工具只支援 macOS。"
[ -f "$SRC/hook.sh" ] && [ -f "$SRC/swiftbar/$PLUGIN_NAME" ] || die "找不到腳本，請在 repo 資料夾裡執行 ./install.sh。"

# 1. jq（macOS 15 起內建；較舊的系統用 Homebrew 補裝）
JQ=""
for c in /usr/bin/jq /opt/homebrew/bin/jq /usr/local/bin/jq; do
  [ -x "$c" ] && JQ="$c" && break
done
if [ -z "$JQ" ]; then
  command -v brew >/dev/null 2>&1 || die "找不到 jq，也沒有 Homebrew。請先安裝 jq 再重跑。"
  say "→ 安裝 jq"
  brew install jq
  JQ="$(command -v jq)"
fi

# 2. 複製腳本
say "→ 複製腳本到 $DEST"
mkdir -p "$DEST/swiftbar" "$DEST/sessions"
cp "$SRC/hook.sh" "$HOOK"
cp "$SRC/swiftbar/$PLUGIN_NAME" "$DEST/swiftbar/$PLUGIN_NAME"
chmod +x "$HOOK" "$DEST/swiftbar/$PLUGIN_NAME"

# 3. 把 hooks 合併進 Claude Code 設定（保留原有設定與其他 hook）
say "→ 更新 $SETTINGS"
mkdir -p "$HOME/.claude"
[ -f "$SETTINGS" ] || echo '{}' >"$SETTINGS"
"$JQ" -e 'type == "object"' "$SETTINGS" >/dev/null 2>&1 || die "$SETTINGS 不是合法的 JSON，請先修正。"
cp "$SETTINGS" "$SETTINGS.before-claude-status.bak"
"$JQ" --arg h "$HOOK" '
  def add($ev; $tool):
    .hooks[$ev] = ((.hooks[$ev] // [])
      | if any(.[]; any(.hooks[]?; .command == $h)) then .
        else . + [(if $tool then {matcher: "*"} else {} end) + {hooks: [{type: "command", command: $h}]}]
        end);
  .hooks = (.hooks // {})
  | add("SessionStart"; false) | add("UserPromptSubmit"; false)
  | add("PreToolUse"; true) | add("PostToolUse"; true)
  | add("Notification"; false) | add("Stop"; false) | add("SessionEnd"; false)
' "$SETTINGS" >"$SETTINGS.tmp"
"$JQ" -e . "$SETTINGS.tmp" >/dev/null && mv "$SETTINGS.tmp" "$SETTINGS"

# 4. SwiftBar
if [ "$WITH_SWIFTBAR" = 1 ]; then
  if [ ! -d /Applications/SwiftBar.app ] && [ ! -d "$HOME/Applications/SwiftBar.app" ]; then
    if command -v brew >/dev/null 2>&1; then
      say "→ 安裝 SwiftBar"
      brew install --cask swiftbar
    else
      say "！沒有 Homebrew，請自行從 https://swiftbar.app 安裝 SwiftBar，再重跑一次 ./install.sh。"
    fi
  fi
  CUR="$(defaults read com.ameba.SwiftBar PluginDirectory 2>/dev/null || true)"
  if [ -z "$CUR" ]; then
    defaults write com.ameba.SwiftBar PluginDirectory "$DEST/swiftbar"
    say "→ SwiftBar 外掛資料夾設為 $DEST/swiftbar"
  elif [ "$CUR" != "$DEST/swiftbar" ]; then
    # 已經在用 SwiftBar：不動原本的外掛資料夾，放一個連結進去
    mkdir -p "$CUR"
    ln -sf "$DEST/swiftbar/$PLUGIN_NAME" "$CUR/$PLUGIN_NAME"
    say "→ 已把外掛連結到你現有的 SwiftBar 資料夾 $CUR"
  fi
  open -a SwiftBar 2>/dev/null || true
fi

say ""
say "安裝完成。之後新開的 Claude Code session 會出現在選單列的 ✳︎ 圖示裡。"
say "想開機自動啟動：到 SwiftBar 的偏好設定勾選 Launch at Login。"
