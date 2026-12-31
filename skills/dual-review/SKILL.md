---
name: dual-review
description: 雙軌 code review：Codex 與 Claude 審查代理同時審查目前的 git 改動，全部回來後由主模型逐條查證、合併裁決，並依裁決修正。Codex 會以唯讀方式讀取這個 repository，且預設會修改檔案。只在使用者明確要求時執行（/dual-review；以 plugin 安裝時為 /tsungying-skills:dual-review）。
argument-hint: "[report] [no-codex|no-claude] [base <ref>] [agents <n>] [焦點說明…]"
disable-model-invocation: true
compatibility: 需要 git、bash（Windows 上為 Git Bash）與 Claude Code（子代理、背景工作）。Codex 那一軌另需 Node.js、已登入的 Codex CLI 與 Claude Code 的 Codex 外掛程式；缺任何一項就只跑 Claude 那一軌。不支援其他 agent。
---

# 雙軌 code review

只在使用者明確要求時執行（輸入 `/dual-review` 或 `/tsungying-skills:dual-review`，或直接點名要跑這個流程）；**不要**在其他時機自行啟動。

這個流程會做兩件有後果的事，都要寫在啟動訊息的開頭（見第 5 步）：

- Codex 是另一家廠商的模型，會以唯讀方式執行，工作目錄是這個 repository。它拿到的是審查範圍內的改動，但也可能自行讀取其他檔案，包含被 `.gitignore` 忽略的檔案。唯讀限制的是寫入，不保證它讀不到 repository 以外的檔案。
- 裁決後預設直接修改工作區的檔案；使用者給了 `report` 才只回報、不動檔案。

用使用者的語言回報。

**執行指令的規則**

- 一律用 POSIX shell（bash；Windows 上是 Git Bash）執行，不要用 PowerShell 或 cmd。本文件的引號寫法與指令都以 bash 為準。
- 先用 `git rev-parse --show-toplevel` 取得 repository 根目錄的絕對路徑，下文寫作 `<root>`。不在 git repository 內就回報後結束。
- 不要依賴 `cd`：工作目錄不一定會保留到下一個指令。每個 git 指令都寫成 `git -C '<root>' …`。在子目錄直接執行時，部分 git 指令只會列出該目錄底下的檔案，範圍會算錯。
- 來自使用者的文字（`<ref>`、焦點文字）放進指令時一律用單引號包住，不可讓 shell 展開。

## 1. 解析參數（順序不拘、可省略）

參數來自使用者在請求中接在指令後面的文字。

| 參數 | 意思 | 預設 |
|---|---|---|
| `report` | 只回報裁決結果，不動檔案 | 裁決後直接修 |
| `no-codex` | 不跑 Codex | 跑 |
| `no-claude`（舊名 `no-opus` 同義） | 不派 Claude 審查代理 | 派 |
| `base <ref>` | 審查 `<ref>...HEAD` 的分支差異 | 工作區改動（staged＋unstaged＋untracked） |
| `agents <n>` | 指定 Claude 審查代理數，只接受 1～3，超出就取最接近的值 | 依改動量自動決定（見第 5 步） |
| 其餘文字 | 審查焦點（例如「特別看權限」），同時交給兩軌 | 無 |

- 「只看」「不要改」單獨出現，或整句的意思是不要動檔案（例如「不要改檔案」「只看不改」「先不要修」）時，等同 `report`。
- 「只看」後面接的是審查對象（例如「只看權限相關的部分」）時是焦點文字，不是 `report`。
- 「不要改」後面接的是特定檔案或範圍（例如「不要改測試檔」）時是對修正的限制：照常審查，第 7 步不修改使用者點名的部分，相關項目在裁決表標「未修：使用者指定不動」。
- 分不出是哪一種時先問使用者一次，不要自行當成焦點文字。
- 其餘看不懂的文字當成焦點文字，不要停下來問。**例外**：以 `no-` 開頭但不是 `no-codex`、`no-claude`、`no-opus` 的詞，或與 `report` 只差一兩個字母的詞（例如 `no-codx`、`reprot`），先問使用者是不是打錯了，得到回答再繼續；多個可疑的詞合併成一個問題。這幾個參數關係到內容會不會送出、檔案會不會被改，猜錯的代價高。
- `base` 後面沒有接 ref，或 `agents` 後面不是數字時，回報正確用法並結束。
- `no-codex` 與 `no-claude` 同時出現時，回報「兩軌都被關閉，沒有可執行的審查」並結束。

## 2. 估算範圍

- 工作區（沒給 `base`）：
  - `git -C '<root>' status --short --untracked-files=all`
  - `git -C '<root>' diff --shortstat --cached`、`git -C '<root>' diff --shortstat`
  - `git -C '<root>' ls-files --others --exclude-standard` 列出 untracked 檔，並計算這些檔案的總行數。`git diff` 不含 untracked，改動行數要把這個數字加進去。
