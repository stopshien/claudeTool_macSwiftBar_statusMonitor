#!/bin/bash
# 移除 Claude 狀態選單列工具：拿掉 hooks、刪除腳本與狀態檔。SwiftBar 本身不會被移除。
set -e

DEST="$HOME/.claude/claude-status"
SETTINGS="$HOME/.claude/settings.json"
PLUGIN_NAME="claude-status.5s.sh"

JQ=""
for c in /usr/bin/jq /opt/homebrew/bin/jq /usr/local/bin/jq; do
  [ -x "$c" ] && JQ="$c" && break
done

if [ -f "$SETTINGS" ] && [ -n "$JQ" ]; then
  echo "→ 從 $SETTINGS 移除 hooks"
  cp "$SETTINGS" "$SETTINGS.before-claude-status-uninstall.bak"
  "$JQ" '
    if (.hooks | type) == "object" then
      .hooks |= (
        with_entries(.value |= (
          map(.hooks |= map(select((.command // "") | endswith("/claude-status/hook.sh") | not)))
          | map(select((.hooks | length) > 0))))
        | with_entries(select((.value | length) > 0)))
      | if .hooks == {} then del(.hooks) else . end
    else . end
  ' "$SETTINGS" >"$SETTINGS.tmp"
  "$JQ" -e . "$SETTINGS.tmp" >/dev/null && mv "$SETTINGS.tmp" "$SETTINGS"
elif [ -f "$SETTINGS" ]; then
  echo "！找不到 jq，請手動把 $SETTINGS 裡指向 claude-status/hook.sh 的 hook 刪掉。"
fi

# 如果外掛是用連結放進別的 SwiftBar 資料夾，把連結拿掉
CUR="$(defaults read com.ameba.SwiftBar PluginDirectory 2>/dev/null || true)"
if [ -n "$CUR" ] && [ "$CUR" != "$DEST/swiftbar" ] && [ -L "$CUR/$PLUGIN_NAME" ]; then
  rm -f "$CUR/$PLUGIN_NAME"
elif [ "$CUR" = "$DEST/swiftbar" ]; then
  defaults delete com.ameba.SwiftBar PluginDirectory 2>/dev/null || true
fi

echo "→ 刪除 $DEST"
rm -rf "$DEST"

echo ""
echo "已移除。SwiftBar 還在，不需要的話可以執行：brew uninstall --cask swiftbar"
