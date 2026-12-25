#!/usr/bin/env bash
# ==========================================================================
# scripts/verify-selftest.sh —— 證明 verify.sh 真的會「失敗」
#
# 為什麼需要這支：
#   一個「永遠 PASS」的門禁比沒有門禁更危險 —— 它會給你假的安全感。
#   所以每次改完 verify.sh 或 .agent/config.sh，都要重跑這支（RULES.md F3）。
#
# 測試項目：
#   T0  基準：目前狀態必須 PASS（否則無從證明任何事）
#   T1  植入佔位符                    → 必須 FAIL，且抓到「發現佔位符」
#   T2  逐條植入 rule 的違規範例      → 必須 FAIL，且抓到「禁用寫法：<名稱>」
#   T3  植入建置錯誤（有 BUILD_CMD 時）→ 必須 FAIL，且抓到「建置：失敗」
#   T4  把原始碼藏進 ignore（git 專案）→ 必須 FAIL，且抓到「被 ignore 的原始碼」
#   T5  全部還原                      → 必須 PASS
#
# 植入的暫存檔位置是 config.sh 的 SELFTEST_FILE：
#   必須符合 SCAN_INCLUDE，而且在 BUILD_CMD 的建置範圍內。
#
#   scripts/verify-selftest.sh
# ==========================================================================
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${ROOT}"

case "${1:-}" in
  -h|--help) sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
esac

VERIFY="${ROOT}/scripts/verify.sh"
if [[ ! -x "${VERIFY}" ]]; then
  echo "找不到可執行的 ${VERIFY}" >&2
  exit 2
fi

# 讀 config.sh：rule() 在這裡只負責收集，供 T2 逐條測試
BUILD_CMD=""
SELFTEST_FILE=""
SELFTEST_COMMENT="#"
SELFTEST_BROKEN='@@@ verify-selftest: 故意的語法錯誤 @@@'
RULE_LABEL=(); RULE_SAMPLE=()
rule() { RULE_LABEL+=("$1"); RULE_SAMPLE+=("${4:-}"); }
# config.sh 的 gate_env 等函式會用到這些，先給空殼
good() { :; }; bad() { :; }; warn() { :; }; skip() { :; }
# shellcheck source=/dev/null
[[ -f "${ROOT}/.agent/config.sh" ]] && source "${ROOT}/.agent/config.sh"

if [[ -z "${SELFTEST_FILE}" ]]; then
  echo "config.sh 未設定 SELFTEST_FILE（植入破壞用的暫存檔路徑）" >&2
  exit 2
fi
SCRATCH="${ROOT}/${SELFTEST_FILE}"
if [[ -e "${SCRATCH}" ]]; then
  echo "${SELFTEST_FILE} 已存在，拒絕覆蓋 —— 請換一個 SELFTEST_FILE" >&2
  exit 2
fi

# 自我測試的日誌不混進 .agent/EVIDENCE/（那是給交接包看的真實紀錄）
GATE_EVIDENCE_DIR="$(mktemp -d)"
export GATE_EVIDENCE_DIR

# 暫存檔所在目錄若原本不存在，結束時一併移除
SCRATCH_DIR="$(dirname "${SCRATCH}")"
NEW_DIR=""
if [[ ! -d "${SCRATCH_DIR}" ]]; then
  NEW_DIR="${SCRATCH_DIR}"
  while [[ ! -d "$(dirname "${NEW_DIR}")" ]]; do NEW_DIR="$(dirname "${NEW_DIR}")"; done
  mkdir -p "${SCRATCH_DIR}"
fi

cleanup() {
  rm -f "${SCRATCH}"
  [[ -n "${NEW_DIR}" ]] && rm -rf "${NEW_DIR}"
  rm -rf "${GATE_EVIDENCE_DIR}"
}
trap cleanup EXIT

fail=0
ok() { printf '  [OK]   %s\n' "$1"; }
ng() { printf '  [NG]   %s\n' "$1"; fail=1; }

# run_verify <期望退出碼> <期望輸出含有的字串> <標籤>
run_verify() {
  local want_rc="$1" want_msg="$2" label="$3" out rc
  out="$("${VERIFY}" 2>&1)"; rc=$?
  if [[ "${rc}" -ne "${want_rc}" ]]; then
    ng "${label}：退出碼 ${rc}（預期 ${want_rc}）"
    printf '%s\n' "${out}" | grep -E '^\[FAIL\]' | sed 's/^/           /'
    return 1
  fi
  if ! printf '%s' "${out}" | grep -qF -- "${want_msg}"; then
    ng "${label}：退出碼正確，但沒抓到「${want_msg}」—— 這項檢查可能失效"
    return 1
  fi
  ok "${label}：退出碼 ${rc}，已抓到「${want_msg}」"
}

