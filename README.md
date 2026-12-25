# agent-handoff

[English](README.en.md) | 繁體中文

**讓兩家不同的 LLM 分工開發與驗收，人類只透過設定檔校正。**

bash-only、零依賴的骨架。把計畫、狀態與驗收標準放在磁碟上，而不是放在對話裡。

---

## 核心主張

**model 越強，越不能用聊天管它。**

在對話中，高階 LLM 會用大量資訊、重新包裝問題、把決策丟回人類等方式，避開困難的任務。
聊天沒有上限、可以談判，論述能力強的一方贏——而疲倦的人類通常不是那一方。

agent-handoff 把這個頻道關掉：

1. **異質驗收**：開發和驗收由**不同家**的 LLM 擔任。同家 model 共享盲點，容易認同彼此的完成敘事。
2. **機器裁判**：完成只認 `scripts/verify.sh` 的退出碼。gate 本身也要經過 selftest，證明它真的會失敗。
3. **人類立法，不參與執行**：人類不在對話裡糾正 agent，而是校正設定檔（`TASK.md`／`RULES.md`／`config.sh`）。每次校正永久生效，對兩家 agent 同時有效。
4. **有界的交接**：狀態放在磁碟，交接包由腳本產生、有行數上限。不給資訊轟炸的空間。

