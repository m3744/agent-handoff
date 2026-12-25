# .agent/config.sh —— 專案設定（preset：python）
#
# 這個檔案「只有人類」可以改，agent 不得修改（RULES.md F1）。
# 人類校正 gate 的方式就是改這裡：加一條 rule、加一個 out of scope 路徑……
# scripts/verify.sh 本體不用動。改完記得跑 scripts/verify-selftest.sh。
#
# 這是 bash，會被 scripts/verify.sh 與 scripts/verify-selftest.sh source。
# 可用變數：${ROOT}（專案根目錄）。
GATE_PRESET="python"

# --- 掃描範圍 ---------------------------------------------------------------
# 基準線：佔位符與禁用寫法只掃「相對此 ref 的改動檔」。
# 既有程式碼的舊債不會讓 gate 永遠紅燈（那樣 gate 會立刻被忽略）。
#   建議實作開始前打 tag：git tag -f agent-base HEAD，再改成 BASE_REF="agent-base"
BASE_REF="HEAD"
SCAN_INCLUDE='\.py$'
# SCAN_EXCLUDE 預設已排除 .agent/、gate 腳本、.venv/、build/ 等

# --- Python 環境 ------------------------------------------------------------
PY="${ROOT}/.venv/bin/python"
[[ -x "${PY}" ]] || PY="$(command -v python3 || true)"

# 套件目錄，例："src/myproject"；留空會自動偵測（找第一個 __init__.py）
PKG_DIR=""
[[ -n "${PKG_DIR}" ]] || PKG_DIR="$(find . -maxdepth 3 -name '__init__.py' \
  -not -path './.venv/*' -not -path './.git/*' \
  -not -path './build/*' -not -path './dist/*' \
  -not -path './tests/*' -not -path './node_modules/*' \
  2>/dev/null | sort | head -1 | sed 's|/__init__\.py$||; s|^\./||')"

# 要驗證 import 的模組，逗號分隔；留空則由 PKG_DIR 推導（src/demo → demo）
IMPORT_MODULES=""
[[ -n "${IMPORT_MODULES}" ]] || IMPORT_MODULES="$(printf '%s' "${PKG_DIR}" | sed 's|^src/||; s|/|.|g')"

TEST_DIR="tests"

# src-layout：把 src/ 加進 PYTHONPATH，import 才找得到
case "${PKG_DIR}" in
  src/*) export PYTHONPATH="${ROOT}/src${PYTHONPATH:+:${PYTHONPATH}}" ;;
esac

gate_env() {
  if [[ -n "${PY}" ]]; then
    good "Python：$("${PY}" --version 2>&1)（${PY}）"
  else
    bad "找不到 python 直譯器"
  fi
  [[ -n "${PKG_DIR}" ]] || warn "未偵測到套件目錄，建置與 import 檢查會略過；請設定 PKG_DIR"
}

# --- 指令 -------------------------------------------------------------------
# 用單引號：變數在執行時才展開
# compileall 一定要 -f：它只比對 .pyc 記錄的 mtime（秒），
# 同一秒內改過的檔案會被當成「已編譯」跳過，語法錯誤就漏網了。
if [[ -n "${PKG_DIR}" ]]; then
  BUILD_CMD='"${PY}" -m compileall -q -f "${PKG_DIR}" && "${PY}" -c "import ${IMPORT_MODULES}"'
  # --full：ruff + mypy（用 uv 臨時安裝，需要網路）
  FULL_CMD='uv run --with ruff ruff check "${PKG_DIR}" && uv run --with mypy mypy "${PKG_DIR}"'
fi

# 有 tests/ 且裝了 pytest 才跑
if [[ -d "${ROOT}/${TEST_DIR}" && -n "${PY}" ]] && "${PY}" -m pytest --version >/dev/null 2>&1; then
  TEST_CMD='"${PY}" -m pytest -q "${TEST_DIR}"'
fi

# --- 反偷懶 -----------------------------------------------------------------
# 佔位符：TODO/FIXME/XXX、raise NotImplementedError、單獨一行 ...
PLACEHOLDER_PATTERN='(TODO|FIXME|XXX)|raise[[:space:]]+NotImplementedError|^[[:space:]]*\.\.\.[[:space:]]*$'

# 禁用寫法：rule <名稱> <ERE> [例外檔案 ERE] [違規範例]
#   違規範例是給 verify-selftest.sh 證明這條規則真的會擋。每條都要附。
#   發現 agent 的新壞習慣 → 在這裡加一行，從此機器擋住。
rule "殘留除錯中斷點" '(^|[^.[:alnum:]_])breakpoint\(\)|import[[:space:]]+pdb' '' 'breakpoint()'

# --- 邊界 -------------------------------------------------------------------
# Out of scope：改到即 FAIL（相對 BASE_REF）
#   .gitignore 預設保護：agent 能用它把檔案藏起來，讓 gate 掃不到。要改 ignore 是人類的事。
#   人類自己改了這些檔案之後，commit 並重打基準線 tag（git tag -f agent-base），gate 才會回到綠燈。
FORBIDDEN_CHANGES=(
  '^\.gitignore$'
  # '^pyproject\.toml$'
  # '^src/myproject/legacy/'
)

# 合理被 ignore 的原始碼（例：產生的程式碼），gate 不會把它當成藏檔
# IGNORED_SOURCE_ALLOW='_pb2(_grpc)?\.py$'

# 內部文件：不得被 git 追蹤（交付給別人的 repo 不該帶著 agent 的工作檔）
# INTERNAL_FILES=(CLAUDE.md AGENTS.md .agent scripts/verify.sh scripts/verify-selftest.sh scripts/handoff.sh)
# INTERNAL_PATTERNS=('^docs/internal/')

# 額外要列出磁碟實況的檔案（讓 agent 知道「git 看不到 ≠ 不存在」）
# INTERNAL_INVENTORY=(CLAUDE.md AGENTS.md)

# --- 自我測試 ---------------------------------------------------------------
# verify-selftest.sh 植入破壞用的暫存檔：要符合 SCAN_INCLUDE、在建置範圍內
SELFTEST_FILE="${PKG_DIR:+${PKG_DIR}/zz_verify_selftest.py}"
SELFTEST_COMMENT="#"