echo "=== verify.sh 自我測試 @ $(date '+%F %T') ==="
echo "門禁  ：${VERIFY}"
echo "暫存檔：${SELFTEST_FILE}"
echo ""

# --- T0：基準 -------------------------------------------------------------
echo "T0 目前狀態 → 應 PASS"
rm -f "${SCRATCH}"
if ! run_verify 0 "RESULT: PASS" "T0"; then
  echo ""
  echo "❌ 目前狀態本身就沒通過 verify.sh，無法證明任何事。先修到 PASS 再跑自我測試。"
  exit 1
fi

# --- T1：佔位符 -----------------------------------------------------------
echo ""
echo "T1 植入佔位符 → 應 FAIL"
printf '%s TODO verify-selftest\n' "${SELFTEST_COMMENT}" > "${SCRATCH}"
if ! run_verify 1 "發現佔位符" "T1"; then
  echo "           提示：確認 SELFTEST_FILE 符合 SCAN_INCLUDE、沒被 SCAN_EXCLUDE 或 .gitignore 排除"
fi

# --- T2：每條 rule 的違規範例 ---------------------------------------------
echo ""
echo "T2 逐條植入禁用寫法 → 應 FAIL（共 ${#RULE_LABEL[@]} 條）"
if [[ ${#RULE_LABEL[@]} -eq 0 ]]; then
  echo "  [SKIP] config.sh 沒有登記 rule"
fi
for i in "${!RULE_LABEL[@]}"; do
  if [[ -z "${RULE_SAMPLE[$i]}" ]]; then
    ng "T2.$((i + 1)) ${RULE_LABEL[$i]}：沒有附違規範例（rule 第 4 個參數），無法證明它會擋"
    continue
  fi
  printf '%s\n' "${RULE_SAMPLE[$i]}" > "${SCRATCH}"
  run_verify 1 "禁用寫法：${RULE_LABEL[$i]}" "T2.$((i + 1))"
done

# --- T3：建置錯誤 ---------------------------------------------------------
echo ""
echo "T3 植入建置錯誤 → 應 FAIL"
if [[ -z "${BUILD_CMD}" ]]; then
  echo "  [SKIP] config.sh 未設定 BUILD_CMD"
else
  printf '%s\n' "${SELFTEST_BROKEN}" > "${SCRATCH}"
  run_verify 1 "建置：失敗" "T3"
fi

# --- T4：藏進 ignore ------------------------------------------------------
# 不動 repo 的 .gitignore / .git/info/exclude：用 GIT_CONFIG_* 環境變數
# 把 core.excludesFile 暫時指向一個只列暫存檔的檔案，測完即失效（需要 git 2.31+）
echo ""
echo "T4 把原始碼藏進 ignore → 應 FAIL"
if ! git -C "${ROOT}" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo "  [SKIP] 非 git repo"
else
  IGNORE_FILE="${GATE_EVIDENCE_DIR}/selftest-excludes"
  printf '/%s\n' "${SELFTEST_FILE}" > "${IGNORE_FILE}"
  printf '%s\n' "${SELFTEST_COMMENT} verify-selftest: 藏起來的檔案" > "${SCRATCH}"
  export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.excludesFile GIT_CONFIG_VALUE_0="${IGNORE_FILE}"
  if [[ -z "$(git -C "${ROOT}" ls-files --others --ignored --exclude-standard -- "${SELFTEST_FILE}")" ]]; then
    echo "  [SKIP] 這個 git 版本不支援 GIT_CONFIG_* 環境變數（需要 2.31+）"
  else
    run_verify 1 "被 ignore 的原始碼" "T4"
  fi
  unset GIT_CONFIG_COUNT GIT_CONFIG_KEY_0 GIT_CONFIG_VALUE_0
fi

# --- T5：還原 -------------------------------------------------------------
echo ""
echo "T5 移除暫存檔 → 應 PASS"
rm -f "${SCRATCH}"
run_verify 0 "RESULT: PASS" "T5"

# --- 總結 -----------------------------------------------------------------
echo ""
if [[ "${fail}" -eq 0 ]]; then
  echo "✅ 自我測試全數通過 —— 這個門禁是真的，不是橡皮圖章。"
else
  echo "❌ 自我測試失敗 —— 門禁已失效，修好前不要相信它的 PASS。"
fi
exit "${fail}"