- 分支（給了 `base <ref>`）：
  - `<ref>` 以 `-` 開頭，或含有英數字與 `. _ / - @ ~ ^` 以外的字元，就回報「不是有效的 ref」並結束。這一步要在把 `<ref>` 放進任何指令之前做。
  - 用 `git -C '<root>' rev-parse --verify '<ref>^{commit}'` 確認存在，不存在就回報後結束。
  - `git -C '<root>' diff --shortstat '<ref>...HEAD'`。
  - 另外執行 `git -C '<root>' status --porcelain --untracked-files=all`，記下工作區是否有未 commit 的改動，第 5 步會用到。
- 沒有任何改動就回報「沒有可審查的改動」並結束。
- 改動超過約 3000 行時，先告訴使用者審查品質會下降，建議用 `base <ref>` 或焦點文字縮小範圍；使用者堅持就照跑。

## 3. 確認 Codex 這一軌能不能跑

給了 `no-codex` 就略過這一步與第 4 步。

- 外掛程式：在使用者家目錄的 `.claude/plugins/cache/openai-codex/codex/*/scripts/codex-companion.mjs` 找，依版號數值取最新的（例如 `ls -d "$HOME"/.claude/plugins/cache/openai-codex/codex/*/ | sort -V | tail -1`；`1.0.10` 比 `1.0.9` 新）。之後一律使用展開後的絕對路徑，下文寫作 `<companion>`。
- 指令：`command -v node` 與 `command -v codex` 都要找得到。

任一項找不到就把這次記為「單軌：Claude，原因：<缺什麼>」，略過第 4 步，不要停下來問。這時若使用者同時給了 `no-claude`，回報「沒有可執行的審查」並結束。

## 4. 送出前檢查（Codex 這一軌會跑時才做）

目的是在啟動 Codex 之前，找出看起來像機密的檔案。執行本 skill 資料夾裡的腳本，只讀它的輸出，不要自己列出整個 repository 的檔案來比對：

```
bash '<本 skill 資料夾>/scripts/secret-name-check.sh' '<root>'
```

腳本檢查 Codex 在工作區讀得到的所有檔案：已追蹤的、untracked 的、被 `.gitignore` 忽略的，所以審查範圍內的檔案與未 commit 的改動都包含在內。它只看檔名與路徑，不開啟任何檔案。命中的規則：

- `.env`、`.env.<任意>`、`.envrc`、`*.env`（`.env.example`、`.env.sample`、`.env.template`、`.env.dist` 不算）
- `*.pem`、`*.key`、`*.p12`、`*.pfx`、`*.jks`、`*.keystore`、`*.kdbx`、`*.tfvars`、`*.tfstate`
- `id_rsa*`、`id_ed25519*`、`id_ecdsa*`、`id_dsa*`、`.npmrc`、`.netrc`、`.pypirc`、`service-account*.json`
- 設定或資料類的檔案（`json`、`yaml`、`yml`、`toml`、`ini`、`cfg`、`conf`、`properties`、`xml`、`txt` 或沒有副檔名），主檔名用 `.`、`-`、`_` 切開後，第一段或最後一段剛好是 `secret(s)`、`credential(s)`、`token(s)`、`password(s)`。`tokenizer.py`、`password_reset.html` 不算。
- untracked 的 symbolic link，以及實際位置在 repository 之外的 untracked 目錄（例如 Windows 的 junction）。外掛程式會讀取連結指向的內容。腳本無法解析某個 untracked 目錄的實際位置時，也會把它列為命中。

讀輸出的方式：

- 每個命中是一行 `HIT<TAB>原因<TAB>路徑`，最後一行是 `CHECKED=<檢查的檔案數> HITS=<命中數> SHOWN=<列出數>`。
- 出現 `ERROR=`，或沒有 `CHECKED=` 那一行（腳本沒跑完、輸出被截斷）：檢查沒有完成，不可當成沒有命中。告訴使用者原因，並把這次改成單軌 Claude；使用者給了 `no-claude` 時回報後結束。
- `HITS=0`：直接往下。
- 有命中：停下來，列出命中的檔案與原因（`SHOWN` 小於 `HITS` 時說明還有幾個沒列出），請使用者選一個。

給使用者的選項（用名稱指稱，不要用編號，因為選項不一定都會出現）：

- **只跑 Claude**：這次不啟動 Codex。使用者給了 `no-claude` 時不要列這個選項。
- **我先處理再重跑**：依檔案的狀態說明做法。
  - untracked 或被忽略的檔案：移到 repository 之外。只加入 `.gitignore` 沒有用。移走之後外掛程式不會直接送出它，但不保證 Codex 讀不到 repository 以外的位置。
  - 已追蹤的檔案（不論有沒有改動、在不在審查範圍內）：內容已經在 git 歷史裡，移走檔案只會產生一筆含完整內容的刪除 diff，重跑也會再次命中。這種情況只能選「只跑 Claude」或「照原樣送出」。若機密只在未 commit 的改動裡，可以先 stash 或還原該檔的改動，再選「照原樣送出」。
- **照原樣送出**。

這項檢查的限制，命中時要一併告訴使用者：

