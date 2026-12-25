# `.agent/` —— 雙 agent 協作協議

這個目錄是**執行 agent**（例：Pi）與**規劃／驗收 agent**（例：Claude Code）之間的介面。
兩邊必須是**不同家的 LLM**（`RULES.md` G1）。
狀態放在磁碟，不放對話裡 —— 這樣任一邊 context 爆掉或重開，工作都不會掉。
人類不在對話裡糾正 agent，而是校正這裡的檔案。

## 為什麼要這樣做

| 問題 | 這個協議怎麼解 |
|:---|:---|
| Context rot（對話越長越笨） | 計畫與狀態落地成檔案，每輪重新讀取 |
| 假完成（宣稱做完其實沒做） | 完成只認 `scripts/verify.sh` 的退出碼 |
| 目標漂移（做著做著偏掉） | `TASK.md` 是人類寫的錨點，agent 只能讀 |
| 兩邊互踩（同時改同一個檔） | 單一寫入者原則 |
| 交接語焉不詳 | `HANDOFF.md` 由腳本自動產生，格式固定 |

## 檔案角色

| 檔案 | 誰寫 | 說明 |
|:---|:---|:---|
| `RULES.md` | 框架（`install.sh`） | **Agent 行為紀律（共同規則）**。違反任一條 = FAIL。可直接當 prompt 貼給 agent |
| `TASK.md` | **只有人類** | 原始需求。agent 唯讀，永不修改 |
| `PLAN.md` | 單一寫入者（預設執行 agent） | 步驟清單、勾選、**可數的驗收條件** |
| `STATUS.md` | 執行者 | 每輪**整檔覆寫**，保持 20 行內 |
| `HANDOFF.md` | `scripts/handoff.sh` 自動產生 | 給另一邊的最小交接包。**不要手改** |
| `config.sh` | **只有人類** | gate 設定：建置／測試指令、禁用寫法、out of scope。人類校正 gate 就是改這裡 |
| `EVIDENCE/` | `scripts/verify.sh` 自動產生 | 驗證日誌，只增不改 |
| `.rev` | 腳本 | 交接版本計數器 |

## 單一寫入者原則

**同一個檔案，同一時間只能有一個寫入者。** 這條破了就一定會互相覆蓋。

| 檔案 | 執行 agent | 規劃 agent |
|:---|:---:|:---:|
| `TASK.md` | 唯讀 | 唯讀 |
| `PLAN.md` | 可寫 | 只能改勾選 |
| `STATUS.md` | 可寫 | 可寫 |
| `HANDOFF.md` | 腳本產生 | 腳本產生 |

> 兩個 agent 都可以寫 `STATUS.md`，實務上沒問題 —— 因為它是**整檔覆寫**，
> 而且輪流工作（不是同時）。真正的衝突來源是 `PLAN.md` 的追加式編輯。

## 每輪迴圈

```
讀 TASK.md + STATUS.md + HANDOFF.md
        ↓
只做 STATUS.md 裡「下一步」的那一件事（不要擴大範圍）
        ↓
scripts/verify.sh        ← 退出碼 0 才叫完成
        ↓
更新 STATUS.md、勾 PLAN.md
        ↓
scripts/handoff.sh       ← 產生交接包給另一邊
```

## 關鍵規則（硬規則）

> 完整清單在 **`RULES.md`**（A 交付／B 查證／C 規格／D 計畫／E 邊界／F 門禁／G 角色，共七類）。
> 下面是這個協議本身的五條，違反任一條 = FAIL。

1. **完成只認 `scripts/verify.sh` 退出碼 0**。口頭宣告、PLAN 打勾都不算。
2. **不留佔位**：`TODO` / `FIXME` 之類會被 verify.sh 抓出來 fail（樣式見 `config.sh`）。
3. **不修改 `TASK.md`**。要改需求，人類自己改。
4. **不要問「要不要我繼續」** —— 直接做完再回報。
5. `HANDOFF.md` **保持短**（自動限制行數）。它一旦膨脹，就會變成新的 context rot 來源。

### 最常被違反的三條（請優先盯）

- **B1 查證是 agent 的責任** —— 不要把「幫我確認 XXX」丟回人類。
- **B2/B3 未查證的猜測不得寫進文件** —— 風險要附親自執行的指令與真實數字；證明不了就刪掉。
- **C3 自行補充的必須標為「實作補充（未經確認）」** —— 不得偽裝成規格要求。

## 指令速查

```bash
scripts/verify.sh                          # 驗證 gate
scripts/verify.sh --full                   # 另外跑 FULL_CMD（lint、打包…）
scripts/verify-selftest.sh                 # 證明 gate 真的會擋（人類改完 config.sh 後跑）
scripts/handoff.sh --who pi --model <模型名>  # 產生 HANDOFF.md 並遞增 rev
```

## 建議：`git init`

如果這個專案不是 git repo，`handoff.sh` 只能用「最近 6 小時修改的檔案」代替 diff。
`git init` 之後，交接包會自動帶上 `git status` 與 `git diff --stat` 的真實證據，
回溯與稽核會準確非常多：

```bash
git init && git add -A && git commit -m "chore: initial snapshot"
```