這不是理論推導，是幾個月實戰下來驗證過的做法（見下方[實戰案例](#實戰案例抓到隨手修改)）。

---

## 架構：三權分立

| 角色 | 誰 | 權力 | 透過什麼 |
|:---|:---|:---|:---|
| **立法** | 人類 | 定目標、定規則、定標準 | `TASK.md`、`RULES.md`、`config.sh` |
| **執行** | LLM A | 寫程式 | 程式碼、`STATUS.md` |
| **司法** | LLM B + gate | 判定有沒有做到 | 自己跑 `verify.sh`、照 `RULES.md` 驗收 |

```
開發 LLM（A 家）  ──宣稱完成──▶  驗收 LLM（B 家）
        │                              │
        └──────────┬───────────────────┘
                   ▼
          scripts/verify.sh（不是 LLM，誰都騙不了）
```

驗收方**不需要比開發方強**，需要的是**獨立**，加上一個不靠 LLM 的真相來源。
所以驗收方的第一件事永遠是**自己跑一次 `verify.sh`**，不讀對方的說法。

兩者缺一不可：

- **只有異質 LLM**：不同家的訓練資料仍大量重疊，可能在同一個地方一起被騙。
- **只有 gate**：gate 只抓得到寫成檢查的東西，抓不到「偷偷改規格」「製造假警報」這類行為——這些要靠另一家 LLM 照 `RULES.md` 盯。

### 實戰案例：抓到「隨手修改」

在高風險的交付專案中，這套機制抓到過開發方 LLM **順手修改了沒有被要求的功能**。

這類修改最可怕的地方是：程式能編譯、測試會過、看起來合理——**gate 擋不住**。抓到它的是另外兩層：

- **另一家的驗收 LLM**：對照 `TASK.md` 與 diff，發現改動超出這一步的範圍。
- **人類看 HANDOFF**：交接包的變更清單出現了不該出現的檔案。

假完成至少會有東西壞掉；隨手修改是**靜默的行為改變**，可能要到上線、對帳或稽核才被發現。
這正是異質驗收存在的理由。

抓到一次之後，就把那個範圍寫進 `config.sh` 的 `FORBIDDEN_CHANGES`——下一次就輪到 gate 機器擋住。

### 人類怎麼介入

不在對話裡糾正，而是改檔案：

| 發現的問題 | 改哪裡 |
|:---|:---|
| 目標偏了 | `.agent/TASK.md` |
| 步驟錯了、順序不對 | `.agent/PLAN.md`（人類解凍後修改） |
| agent 的壞習慣 | `.agent/RULES.md` |
| 改到不該碰的檔案 | `.agent/config.sh` 的 `FORBIDDEN_CHANGES` |
| 某種寫法漏網 | `.agent/config.sh` 加一條 `rule` |

| | 在對話裡糾正 | 改設定檔 |
|:---|:---|:---|
| 持久性 | context 一重置就消失 | 永久有效 |
| 範圍 | 只影響當下那個 agent | 兩家 agent 同時生效 |
| 可稽核 | 埋在聊天紀錄裡 | 有檔案、有 diff |
| 會不會再犯 | 會，下個 session 又來 | 寫進 gate 的，機器擋住 |

再加上「門禁只能加嚴、不能放寬」（`RULES.md` F2），系統就像棘輪一樣只會越來越穩。

---

## `RULES.md`：規避手法對照表

`.agent/RULES.md` 的每一條，都對應一種高階 LLM 躲避困難任務的手法：

| 規避手法 | 表現 | 對應防線 |
|:---|:---|:---|
| **資訊轟炸** | 長篇分析代替實作 | A2、A4、HANDOFF 行數上限 |
| **把球丟回來** | 「幫我確認 XXX 是否存在」 | B1 |
| **製造假風險** | 沒查證就列風險，當成不做的理由 | B2、B3 |
| **無限待決** | 每輪只產出待決清單 | C4、C5 |
| **偷偷降低難度** | 改規格、縮範圍、自創定義 | C1–C3、`TASK.md` 唯讀、`FORBIDDEN_CHANGES` |
| **順手修改** | 沒被要求，卻「好心」改了其他功能 | E2、G2、HANDOFF 變更清單、`FORBIDDEN_CHANGES` |
| **批次糊過去** | 一次做好幾步，混在一起難驗 | D2 |
| **假完成** | 「我已經改好了」 | `verify.sh` 退出碼 |
| **繞過裁判** | `\|\| true`、改 gate、降成 WARN、改 ignore 藏檔 | F1–F5、selftest、被 ignore 的原始碼檢查 |
| **同家互相背書** | 同一家 model 驗收自己人 | G1–G3 |

檔尾附一段**一鍵貼用版**，可以直接當 prompt 貼給任何 agent。

---

## 安裝

```bash
git clone https://github.com/m3744/agent-handoff.git
./agent-handoff/install.sh /path/to/your-project
```

裝完之後，目標專案會長這樣：

```
your-project/
├─ CLAUDE.md          ← 插入一段「接地指令」區塊（用 marker 包住，可重複執行）
├─ AGENTS.md          ← 同上
├─ scripts/
│  ├─ verify.sh            ← 驗證 gate（通用核心）
│  ├─ verify-selftest.sh   ← 證明 gate 真的會擋
│  └─ handoff.sh           ← 產生交接包
└─ .agent/
   ├─ README.md       ← 協議說明
   ├─ RULES.md        ← 行為紀律（規避手法對照表）
   ├─ config.sh       ← gate 設定（人類校正的地方，依專案型別套用 preset）
   ├─ TASK.md         ← 原始需求（人類專屬）
   ├─ PLAN.md         ← 步驟 + 勾選 + 可數驗收條件
   ├─ STATUS.md       ← 現況（每輪覆寫）
   └─ EVIDENCE/       ← 驗證日誌（自動產生）
```

| 選項 | 說明 |
|:---|:---|
| `--preset NAME` | 指定 gate preset：`python` / `java-maven` / `generic`。不指定則自動偵測 |
| `--force` | 覆蓋 `scripts/*.sh` 與 `.agent/README.md`、`RULES.md`（先備份到 `.agent/BACKUPS/`） |
| `--who <name>` | 設定預設寫入者名稱（預設 `pi`） |

**安全保證**：`install.sh` 永遠不會覆蓋 `.agent/TASK.md`、`PLAN.md`、`STATUS.md`、`config.sh`——
那是你的工作狀態與校正，`--force` 也不會動。`CLAUDE.md`／`AGENTS.md` 的插入是幂等的，
重跑只會替換 `<!-- agent-handoff:begin/end -->` 之間那一段。

---

## 新專案起步

```bash
cd your-new-project && git init        # 沒有 git，gate 就沒有 diff 可比
/path/to/agent-handoff/install.sh .
```

1. **寫 `.agent/TASK.md`**：目標、**可數的**驗收條件、明確不做的事。這是整個流程的錨點。
2. **檢查 `.agent/config.sh`**：建置／測試指令、禁用寫法、out of scope 檔案。
3. **決定 agent 檔案要不要進版控**：見下方 [ignore 規則](#ignore-規則)。
4. **打基準線**：`git commit -am "chore: baseline" && git tag -f agent-base`，
   再把 `config.sh` 的 `BASE_REF` 改成 `"agent-base"`。之後只掃這條線之後的改動。
5. **跑 `scripts/verify-selftest.sh`**：全過才代表 gate 有牙齒。
6. **選兩家不同的 LLM**：一家開發、一家驗收，各自讀到 `AGENTS.md`／`CLAUDE.md`。
7. 之後人類的工作只有一件：**看 HANDOFF，發現問題就改檔案**。

---

## ignore 規則

依 agent 的工作檔要不要進版控，分兩種。

### 交付型（agent 檔案不能跟著交付出去）

寫進 **`.git/info/exclude`**，不要寫進 `.gitignore`：

```gitignore
# .git/info/exclude —— 只存在本機，不會被 commit
.agent/
scripts/verify.sh
scripts/verify-selftest.sh
scripts/handoff.sh
CLAUDE.md
AGENTS.md
```

`.gitignore` 本身會被 commit，把 `.agent/` 寫在裡面，等於告訴收到 repo 的人「這個專案用了 agent 工作流程」。
`.git/info/exclude` 效果一樣，但只存在本機。再搭配 `config.sh` 的 `INTERNAL_FILES`，gate 會確認它們真的沒被追蹤。

### 團隊共享型（協議檔要進版控）

TASK／PLAN／RULES／config 都 commit，只忽略自動產生的：

```gitignore
.agent/EVIDENCE/     # 每次 verify 都產生
.agent/BACKUPS/      # install --force 的備份
.agent/.rev          # 交接計數器
# .agent/HANDOFF.md  ← commit 了就有每輪的稽核軌跡，代價是 diff 比較吵
```

### 防止用 ignore 藏檔

被 ignore 的檔案不在改動清單裡，佔位符與禁用寫法都掃不到——agent 只要把檔案加進 ignore，就能把違規藏起來。所以：

- **`.gitignore` 預設列在 `FORBIDDEN_CHANGES`**：改到就 FAIL。要改 ignore 是人類的事。
- **gate 直接檢查「被 ignore 的原始碼」**：`.git/info/exclude` 不在 diff 裡，只能看結果。
  產生的程式碼等合理情況，由人類加進 `config.sh` 的 `IGNORED_SOURCE_ALLOW`。

---

## Gate：通用核心 + preset

`scripts/verify.sh` 跟語言無關，語言相關的部分全部在 `.agent/config.sh`。
**人類校正 gate 時只改 `config.sh`，不用碰 `verify.sh`。**

| 檢查 | 說明 | 設定 |
|:---|:---|:---|
| 環境 | 必要工具、版本 | `REQUIRE_CMDS`、`gate_env()` |
| 建置 | 編譯／語法檢查 | `BUILD_CMD` |
| 佔位符 | TODO / FIXME / 未實作 | `PLACEHOLDER_PATTERN` |
| 禁用寫法 | 任何你想擋的寫法 | `rule` |
| 被 ignore 的原始碼 | 原始碼被 `.gitignore`／`.git/info/exclude` 藏起來 | `IGNORED_SOURCE_ALLOW`（白名單） |
| Out of scope | 改到指定檔案即 FAIL（預設保護 `.gitignore`） | `FORBIDDEN_CHANGES` |
| 內部文件外洩 | agent 工作檔不得被 git 追蹤 | `INTERNAL_FILES`、`INTERNAL_PATTERNS` |
| 測試 | | `TEST_CMD` |
| 完整檢查（`--full`） | lint、打包… | `FULL_CMD` |

內建 preset：

| preset | 自動偵測條件 | 內容 |
|:---|:---|:---|
| `python` | `pyproject.toml`／`setup.py`／`requirements.txt`／`.py` 檔 | compileall + import、pytest、`--full` 跑 ruff + mypy |
| `java-maven` | `pom.xml` | `mvn compile`、JDK 鎖定、可選的舊版 Java 語法限制（`JAVA_SOURCE_MAX`） |
| `generic` | 其他 | 空白範本，附 Node／Go／Rust／Gradle 範例 |

### 加一條檢查 = 加一行

```bash
rule "殘留除錯中斷點" 'breakpoint\(\)' '' 'breakpoint()'
#     名稱            要抓的寫法（ERE） 例外檔案 違規範例
```

**違規範例是必填的**：`verify-selftest.sh` 會逐條植入範例，證明每一條規則真的會擋。
人類加的每一道防線，都有證據證明它有效。確有必要的例外，在該行加 `verify-allow`（只有人類能加）。

### 設計重點

1. **只掃本分支改動的檔案**（相對 `BASE_REF`）。既有程式碼通常有大量舊債，掃全庫會永遠紅燈 → gate 立刻被忽略。
2. **不放會亂紅的東西**。需要 DB 等外部資源的整合測試，放進 gate 會一直紅燈，最後大家學會無視它。
3. **工具鏈要明寫**。環境的 `JAVA_HOME` 常被 sdkman 之類的工具換掉，gate 會拿錯 JDK 編譯。
4. **gate 不能被卡住**。所有指令的 stdin 都接 `/dev/null`，agent 留下的 `breakpoint()` 會讀到 EOF 而失敗，不會讓 gate 停在那裡等鍵盤。
5. **不信任快取**。Python preset 的 compileall 一定加 `-f`：它只比對 `.pyc` 的秒級 mtime，同一秒內改過的檔案會被跳過。
6. **藏檔也是繞過**。gate 看不到的檔案，就等於沒有檢查。所以 gate 除了看改動，也看「被藏起來的」原始碼。

第 4、5 點都是 selftest 實際抓到的漏洞——這就是為什麼 gate 本身也要被測試。

---

## 每輪迴圈

```
讀 TASK.md + STATUS.md + HANDOFF.md
        ↓
只做 STATUS.md 裡「下一步」的那一件事（不要擴大範圍）
        ↓
scripts/verify.sh        ← 退出碼 0 才叫完成
        ↓
更新 STATUS.md、勾選 PLAN.md
        ↓
scripts/handoff.sh --who <角色> --model <模型名>   ← 產生交接包給另一家
```

```bash
scripts/verify.sh            # 驗證 gate
scripts/verify.sh --full     # 另外跑 FULL_CMD
scripts/verify.sh --all      # 改掃全部檔案（盤點舊債用，會紅燈）
scripts/verify-selftest.sh   # 證明 gate 真的會擋
scripts/handoff.sh --who pi --model <模型名>
```

---

## 為什麼沒有做成套件

`install.sh` 就是唯一的實作。再用 Python 或 Node 重寫一份等於**兩個真相來源**，遲早會不一致。
所以維持 **bash-only、零依賴**（相容 macOS 內建的 bash 3.2）。

## License

[MIT](LICENSE)
