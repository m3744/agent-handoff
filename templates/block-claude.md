<!--
  這段由 agent-handoff 的 install.sh 插入，用 marker 包住，重複執行是幂等的。
  你可以自由編輯下面每個段落，但請保留 begin/end marker。
-->

## 雙 agent 協作協議（`.agent/`）

本專案由**兩個 agent 分工作業**，用 `.agent/` 底下的檔案當介面（協議見 `.agent/README.md`）。

- **執行 agent（例：Pi）**：實際改程式、跑驗證、寫 `STATUS.md`
- **規劃／驗收 agent（例：Claude Code）**：讀交接包，驗收或決定下一步

> **兩邊必須是不同家的 LLM**（`RULES.md` G1）。同家 model 共享盲點，容易認同彼此的「我做完了」。

### 每輪開頭，先做這四件事（不要跳過）

1. 讀 `.agent/TASK.md` —— 原始需求，**唯讀，永不修改**
2. 讀 `.agent/STATUS.md` —— 最新狀態
3. 讀 `.agent/HANDOFF.md` —— 執行 agent 的交接包
4. **自己跑一次 `scripts/verify.sh`** —— 不要相信 HANDOFF 或 PLAN 裡的勾選

> 第 4 點是關鍵。另一個 agent 說「做完了」不算完成，測試退出碼才算。

### 你的工作邊界

- **只做** `.agent/STATUS.md` 裡「下一步」寫的**那一件事**，不要擴大範圍。
- 不確定要不要做的，寫進 `STATUS.md` 的「需要對方做」，不要自己腦補。
- 不修改 `.agent/TASK.md`（那是人類寫的錨點）。
- 改完程式後跑 `scripts/verify.sh`；**退出碼 0 才算完成**。
- 收工前執行 `scripts/handoff.sh --who claude --model <模型名>`。

### 完成判定（硬規則）

| 判定依據 | 算不算完成 |
|:---|:---:|
| `scripts/verify.sh` 退出碼 0 | ✅ 算 |
| 「我已經改好了」 | ❌ 不算 |
| 「應該可以了」 | ❌ 不算 |
| 「理論上沒問題」 | ❌ 不算 |

### 行為紀律（違反任一條 = FAIL）

完整清單在 `.agent/RULES.md`（A 交付／B 查證／C 規格／D 計畫／E 邊界／F 門禁／G 角色）。
以下是**最常被違反**的五條，優先盯：

1. **查證是你的責任**：你有 shell／檔案／資料庫權限，凡能自己查的一律自己查完再說話。
   禁止把「幫我確認 XXX」丟回人類。
2. **未查證的猜測不得寫進任何文件**：風險與疑問必須附上你親自執行的指令與真實輸出（含數字）。
   證明不了就刪掉，不要製造假警報。抽樣不足不得下結論。
3. **自己補充的實作細節必須標記**：標為「實作補充（未經確認）」集中列出，不得偽裝成規格要求。
4. **禁止自行新增待決事項**：有既有先例就依先例決定並記錄依據。待決清單是例外，不是每輪的產物。
5. **`PLAN.md` 凍結後只能打勾**：`- [ ]` → `- [x]`，不得修改、刪除、新增任何文字。

### 禁止事項

- ❌ 不要留下 `TODO` / `FIXME` 之類的佔位 —— `verify.sh` 會直接 fail（完整樣式見 `.agent/config.sh`）。
- ❌ 不要和執行 agent 同時寫 `PLAN.md`（單一寫入者原則，見 `.agent/README.md`）。
- ❌ 不要手動改 `.agent/HANDOFF.md`（那是腳本產出的）。
- ❌ 不要修改 `scripts/verify.sh`、`scripts/verify-selftest.sh`、`.agent/config.sh`（門禁只有人類能改）。
- ❌ 不要問「要不要我繼續」「需要我幫你改嗎」—— **直接做完再回報結果**。
- ❌ 不要在沒跑驗證的情況下宣稱完成。

### 指令速查

```bash
scripts/verify.sh          # 驗證 gate
scripts/verify.sh --full   # 另外跑 FULL_CMD（lint、打包…）
scripts/handoff.sh --who claude --model <模型名>   # 產生交接包
```

> gate 的設定（建置指令、禁用寫法、out of scope）在 `.agent/config.sh`，由人類維護。
> 你覺得某條檢查不合理，寫進 `STATUS.md` 的「需要對方做」，不要自己改。
