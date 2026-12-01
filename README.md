# claudeTool_macSwiftBar_statusMonitor

在 macOS 選單列顯示 Claude Code 各個 session 的狀態：哪些在執行、哪些在等你回應、進度到第幾步。以 SwiftBar 加 Claude Code hooks 實作，非官方工具。

> 這是個人做的小工具，與 Anthropic 無關。

## 會看到什麼

選單列平常只有一個 `✳︎`。有任務時變成 `✳︎ ▶2 ⏸1`：

- `▶` 是執行中的 session 數量
- `⏸` 是正在等你回應（例如等你授權）的數量，這時整段會變橘色

點開後分成兩區：

```text
執行中（2）
⏸ 修登入頁 bug — 等你回應  1/2
▶ 憑證展期修正 — 執行中  1/3 · Bash · 已跑 2 分
   目前步驟：修 bug
────────────
已完成（1）
✓ 整理文件 — 已完成 · 5 分前
```

- 名稱是 Claude 桌面 app 裡的對話標題；終端機開的 session 則顯示專案資料夾名
- 點一個 session 會跳到 Claude 桌面 app 的那個對話；終端機開的 session 改成打開專案資料夾
- 已完成的項目保留 3 小時，也可以用選單底部的「清除已結束的紀錄」手動清掉

## 需求

- macOS
- [Claude Code](https://claude.com/claude-code)（終端機 CLI 或 Claude 桌面 app 的 Code 分頁都可以）
- [Homebrew](https://brew.sh)（用來安裝 SwiftBar；macOS 15 之前的系統也會用它補裝 `jq`）

## 安裝

```bash
git clone https://github.com/stopshien/claudeTool_macSwiftBar_statusMonitor.git
cd claudeTool_macSwiftBar_statusMonitor
./install.sh
```

安裝腳本會做這幾件事：

1. 把腳本複製到 `~/.claude/claude-status/`
2. 把 7 個 hook 合併進 `~/.claude/settings.json`（原檔備份成 `settings.json.before-claude-status.bak`，不會動到你原有的設定和其他 hook）
3. 沒裝 SwiftBar 的話用 Homebrew 安裝，並指定外掛資料夾；已經在用 SwiftBar 的話，只會在你現有的外掛資料夾放一個連結
4. 啟動 SwiftBar

可以重複執行，更新時 `git pull` 後再跑一次 `./install.sh` 即可。

想開機自動啟動，到 SwiftBar 的偏好設定勾選 Launch at Login。

## 移除

```bash
./uninstall.sh
```

會拿掉 hooks、刪除 `~/.claude/claude-status/`。SwiftBar 本身不會被移除。

## 運作方式

```text
Claude Code ──事件──▶ hook.sh ──寫入──▶ ~/.claude/claude-status/sessions/<id>.json
                                                    │
SwiftBar ──每 5 秒執行──▶ claude-status.5s.sh ──讀取──┘
```

- `hook.sh`：Claude Code 在 session 開始、送出指令、工具呼叫前後、等待授權、回合結束時呼叫它，它把該 session 的狀態寫成一個 JSON 檔
- `swiftbar/claude-status.5s.sh`：SwiftBar 外掛，讀那些 JSON 檔畫出選單。檔名裡的 `5s` 是刷新間隔，改檔名就能調整

全部在本機執行，不連網，hook 不輸出任何內容到對話，所以**不會消耗 token**。

## 已知限制

- **進度沒有百分比**：只有在 Claude 有列任務清單時才會顯示「第幾步 / 共幾步」，否則只顯示「執行中」
- **看不到雲端 session**：只追蹤在這台電腦上執行的 session
- **強制關閉的 session**：收不到結束事件，會先顯示「超過 2 小時沒動靜」，滿一天自動清掉
- **跳轉到對話**：用的是 Claude 桌面 app 內部的連結格式與資料檔，不是公開文件記載的功能，app 改版後可能失效（失效時狀態顯示不受影響）
- **瀏海機型**：選單列圖示太多時可能被瀏海擋住
