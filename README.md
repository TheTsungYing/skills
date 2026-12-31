# Skills

TsungYing 日常開發使用的 agent skills，採用開放的 [Agent Skills](https://agentskills.io) 格式。

> **English summary.** Agent skills in the open [Agent Skills](https://agentskills.io) format. The skill instructions are written in Traditional Chinese; each skill replies in the language of the person using it.
>
> - `dev-report` turns a version, date range, or commit range into a short progress update for non-engineering readers. Read-only; needs git.
> - `dual-review` runs Codex and Claude reviewers on the current git changes in parallel, verifies each finding, and applies the fixes. Manual invocation only; Claude Code only. It modifies files unless `report` is given, and it lets Codex read the repository.
>
> See [安裝](#安裝) for the install commands.

## 收錄的 skill

| Skill | 做什麼 | 觸發方式 | 需要的環境 |
|---|---|---|---|
| [dev-report](./skills/dev-report/SKILL.md) | 把一段開發內容整理成貼在聊天軟體的簡短回報，給主管、PM、客戶等非工程讀者。全程唯讀。 | 自動，或直接要求「整理進度回報」 | git |
| [dual-review](./skills/dual-review/SKILL.md) | Codex 與 Claude 審查代理同時審查目前的改動，主模型逐條查證後裁決並修正。 | 只能手動，指令見下方 | git、bash（Windows 上為 Git Bash）、Claude Code；Codex 那一軌另需 Node.js、已登入的 Codex CLI 與 Claude Code 的 Codex 外掛程式 |

### 使用 dual-review 前請先知道

- **指令名稱依安裝方式而不同**。以 plugin 安裝時是 `/tsungying-skills:dual-review`；把資料夾直接放進 `~/.claude/skills/` 時是 `/dual-review`。下文以後者為例。
- **Codex 會讀取你的 repository**。Codex 是另一家廠商的模型，會以唯讀方式在整個 repository 內執行：它拿到的是審查範圍內的改動（含尚未加入 git 的新檔案），但也可能自行讀取其他檔案，包含被 `.gitignore` 忽略的檔案。唯讀限制的是寫入，不保證它讀不到 repository 以外的檔案。
- **送出前的檢查只看檔名**。啟動 Codex 前會執行 [secret-name-check.sh](./skills/dual-review/scripts/secret-name-check.sh)，依檔名找出整個工作區（含被忽略的檔案）裡的 `.env`、金鑰與憑證類檔案，命中時先詢問。寫在一般程式檔裡的金鑰、相依套件目錄與巢狀 repository 裡的檔案不會被攔到。Repository 內有不能外流的內容時，請加 `no-codex` 只跑 Claude 那一軌。
- **預設會直接修改工作區的檔案**。只想看裁決結果時請加 `report`：`/dual-review report`。
- 不會自行 commit 或 push。

## 測試狀態

這些 skill 只在 Windows 上的 Claude Code 實際使用過，而且是以資料夾直接放進 `~/.claude/skills/` 的方式；下列安裝指令中，Claude Code 的 plugin 安裝已確認可以從 GitHub 安裝成功，但尚未以該方式實際執行過 skill；其餘 agent 的安裝指令皆未經實測。`dual-review` 實際跑過的是分支模式加 `report` 的雙軌流程，以及工作區模式的完整雙軌流程（含裁決後修正與跑測試）；單軌降級，以及檔名檢查命中後的各個選項，只經過審查與腳本層級的測試，尚未在實際使用中逐一走過。SKILL.md 遵循 Agent Skills 格式，其他相容的 agent 可以載入；`dual-review` 依賴 Claude Code 的子代理與背景工作機制，目前不支援其他 agent。

## 安裝

以 plugin 安裝可以用指令更新；`npx skills` 會把可編輯的檔案複製到專案中，更新時需重新執行。每個 agent 請擇一使用，兩種都安裝會讓每個 skill 出現兩次。

### Claude Code

```
/plugin marketplace add TheTsungYing/skills
/plugin install tsungying-skills@tsungying
```

第三方 marketplace 預設不會自動更新。更新方式擇一：

- 手動更新：在終端機執行 `claude plugin update tsungying-skills@tsungying`。
- 開啟自動更新：執行 `/plugin`，到 Marketplaces 分頁選取 `tsungying`，開啟 auto-update。

只有在 `plugin.json` 的 `version` 變動時，已安裝的使用者才會收到新版。

### Codex

```bash
codex plugin marketplace add TheTsungYing/skills
codex plugin add tsungying-skills@tsungying
```

### GitHub Copilot CLI

```bash
copilot plugin marketplace add TheTsungYing/skills
copilot plugin install tsungying-skills@tsungying
```

### Gemini CLI

```bash
gemini skills install https://github.com/TheTsungYing/skills.git --path skills
```

### 其他 agent，或需要可編輯的檔案

```bash
npx skills add TheTsungYing/skills
```

## 專案結構

```
.
├── .claude-plugin/
│   ├── plugin.json         # Plugin 資訊與版本
│   └── marketplace.json    # 讓本專案可直接作為 marketplace 安裝
├── .github/
│   └── workflows/
│       └── test.yml        # 在 Linux、macOS、Windows 執行腳本測試，並以 shellcheck 檢查腳本
├── skills/
│   └── <skill-name>/
│       ├── SKILL.md        # 必要
│       ├── scripts/        # 選用：可執行的腳本
│       ├── references/     # 選用：需要時才載入的詳細文件
│       └── assets/         # 選用：範本與靜態檔案
├── LICENSE
└── README.md
```

`skills/` 底下的每個資料夾都會被發佈，尚未完成或含內部資訊的 skill 請勿放入。

## 測試

Skill 內附的腳本有各自的測試，修改腳本後請執行：

```bash
bash skills/dual-review/scripts/secret-name-check.test.sh
```

需要 bash、git、awk 與 `realpath`；Windows 上請在 Git Bash 執行。SKILL.md 本身沒有自動化測試。

推送到 `main` 或開啟 pull request 時，GitHub Actions 會在 Linux、macOS、Windows 執行同一份測試，並以 shellcheck 檢查 `skills/*/scripts/` 底下的腳本。

## 新增 skill

1. 建立 `skills/<skill-name>/SKILL.md`，資料夾名稱使用小寫英數字與連字號。
2. 在檔案開頭填寫 frontmatter，`name` 必須與資料夾名稱相同：

   ```markdown
   ---
   name: skill-name
   description: 這個 skill 做什麼，以及什麼情況下該使用它。
   ---
   ```

3. 在上方「收錄的 skill」表格新增一列。
4. 調高 `.claude-plugin/plugin.json` 的 `version`，已安裝的使用者依此欄位取得更新。

### 通用性檢查

發佈前請逐項確認：

- 不含絕對路徑（例如 `C:\Users\...`、`/home/...`）；skill 內的檔案以相對於 skill 資料夾的路徑引用。
- 不含客戶名稱、內部網址、帳號、金鑰等內部資訊。
- 以行為描述步驟（例如「詢問使用者」），不寫死單一 agent 才有的工具名稱。若某步驟僅特定 agent 支援，請註明並提供替代做法。
- `disable-model-invocation`、`allowed-tools`、`argument-hint` 等 frontmatter 欄位並非所有 agent 都支援，skill 不可依賴它們才能正確運作。
- `scripts/` 內的腳本註明所需的執行環境與相依套件，並可在 Windows、macOS、Linux 執行，或明確標示支援的平台。
- 相依的其他 skill、CLI 或 MCP 伺服器已在 `SKILL.md` 中列出。

## 授權

[MIT](./LICENSE)
