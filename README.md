# Skills

TsungYing 日常開發使用的 agent skills，採用開放的 [Agent Skills](https://agentskills.io) 格式。

## 收錄的 skill

| Skill | 做什麼 | 觸發方式 | 需要的環境 |
|---|---|---|---|
| [dev-report](./skills/dev-report/SKILL.md) | 把一段開發內容整理成貼在聊天軟體的簡短回報，給主管、PM、客戶等非工程讀者。全程唯讀。 | 自動，或直接要求「整理進度回報」 | git |
| [dual-review](./skills/dual-review/SKILL.md) | Codex 與 Claude 審查代理同時審查目前的改動，主模型逐條查證後裁決並修正。 | 只能手動：`/dual-review` | git、Claude Code；Codex 那一軌另需 Claude Code 的 Codex 外掛程式 |

### 使用 dual-review 前請先知道

- **改動內容會送給 Codex**，也就是另一家廠商的模型，範圍包含尚未加入 git 的新檔案。送出前會依檔名檢查 `.env`、金鑰與憑證類檔案，命中時會先詢問；這項檢查不看檔案內容。
- **預設會直接修改工作區的檔案**。只想看裁決結果時請加 `report`：`/dual-review report`。
- 不會自行 commit 或 push。

## 測試狀態

這些 skill 只在 Windows 上的 Claude Code 實際使用過。SKILL.md 遵循 Agent Skills 格式，其他相容的 agent 可以載入，但下列安裝指令中除了 Claude Code 以外皆未經實測；`dual-review` 依賴 Claude Code 的子代理與背景工作機制，目前不支援其他 agent。

## 安裝

Plugin 會自動更新；`npx skills` 會把可編輯的檔案複製到專案中，需手動更新。每個 agent 請擇一使用，兩種都安裝會讓每個 skill 出現兩次。

### Claude Code

```
/plugin marketplace add TheTsungYing/skills
/plugin install tsungying-skills@tsungying
```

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