- 只看檔名，不檢查內容；寫在一般程式檔裡的金鑰不會被攔到。
- 不含 `node_modules/`、`vendor/`、`.venv/`、`venv/`、`dist/`、`build/`、`target/` 底下的檔案，也不含巢狀 git repository 與 submodule 裡的檔案。
- `design-tokens.json` 這類名稱會被誤判，由使用者決定即可。

## 5. 啟動

同一則訊息裡，先用一段話告訴使用者下列事項，再啟動各軌。這是告知，不是確認步驟：訊息送出時 Codex 就會啟動，要事先攔下只能靠 `no-codex` 與第 4 步。

- 開了哪幾軌、各自看什麼。
- Codex 會以唯讀方式讀取這個 repository（這一軌有跑時）。分支模式且工作區有未 commit 的改動時，補一句「Codex 可能把未 commit 的改動也納入審查」。
- 裁決後會直接修改檔案，或因為 `report` 只回報。

**Codex**：用背景 shell 工作執行，每個指令都帶 `--cwd '<root>'`。

- 工作區、沒有焦點：`node '<companion>' review --background --cwd '<root>' --scope working-tree`
- 分支、沒有焦點：`node '<companion>' review --background --cwd '<root>' --base '<ref>'`
- 有焦點：把上面的 `review` 換成 `adversarial-review`，並在最後加上 `-- '<焦點文字>'`（`review` 不收焦點文字）。
- 焦點文字必須是**單一個引數**：整段用單引號包住，內部的單引號寫成 `'\''`。`--` 一定要加，否則焦點文字裡以 `-` 開頭的詞會被當成選項，可能改掉審查範圍。
- 不指定模型與推理深度，沿用使用者 Codex 設定檔的設定。

**Claude 審查代理**（沒給 `no-claude` 時）：用子代理、背景執行，模型用可用的最強模型。

- 數量依改動行數（含 untracked）：約 300 行以內 1 個；約 300～1500 行 2 個；更多 3 個。使用者給了 `agents <n>` 就照使用者的。
- 2 個以上時依**關注面**切分，例如「核心邏輯與資料正確性」對「測試、介面與文件一致性」。不要按檔案硬切。
- 每個代理的提示要自含，照 [references/reviewer-prompt.md](references/reviewer-prompt.md) 的範本填寫。

啟動後結束這一輪，等背景工作的完成通知。

## 6. 全部回來後：合併裁決

- Codex 的審查結果會印在背景工作的輸出裡，直接讀那份輸出。讀不到時再用 `node '<companion>' result --cwd '<root>'` 取得最近一筆已結束工作的結果，並確認它是這次的審查（審查對象與這次的範圍相符）；對不上就把 Codex 那一軌視為失敗。
- **有啟動的每一軌、每個審查代理都結束了才裁決**，不要先處理其中一份。還有沒回來的時候，告訴使用者哪一個還在跑，並說明可以回一句「不等了」直接用現有結果裁決。
- 使用者說不等了：先停止還在跑的背景工作（Codex 那一軌另外執行 `node '<companion>' cancel --cwd '<root>'`），再用現有結果裁決。之後才到的結果不要自動處理，只告訴使用者結果到了，問要不要補進裁決。
- **單軌降級**：某一軌沒有啟動（第 3 步缺少必要項目、第 4 步改成單軌）、執行失敗、回報是空的，或使用者說不等了，就用剩下那一軌的結果裁決，並在報告第一行寫明「本次只有單軌：<哪一軌>，原因：<原因>」。兩軌都沒有結果就回報原因並結束，不動任何檔案。
- Claude 那一軌派了多個代理而其中有失敗或回報是空的：照常裁決，並在報告開頭寫明「<關注面> 沒有被審到」。
- 相同問題去重；每條**自己讀程式碼確認**，不照單全收。
- 分三類，每條都要有理由或修法：
  - **要修**：真的 bug、違反專案明文規則、測試其實沒驗到東西。
  - **划算的建議**：改動小、風險低、值得順手做。
  - **不修**：過度工程、純推測、與產品決策衝突。每條附一句理由。
- 裁決表格式見 [references/verdict-format.md](references/verdict-format.md)。
- 有 `report` 參數：輸出裁決表就結束這一輪，不動檔案。使用者之後回覆要修哪幾條（例如「照建議修」「修 1、3」）時，直接進第 7 步，只修指定的項目，不重新審查、不再送給 Codex。

## 7. 修正（沒給 `report`，或使用者看過裁決表後指定要修時）

- 修「要修」和「划算的建議」；使用者指定了編號就只修那幾條，使用者點名不要動的檔案或範圍不修。
- 中低複雜度的修正可以派子代理實作。同時派多個時，每個代理負責的檔案不可重疊，並把改動邊界、專案指引檔中要先讀的段落寫進提示。
- 修完跑相關測試。測試指令從專案的指引檔找（`AGENTS.md`、`CLAUDE.md`、`CONTRIBUTING.md`、`README`，依序找到為止），只跑與改動相關的部分。找不到測試指令就不要猜，在回報裡寫明「沒有跑測試，原因：找不到測試指令」。
- 沒經使用者核准不 commit、不 push。
- 最後回報：裁決表（每條的處理結果）、改了什麼、測試結果、還需要使用者決定的事。
