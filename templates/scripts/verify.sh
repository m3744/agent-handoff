#!/usr/bin/env bash
# ==========================================================================
# scripts/verify.sh —— 驗證 gate（通用核心）
#
#   scripts/verify.sh           基本：環境 + 建置 + 改動檔掃描 + 測試
#   scripts/verify.sh --full    另外跑 FULL_CMD（lint、打包…）
#   scripts/verify.sh --all     規範掃描改掃全部檔案（舊債會讓結果紅燈，僅供盤點）
#
# 完成只認退出碼：0 = 通過，非 0 = 不通過。
#
# 這支是「通用核心」，跟語言無關。人類校正 gate 時改的是 .agent/config.sh，
# 不是這支：BUILD_CMD / TEST_CMD / 禁用寫法（rule）/ out of scope 都在那裡。
#
# 產出格式（scripts/handoff.sh 會讀）：
#   [PASS]/[FAIL]/[WARN]/[SKIP] 行，以及結尾 RESULT: PASS|FAIL
#
# 注意（中文專案的地雷）：
#   變數展開一律寫 ${VAR}。寫成 $VAR）會讓 bash 把全形括號吃進變數名，
#   噴 "unbound variable"。
# ==========================================================================
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${ROOT}"
AGENT_DIR="${ROOT}/.agent"

GATE_FULL=0
GATE_SCAN_ALL=0
for arg in "$@"; do
  case "${arg}" in
    --full) GATE_FULL=1 ;;
    --all)  GATE_SCAN_ALL=1 ;;
    -h|--help) sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "未知選項: ${arg}" >&2; exit 2 ;;
  esac
done

# --- 設定預設值（.agent/config.sh 可覆寫）---------------------------------
BASE_REF="HEAD"
SCAN_INCLUDE='\.(py|js|jsx|ts|tsx|go|rs|java|kt|rb|php|cs|c|cc|cpp|h|hpp|swift)$'
SCAN_EXCLUDE='^(\.agent/|scripts/(verify|verify-selftest|handoff)\.sh$|target/|build/|dist/)|(^|/)(node_modules|\.venv|venv|\.tox)/'
# 合理被 ignore 的原始碼（例：產生的程式碼），ERE；人類維護
IGNORED_SOURCE_ALLOW=""
PLACEHOLDER_PATTERN='(TODO|FIXME|XXX)'
BUILD_CMD=""
TEST_CMD=""
FULL_CMD=""
REQUIRE_CMDS=()
FORBIDDEN_CHANGES=()
INTERNAL_FILES=()
INTERNAL_PATTERNS=()
INTERNAL_INVENTORY=()

# 禁用寫法：config.sh 用 rule 登記，一行一條
#   rule <名稱> <ERE> [例外檔案 ERE] [違規範例（verify-selftest.sh 用來證明這條真的會擋）]
RULE_LABEL=(); RULE_RE=(); RULE_EXCLUDE=(); RULE_SAMPLE=()
rule() {
  RULE_LABEL+=("$1"); RULE_RE+=("$2"); RULE_EXCLUDE+=("${3:-}"); RULE_SAMPLE+=("${4:-}")
}

# shellcheck source=/dev/null
[[ -f "${AGENT_DIR}/config.sh" ]] && source "${AGENT_DIR}/config.sh"

# --- 日誌 -----------------------------------------------------------------
# GATE_EVIDENCE_DIR 給 verify-selftest.sh 用：自我測試的日誌不混進 EVIDENCE/
EVIDENCE_DIR="${GATE_EVIDENCE_DIR:-${AGENT_DIR}/EVIDENCE}"
mkdir -p "${EVIDENCE_DIR}"
LOG="${EVIDENCE_DIR}/verify-$(date +%Y%m%d-%H%M%S).log"

fail=0
say()  { printf '%s\n' "$*" | tee -a "${LOG}"; }
raw()  { printf '%s\n' "$*" >> "${LOG}"; }
bad()  { say "[FAIL] $1"; fail=1; }
good() { say "[PASS] $1"; }
warn() { say "[WARN] $1"; }
skip() { say "[SKIP] $1"; }
indent() { while IFS= read -r l; do say "        ${l}"; done; }

git_q() { git -C "${ROOT}" -c core.quotePath=false "$@"; }

