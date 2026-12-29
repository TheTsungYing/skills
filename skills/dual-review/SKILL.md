---
name: dual-review
description: 雙軌 code review：Codex 與 Claude 審查代理同時審查目前的 git 改動，全部回來後由主模型逐條查證、合併裁決，並依裁決修正。會把改動內容送給 Codex，且預設會修改檔案。只在使用者輸入 /dual-review 時執行。
argument-hint: "[report] [no-codex|no-claude] [base <ref>] [agents <n>] [焦點說明…]"
disable-model-invocation: true
compatibility: 需要 git 與 Claude Code（子代理、背景工作）。Codex 那一軌需要 Claude Code 的 Codex 外掛程式且已登入；沒有時只跑 Claude 那一軌。未在其他 agent 上測試。
---

# 雙軌 code review

只在使用者明確要求時執行（輸入 `/dual-review`，或直接點名要跑這個流程）；**不要**在其他時機自行啟動。

這個流程會做兩件有後果的事，啟動訊息裡都要讓使用者知道：

- 把審查範圍內的改動（含尚未加入 git 的新檔案）送給 Codex，也就是另一家廠商的模型。
- 裁決後預設直接修改工作區的檔案；使用者給了 `report` 才只回報、不動檔案。

用使用者的語言回報。

## 1. 解析參數（順序不拘、可省略）

參數來自使用者在請求中接在指令後面的文字。

| 參數 | 意思 | 預設 |
|---|---|---|
| `report`（或「只看」「不要改」） | 只回報裁決結果，不動檔案 | 裁決後直接修 |
| `no-codex` | 不跑 Codex | 跑 |
| `no-claude`（舊名 `no-opus` 同義） | 不派 Claude 審查代理 | 派 |
| `base <ref>` | 審查 `<ref>...HEAD` 的分支差異 | 工作區改動（staged＋unstaged＋untracked） |
| `agents <n>` | 指定 Claude 審查代理數 | 依改動量自動決定（見第 4 步） |
| 其餘文字 | 審查焦點（例如「特別看權限」），同時交給兩軌 | 無 |

看不懂的參數就當成焦點文字，不要停下來問。`no-codex` 與 `no-claude` 同時出現時，回報「兩軌都被關閉，沒有可執行的審查」並結束。

## 2. 估算範圍

- 不在 git repository 內：回報後結束。
- 工作區：
  - `git status --short --untracked-files=all`
  - `git diff --shortstat --cached`、`git diff --shortstat`
  - `git ls-files --others --exclude-standard` 列出 untracked 檔，並計算這些檔案的總行數。`git diff` 不含 untracked，改動量要把這個數字加進去。
- 分支：先用 `git rev-parse --verify <ref>` 確認 `<ref>` 存在，不存在就回報後結束；存在則 `git diff --shortstat <ref>...HEAD`。分支範圍不含 untracked。
- 沒有任何改動就回報「沒有可審查的改動」並結束。
- 改動超過約 3000 行時，先告訴使用者審查品質會下降，建議用 `base <ref>` 或焦點文字縮小範圍；使用者堅持就照跑。

## 3. 送出前檢查（會跑 Codex 時才做）

檢查審查範圍內的檔案路徑（工作區範圍要包含 untracked 檔），看有沒有疑似機密的檔名：

- `.env`、`.env.*`
- `*.pem`、`*.key`、`*.p12`、`*.pfx`、`*.jks`、`*.kdbx`、`id_rsa*`、`id_ed25519*`
- 檔名含 `secret`、`credential`、`token`、`password`

沒有命中就直接往下。有命中就停下來，列出命中的檔案，請使用者選一個：

1. 這次只跑 Claude 那一軌（內容不會送給 Codex）。
2. 使用者自己先把檔案移開或加入 `.gitignore`，再重新執行。
3. 照原樣送出。

這是依檔名做的防呆，不檢查檔案內容；寫在一般程式檔裡的金鑰不會被攔到。

## 4. 同時啟動（放在同一則訊息）

**Codex**（沒給 `no-codex`，且第 3 步沒有改成單軌時）：用背景 shell 工作執行。

- 外掛程式路徑：在 `~/.claude/plugins/cache/openai-codex/codex/*/scripts/codex-companion.mjs` 找，取版本最新的。找不到就改成單軌（見第 5 步），不要停下來問。
- 沒給焦點：`node "<路徑>" review --background [--base <ref>]`
- 有焦點：`node "<路徑>" adversarial-review --background [--base <ref>] <焦點文字>`（`review` 不收焦點文字）
- 不指定模型與推理深度，沿用使用者 `~/.codex/config.toml` 的設定。

**Claude 審查代理**（沒給 `no-claude` 時）：用子代理、背景執行，模型用可用的最強模型。

- 數量：改動（含 untracked 行數）≤ 約 300 行或 ≤ 6 個檔 → 1 個；更大就依**關注面**切 2～3 個，例如「核心邏輯與資料正確性」對「測試、介面與文件一致性」。不要按檔案硬切。
- 每個代理的提示要自含，照 [references/reviewer-prompt.md](references/reviewer-prompt.md) 的範本填寫。

啟動後告訴使用者：開了哪幾軌、各自看什麼、內容是否送給 Codex、裁決後會不會直接改檔。然後結束這一輪，等背景工作的完成通知。

## 5. 全部回來後：合併裁決

- Codex 的結果用 `node "<路徑>" result <job>` 取得，或讀背景工作的輸出檔。
- **有啟動的每一軌都結束了才裁決**，不要先處理其中一份。
- **單軌降級**：某一軌沒有啟動（沒裝外掛程式、第 3 步選了單軌）、執行失敗或回報是空的，就用剩下那一軌的結果裁決，並在報告第一行寫明「本次只有單軌：<哪一軌>，原因：<原因>」。兩軌都失敗就回報失敗原因並結束，不動任何檔案。
- 相同問題去重；每條**自己讀程式碼確認**，不照單全收。
- 分三類，每條都要有理由或修法：
  - **要修**：真的 bug、違反專案明文規則、測試其實沒驗到東西。
  - **划算的建議**：改動小、風險低、值得順手做。
  - **不修**：過度工程、純推測、與產品決策衝突。每條附一句理由。
- 裁決表格式見 [references/verdict-format.md](references/verdict-format.md)。
- 有 `report` 參數：輸出裁決表就結束，不動檔案。

## 6. 修正（沒給 `report` 時）

- 修「要修」和「划算的建議」。
- 中低複雜度的修正可以派子代理實作。同時派多個時，每個代理負責的檔案不可重疊，並把改動邊界、專案指引檔中要先讀的段落寫進提示。
- 修完跑相關測試。測試指令從專案的指引檔找（`AGENTS.md`、`CLAUDE.md`、`CONTRIBUTING.md`、`README`，依序找到為止），只跑與改動相關的部分。找不到測試指令就不要猜，在回報裡寫明「沒有跑測試，原因：找不到測試指令」。
- 沒經使用者核准不 commit、不 push。
- 最後回報：裁決表（每條的處理結果）、改了什麼、測試結果、還需要使用者決定的事。
