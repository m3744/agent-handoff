# .agent/config.sh —— 專案設定（preset：java-maven）
#
# 這個檔案「只有人類」可以改，agent 不得修改（RULES.md F1）。
# 人類校正 gate 的方式就是改這裡：加一條 rule、加一個 out of scope 路徑……
# scripts/verify.sh 本體不用動。改完記得跑 scripts/verify-selftest.sh。
#
# 這是 bash，會被 scripts/verify.sh 與 scripts/verify-selftest.sh source。
# 可用變數：${ROOT}（專案根目錄）。
GATE_PRESET="java-maven"

# --- 掃描範圍 ---------------------------------------------------------------
# 基準線：佔位符與禁用寫法只掃「相對此 ref 的改動檔」。
# 既有程式碼通常有大量舊債，掃全庫會永遠紅燈 → gate 立刻被忽略。
#   建議實作開始前打 tag：git tag -f agent-base HEAD，再改成 BASE_REF="agent-base"
BASE_REF="HEAD"
SCAN_INCLUDE='^src/main/java/.*\.java$'

# --- JDK --------------------------------------------------------------------
# 要明寫。環境的 JAVA_HOME 常被 sdkman 之類的工具指向別的版本，gate 會拿錯 JDK 編譯。
# 例：GATE_JAVA_HOME="$HOME/Library/Java/JavaVirtualMachines/temurin-21.jdk/Contents/Home"
GATE_JAVA_HOME=""
# 最低 JDK 版本（主版號），例："21"；留空不檢查
JAVA_MIN_VERSION=""

java_major() {
  "$1" -version 2>&1 | head -1 \
    | sed -E 's/.*version "([0-9]+)(\.([0-9]+))?.*/\1 \3/' \
    | awk '{ print ($1 == 1) ? $2 : $1 }'
}

gate_env() {
  if [[ -n "${GATE_JAVA_HOME}" ]]; then
    if [[ ! -x "${GATE_JAVA_HOME}/bin/java" ]]; then
      bad "GATE_JAVA_HOME 無效（找不到 ${GATE_JAVA_HOME}/bin/java）"
      return
    fi
    export JAVA_HOME="${GATE_JAVA_HOME}"
    export PATH="${JAVA_HOME}/bin:${PATH}"
  else
    warn "未設定 GATE_JAVA_HOME，使用環境的 JDK（可能被 sdkman 等工具換掉，建議明寫）"
  fi

  local java_bin="java"
  [[ -n "${JAVA_HOME:-}" && -x "${JAVA_HOME}/bin/java" ]] && java_bin="${JAVA_HOME}/bin/java"
  if ! command -v "${java_bin}" >/dev/null 2>&1; then
    bad "找不到 java"
    return
  fi

  local major
  major="$(java_major "${java_bin}")"
  if [[ -n "${JAVA_MIN_VERSION}" && "${major}" -lt "${JAVA_MIN_VERSION}" ]]; then
    bad "JDK ${major} 低於 JAVA_MIN_VERSION=${JAVA_MIN_VERSION}"
  else
    good "JDK ${major}（$("${java_bin}" -version 2>&1 | head -1)）"
  fi
}

# --- 指令 -------------------------------------------------------------------
REQUIRE_CMDS=(mvn)
# 例："-o" 離線建置（依賴都已在本機時，建置更快也更穩定）
MVN_OPTS=""

# 用單引號：變數在執行時才展開
BUILD_CMD='mvn ${MVN_OPTS} -q compile'
FULL_CMD='mvn ${MVN_OPTS} -q package -DskipTests'
# 預設不跑測試：需要 DB 等外部資源的整合測試放進 gate 會一直紅燈，gate 就會被忽略。
# 測試能在本機獨立跑完的話，打開這行：
# TEST_CMD='mvn ${MVN_OPTS} -q test'

# --- 反偷懶 -----------------------------------------------------------------
PLACEHOLDER_PATTERN='(TODO|FIXME|XXX)|UnsupportedOperationException'

# 禁用寫法：rule <名稱> <ERE> [例外檔案 ERE] [違規範例]
#   違規範例是給 verify-selftest.sh 證明這條規則真的會擋。每條都要附。
#   發現 agent 的新壞習慣 → 在這裡加一行，從此機器擋住。

# 原始碼要相容舊版 Java 時，設定最高語法版本，例："11"。
# 會禁止該版本之後才有的語法（agent 很愛順手寫新語法）。留空不檢查。
JAVA_SOURCE_MAX=""

java_rule() {  # java_rule <從哪一版開始有> <rule 的參數…>
  local since="$1"; shift
  if [[ -n "${JAVA_SOURCE_MAX}" && "${JAVA_SOURCE_MAX}" -lt "${since}" ]]; then rule "$@"; fi
}
java_rule 14 "switch 箭頭語法（Java 14）" \
  '(^|[[:space:]])case[[:space:]]+[^:]+->' '' 'case 1 -> "one";'
java_rule 15 "text block（Java 15）" \
  '"""' '' 'String sql = """'
java_rule 16 "record（Java 16）" \
  '(^|[[:space:]])(public[[:space:]]+|final[[:space:]]+|static[[:space:]]+)*record[[:space:]]+[A-Z][A-Za-z0-9_]*[[:space:]]*\(' \
  '' 'public record Point(int x, int y) {}'
java_rule 16 "instanceof pattern（Java 16）" \
  'instanceof[[:space:]]+[A-Za-z_][A-Za-z0-9_.<>]*[[:space:]]+[a-z][A-Za-z0-9_]*[[:space:]]*[)&|]' \
  '' 'if (o instanceof String s) {'
java_rule 16 "Stream.toList()（Java 16）" \
  '(\)|^[[:space:]]*)\.toList\(\)' '' 'var xs = items.stream().map(String::trim).toList();'
java_rule 21 "List.getFirst()/getLast()（Java 21）" \
  '\.get(First|Last)\(\)' '' 'return items.getFirst();'

# --- 邊界 -------------------------------------------------------------------
# Out of scope：改到即 FAIL（相對 BASE_REF）
#   .gitignore 預設保護：agent 能用它把檔案藏起來，讓 gate 掃不到。要改 ignore 是人類的事。
#   人類自己改了這些檔案之後，commit 並重打基準線 tag（git tag -f agent-base），gate 才會回到綠燈。
FORBIDDEN_CHANGES=(
  '^\.gitignore$'
  # 'pom\.xml$'
  # 'src/main/resources/application.*\.yml$'
  # '.*/SomeSharedComponent\.java$'
)

# 合理被 ignore 的原始碼（例：產生的程式碼），gate 不會把它當成藏檔
# IGNORED_SOURCE_ALLOW='^src/main/java/.*/generated/'

# 內部文件：不得被 git 追蹤（交付給別人的 repo 不該帶著 agent 的工作檔）
# INTERNAL_FILES=(CLAUDE.md AGENTS.md .agent scripts/verify.sh scripts/verify-selftest.sh scripts/handoff.sh)
# INTERNAL_PATTERNS=('^docs/internal/')

# 額外要列出磁碟實況的檔案（讓 agent 知道「git 看不到 ≠ 不存在」）
# INTERNAL_INVENTORY=(CLAUDE.md AGENTS.md)

# --- 自我測試 ---------------------------------------------------------------
# verify-selftest.sh 植入破壞用的暫存檔：要符合 SCAN_INCLUDE、在建置範圍內
SELFTEST_FILE="src/main/java/ZzVerifySelftest.java"
SELFTEST_COMMENT="//"