# run_cmd <名稱> <指令字串>
#   用 eval 在目前的 shell 執行，所以看得到 config.sh 定義的變數與函式
#   stdin 一律接 /dev/null：agent 留下的 breakpoint()／互動提示會讀到 EOF 而失敗，
#   不會讓 gate 卡在那裡等鍵盤輸入
run_cmd() {
  local label="$1" cmd="$2" out rc errs
  out="$(eval "${cmd}" 2>&1 </dev/null)"; rc=$?
  raw "\$ ${cmd}"
  raw "${out}"
  if [[ ${rc} -eq 0 ]]; then
    good "${label}：通過"
  else
    bad "${label}：失敗（退出碼 ${rc}）"
    errs="$(printf '%s\n' "${out}" | grep -iE 'error|fail|cannot|expected|unclosed' | head -15 || true)"
    [[ -n "${errs}" ]] || errs="$(printf '%s\n' "${out}" | tail -10)"
    printf '%s\n' "${errs}" | indent
  fi
}

# scan_grep <ERE> [例外檔案 ERE]：在 SCAN 清單裡找，輸出 檔案:行號:內容
#   該行含 verify-allow 的不算
scan_grep() {
  local re="$1" excl="${2:-}" f
  while IFS= read -r f; do
    [[ -z "${f}" ]] && continue
    if [[ -n "${excl}" ]] && printf '%s' "${f}" | grep -qE -- "${excl}"; then continue; fi
    grep -nE -- "${re}" "${f}" 2>/dev/null | grep -v 'verify-allow' \
      | while IFS= read -r l; do printf '%s:%s\n' "${f}" "${l}"; done
  done <<< "${SCAN}"
}

list_all_files() {
  find . \( -name .git -o -name node_modules -o -name .venv \) -prune -o -type f -print 2>/dev/null \
    | sed 's|^\./||' | sort
}

IS_GIT=0
git_q rev-parse --is-inside-work-tree >/dev/null 2>&1 && IS_GIT=1

say "=== verify @ $(date '+%F %T') ==="
say "root     : ${ROOT}"
say "preset   : ${GATE_PRESET:-（未標示）}"
say "base_ref : ${BASE_REF}"
if [[ ${GATE_FULL} -eq 1 ]]; then MODE="full"; else MODE="basic"; fi
if [[ ${GATE_SCAN_ALL} -eq 1 ]]; then MODE="${MODE} +全部檔案"; fi
say "mode     : ${MODE}"
say "log      : ${LOG}"
raw ""

# --- 1) 環境 --------------------------------------------------------------
say "--- 1. 環境 ---"
for c in ${REQUIRE_CMDS[@]+"${REQUIRE_CMDS[@]}"}; do
  if command -v "${c}" >/dev/null 2>&1; then good "找到 ${c}"; else bad "找不到 ${c}"; fi
done
if declare -F gate_env >/dev/null; then
  gate_env
