# .agent/config.sh —— 專案設定（preset：generic）
#
# 這個檔案「只有人類」可以改，agent 不得修改（RULES.md F1）。
# 人類校正 gate 的方式就是改這裡：加一條 rule、加一個 out of scope 路徑……
# scripts/verify.sh 本體不用動。改完記得跑 scripts/verify-selftest.sh。
#
# 這是 bash，會被 scripts/verify.sh 與 scripts/verify-selftest.sh source。
# 可用變數：${ROOT}（專案根目錄）。
#
# 這是通用範本：至少填 BUILD_CMD 與 SELFTEST_FILE，gate 才有牙齒。
GATE_PRESET="generic"

# --- 掃描範圍 ---------------------------------------------------------------
# 基準線：佔位符與禁用寫法只掃「相對此 ref 的改動檔」。
# 既有程式碼的舊債不會讓 gate 永遠紅燈（那樣 gate 會立刻被忽略）。
#   建議實作開始前打 tag：git tag -f agent-base HEAD，再改成 BASE_REF="agent-base"
BASE_REF="HEAD"
# 要掃描的檔案（ERE）；預設涵蓋常見語言的原始碼副檔名
# SCAN_INCLUDE='\.(ts|tsx)$'

# --- 指令 -------------------------------------------------------------------
# 用單引號：變數在執行時才展開。依專案擇一修改：
#
#   Node：   REQUIRE_CMDS=(npm)    BUILD_CMD='npm run build'      TEST_CMD='npm test'
#   Go：     REQUIRE_CMDS=(go)     BUILD_CMD='go build ./...'     TEST_CMD='go test ./...'   FULL_CMD='go vet ./...'
#   Rust：   REQUIRE_CMDS=(cargo)  BUILD_CMD='cargo build'        TEST_CMD='cargo test'      FULL_CMD='cargo clippy -- -D warnings'
#   Gradle： REQUIRE_CMDS=()       BUILD_CMD='./gradlew -q compileJava'  TEST_CMD='./gradlew -q test'
REQUIRE_CMDS=()
BUILD_CMD=""
TEST_CMD=""
FULL_CMD=""

# 需要更細的環境檢查（工具版本等）時，定義 gate_env，用 good / bad / warn 回報：
# gate_env() {
#   node --version | grep -q '^v2[0-9]' && good "Node 20+" || bad "需要 Node 20+"
# }

# --- 反偷懶 -----------------------------------------------------------------
PLACEHOLDER_PATTERN='(TODO|FIXME|XXX)'

# 禁用寫法：rule <名稱> <ERE> [例外檔案 ERE] [違規範例]
#   違規範例是給 verify-selftest.sh 證明這條規則真的會擋。每條都要附。
#   發現 agent 的新壞習慣 → 在這裡加一行，從此機器擋住。
# rule "殘留 console.log" 'console\.log\(' '\.test\.(ts|js)$' 'console.log("debug");'

# --- 邊界 -------------------------------------------------------------------
# Out of scope：改到即 FAIL（相對 BASE_REF）
#   .gitignore 預設保護：agent 能用它把檔案藏起來，讓 gate 掃不到。要改 ignore 是人類的事。
#   人類自己改了這些檔案之後，commit 並重打基準線 tag（git tag -f agent-base），gate 才會回到綠燈。
FORBIDDEN_CHANGES=(
  '^\.gitignore$'
  # '^package\.json$'
  # '^src/legacy/'
)

# 合理被 ignore 的原始碼（例：產生的程式碼），gate 不會把它當成藏檔
# IGNORED_SOURCE_ALLOW='^src/generated/'

# 內部文件：不得被 git 追蹤（交付給別人的 repo 不該帶著 agent 的工作檔）
# INTERNAL_FILES=(CLAUDE.md AGENTS.md .agent scripts/verify.sh scripts/verify-selftest.sh scripts/handoff.sh)
# INTERNAL_PATTERNS=('^docs/internal/')

# 額外要列出磁碟實況的檔案（讓 agent 知道「git 看不到 ≠ 不存在」）
# INTERNAL_INVENTORY=(CLAUDE.md AGENTS.md)

# --- 自我測試 ---------------------------------------------------------------
# verify-selftest.sh 植入破壞用的暫存檔：要符合 SCAN_INCLUDE、在建置範圍內
# SELFTEST_FILE="src/zz_verify_selftest.ts"
# SELFTEST_COMMENT="//"