elif [[ ${#REQUIRE_CMDS[@]} -eq 0 ]]; then
  skip "環境檢查（config.sh 未設定 REQUIRE_CMDS / gate_env）"
fi

# --- 2) 改動檔清單 --------------------------------------------------------
say ""
say "--- 2. 改動檔清單 ---"

# CHANGED_RAW 給 out of scope 檢查用（不套 SCAN_EXCLUDE，連刪除的檔案也算）
if [[ ${GATE_SCAN_ALL} -eq 1 ]]; then
  warn "--all：改掃全部檔案，既有的舊債會讓結果紅燈（僅供盤點）"
  if [[ ${IS_GIT} -eq 1 ]]; then
    CHANGED_RAW="$(git_q ls-files --cached --others --exclude-standard | sort -u)"
  else
    CHANGED_RAW="$(list_all_files)"
  fi
elif [[ ${IS_GIT} -eq 1 ]]; then
  if git_q rev-parse --verify --quiet HEAD >/dev/null; then
    if ! git_q rev-parse --verify --quiet "${BASE_REF}^{commit}" >/dev/null; then
      warn "基準線 '${BASE_REF}' 不存在，退回 HEAD（只掃未提交的改動）"
      BASE_REF="HEAD"
    fi
    CHANGED_RAW="$({ git_q diff --name-only "${BASE_REF}"; git_q ls-files --others --exclude-standard; } | sort -u)"
  else
    # 還沒有任何 commit：全部都算新檔
    CHANGED_RAW="$(git_q ls-files --cached --others --exclude-standard | sort -u)"
  fi
else
  warn "非 git repo：沒有 diff 可比，改掃全部檔案（建議 git init）"
  CHANGED_RAW="$(list_all_files)"
fi

CHANGED="$(printf '%s\n' "${CHANGED_RAW}" | grep -v '^$' | grep -vE -- "${SCAN_EXCLUDE}" || true)"
SCAN="$(printf '%s\n' "${CHANGED}" | grep -E -- "${SCAN_INCLUDE}" | while IFS= read -r f; do
  [[ -f "${f}" ]] && printf '%s\n' "${f}"
done)"

changed_count=$(printf '%s' "${CHANGED}" | grep -c . || true)
scan_count=$(printf '%s' "${SCAN}" | grep -c . || true)
say "改動檔案數：${changed_count}　其中要掃描（SCAN_INCLUDE）：${scan_count}"
if [[ ${scan_count} -gt 0 ]]; then
  printf '%s\n' "${SCAN}" | head -30 | indent
  [[ ${scan_count} -gt 30 ]] && say "        ... 及其他 $((scan_count - 30)) 個檔案"
fi

# --- 3) 建置 --------------------------------------------------------------
say ""
say "--- 3. 建置 ---"
if [[ -n "${BUILD_CMD}" ]]; then
  run_cmd "建置" "${BUILD_CMD}"
else
  skip "建置（config.sh 未設定 BUILD_CMD）"
fi

# --- 4) 佔位符掃描（反偷懶）-----------------------------------------------
say ""
say "--- 4. 佔位符掃描 ---"
if [[ ${scan_count} -eq 0 ]]; then
  skip "佔位符掃描（本次沒有要掃描的改動檔）"
else
  hits="$(scan_grep "${PLACEHOLDER_PATTERN}")"
  if [[ -n "${hits}" ]]; then
    bad "發現佔位符"
    raw "${hits}"
    printf '%s\n' "${hits}" | head -15 | indent
    say "        （確有必要的例外，於該行加 verify-allow）"
  else
    good "無佔位符"
  fi
fi

# --- 5) 禁用寫法 ----------------------------------------------------------
say ""
say "--- 5. 禁用寫法 ---"
if [[ ${#RULE_LABEL[@]} -eq 0 ]]; then
  skip "禁用寫法（config.sh 沒有登記 rule）"
elif [[ ${scan_count} -eq 0 ]]; then
  skip "禁用寫法（本次沒有要掃描的改動檔）"
else
  rule_fail=0
  for i in "${!RULE_LABEL[@]}"; do
    hits="$(scan_grep "${RULE_RE[$i]}" "${RULE_EXCLUDE[$i]}")"
    if [[ -n "${hits}" ]]; then
      bad "禁用寫法：${RULE_LABEL[$i]}"
      raw "${hits}"
      printf '%s\n' "${hits}" | head -10 | indent
      rule_fail=1
    fi
  done
  if [[ ${rule_fail} -eq 0 ]]; then
    good "無禁用寫法（${#RULE_LABEL[@]} 條規則）"
  else
    say "        （確有必要的例外，於該行加 verify-allow）"
  fi
fi

# --- 6) 被 ignore 的原始碼 ------------------------------------------------
# 為什麼要這一段：被 ignore 的檔案不會出現在改動檔清單，佔位符與禁用寫法都掃不到。
# 把檔案加進 .gitignore 或 .git/info/exclude，就能把違規藏起來（建置照樣會編到它）。
# .git/info/exclude 不在 diff 裡，FORBIDDEN_CHANGES 看不到，所以要直接查結果。
say ""
say "--- 6. 被 ignore 的原始碼 ---"
if [[ ${IS_GIT} -eq 0 ]]; then
  skip "被 ignore 的原始碼（非 git repo）"
else
  ignored="$(git_q ls-files --others --ignored --exclude-standard 2>/dev/null \
    | grep -E -- "${SCAN_INCLUDE}" | grep -vE -- "${SCAN_EXCLUDE}" || true)"
  if [[ -n "${IGNORED_SOURCE_ALLOW}" ]]; then
    ignored="$(printf '%s\n' "${ignored}" | grep -vE -- "${IGNORED_SOURCE_ALLOW}" || true)"
  fi
  ignored="$(printf '%s\n' "${ignored}" | grep -v '^$' || true)"
  if [[ -n "${ignored}" ]]; then
    bad "被 ignore 的原始碼（gate 掃不到這些檔案）"
    printf '%s\n' "${ignored}" | head -15 | indent
    say "        （確實是產生的程式碼等合理情況，請人類加進 config.sh 的 IGNORED_SOURCE_ALLOW）"
  else
    good "沒有被 ignore 的原始碼"
  fi
fi

# --- 7) Out of scope 檔案 -------------------------------------------------
say ""
say "--- 7. Out of scope 檔案 ---"
if [[ ${#FORBIDDEN_CHANGES[@]} -eq 0 ]]; then
  skip "out of scope 檢查（config.sh 未設定 FORBIDDEN_CHANGES）"
elif [[ ${GATE_SCAN_ALL} -eq 1 || ${IS_GIT} -eq 0 ]]; then
  skip "out of scope 檢查（需要 git diff 語意）"
else
  forbidden_hits=""
  while IFS= read -r f; do
    [[ -z "${f}" ]] && continue
    for p in "${FORBIDDEN_CHANGES[@]}"; do
      if printf '%s' "${f}" | grep -qE -- "${p}"; then
        forbidden_hits="${forbidden_hits}${f}"$'\n'
        break
      fi
    done
  done <<< "${CHANGED_RAW}"
  if [[ -n "${forbidden_hits}" ]]; then
    bad "改動了 out of scope 的檔案"
    printf '%s' "${forbidden_hits}" | indent
    say "        （確有必要，請人類先同意並更新 config.sh 的 FORBIDDEN_CHANGES）"
  else
    good "未觸碰 out of scope 檔案"
  fi
fi

# --- 8) 協議檔與內部文件 --------------------------------------------------
say ""
say "--- 8. 協議檔與內部文件 ---"

for f in TASK.md PLAN.md STATUS.md; do
  [[ -f "${AGENT_DIR}/${f}" ]] || bad "協議檔遺失：.agent/${f}"
done

if [[ ${#INTERNAL_FILES[@]} -gt 0 || ${#INTERNAL_PATTERNS[@]} -gt 0 ]]; then
  if [[ ${IS_GIT} -eq 0 ]]; then
    skip "內部文件外洩檢查（非 git repo）"
  else
    leak=""
    for f in ${INTERNAL_FILES[@]+"${INTERNAL_FILES[@]}"}; do
      git_q ls-files --error-unmatch "${f}" >/dev/null 2>&1 && leak="${leak}${f}"$'\n'
    done
    for p in ${INTERNAL_PATTERNS[@]+"${INTERNAL_PATTERNS[@]}"}; do
      git_q ls-files | grep -qE -- "${p}" && leak="${leak}（符合樣式 ${p}）"$'\n'
    done
    if [[ -n "${leak}" ]]; then
      bad "內部文件被 git 追蹤了（會跟著交付物一起推出去）"
      printf '%s' "${leak}" | indent
      say "        處置：git rm --cached <檔案>"
    else
      good "內部文件未被 git 追蹤"
    fi
  fi
fi

# 為什麼要列這一段：.agent/ 常被 .git/info/exclude 刻意隱藏，
# agent 用 git status / git ls-files 會完全看不到，因而誤報「PLAN.md 不見了」。
# 這裡直接列出磁碟實況，堵死這個誤判。
say "        協議檔現況（用 ls 看，不是用 git 看）："
for f in .agent/TASK.md .agent/PLAN.md .agent/STATUS.md ${INTERNAL_INVENTORY[@]+"${INTERNAL_INVENTORY[@]}"}; do
  if [[ -e "${f}" ]]; then
    say "          ${f}   存在（$(wc -c < "${f}" | tr -d ' ') bytes）"
  else
    say "          ${f}   不存在"
  fi
done

# --- 9) 測試 --------------------------------------------------------------
say ""
say "--- 9. 測試 ---"
if [[ -n "${TEST_CMD}" ]]; then
  run_cmd "測試" "${TEST_CMD}"
else
  skip "測試（config.sh 未設定 TEST_CMD）"
fi

# --- 10) --full -----------------------------------------------------------
say ""
say "--- 10. 完整檢查（--full）---"
if [[ ${GATE_FULL} -eq 0 ]]; then
  skip "完整檢查（--full 可啟用）"
elif [[ -n "${FULL_CMD}" ]]; then
  run_cmd "完整檢查" "${FULL_CMD}"
else
  skip "完整檢查（config.sh 未設定 FULL_CMD）"
fi

# --- 總結 -----------------------------------------------------------------
raw ""
say ""
if [[ ${fail} -eq 0 ]]; then
  say "RESULT: PASS"
else
  say "RESULT: FAIL"
fi
say "log: ${LOG}"
exit ${fail}
