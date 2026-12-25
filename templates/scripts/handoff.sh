#!/usr/bin/env bash
# 產生 .agent/HANDOFF.md —— 寫給「另一邊 agent」看的最小交接包。
#
#   scripts/handoff.sh                                 寫入者預設 pi
#   scripts/handoff.sh --who claude                    指定寫入者
#   scripts/handoff.sh --who claude --model <模型名>   一併記錄模型（RULES.md G3）
#   AGENT_NAME=claude AGENT_MODEL=<模型名> scripts/handoff.sh
#
# 設計原則：HANDOFF 必須「短」。
# 它一旦膨脹，就會變成新的 context rot 來源。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

AGENT_DIR="$ROOT/.agent"
OUT="$AGENT_DIR/HANDOFF.md"

if [[ ! -d "$AGENT_DIR" ]]; then
  echo "找不到 $AGENT_DIR —— 請先跑 install.sh" >&2
  exit 2
fi

WHO="${AGENT_NAME:-pi}"
MODEL="${AGENT_MODEL:-}"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --who) WHO="${2:?--who 需要一個值}"; shift 2 ;;
    --model) MODEL="${2:?--model 需要一個值}"; shift 2 ;;
    -h|--help) sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "未知選項: $1" >&2; exit 2 ;;
  esac
done

# 移除 markdown 的 <!-- ... --> 註解區塊，避免模板說明被誤判為真實狀態
strip_comments() {
  [[ -f "$1" ]] || return 0
  awk '/<!--/{c=1} !c{print} /-->/{c=0}' "$1"
}

# --- rev 遞增 ----------------------------------------------------------------
REV_FILE="$AGENT_DIR/.rev"
rev=0
if [[ -f "$REV_FILE" ]]; then
  rev="$(tr -dc '0-9' < "$REV_FILE")"
fi
[[ -n "$rev" ]] || rev=0
rev=$((rev + 1))
printf '%s\n' "$rev" > "$REV_FILE"

NOW="$(date '+%F %T')"

# --- 變更摘要（有界）--------------------------------------------------------
if git -C "$ROOT" -c core.quotePath=false rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  VCS="git"
  CHANGES="$(git -C "$ROOT" -c core.quotePath=false status --porcelain | head -20)"
  DIFFSTAT="$(git -C "$ROOT" -c core.quotePath=false diff --stat | tail -15)"
  [[ -n "$DIFFSTAT" ]] || DIFFSTAT="(工作區無未提交變更)"
else
  VCS="none"
  MAXCHANGES=15
  changes_all="$(find . -maxdepth 2 -type f -mmin -360 \
    -not -path './.venv/*' -not -path './.git/*' \
    -not -path '*/__pycache__/*' -not -name '*.pyc' \
    -not -path './.agent/EVIDENCE/*' -not -path './.agent/BACKUPS/*' \
    -not -name 'HANDOFF.md' -not -name '.rev' \
    -not -name '*.bak' -not -name '*.bak.*' \
    2>/dev/null | sed 's|^\./||' | sort)"
  changes_n="$(printf '%s\n' "$changes_all" | grep -c . || true)"
  CHANGES="$(printf '%s\n' "$changes_all" | head -"$MAXCHANGES")"
  if [[ "$changes_n" -gt "$MAXCHANGES" ]]; then
    CHANGES="$CHANGES
... 及其他 $((changes_n - MAXCHANGES)) 個檔案"
  fi
  DIFFSTAT="(非 git repo —— 只能用『最近 6 小時修改的檔案』代替，建議 git init)"
fi
[[ -n "$CHANGES" ]] || CHANGES="(無)"

# --- 驗證結果（最新一份）----------------------------------------------------
LATEST_LOG="$(ls -t "$AGENT_DIR"/EVIDENCE/verify-*.log 2>/dev/null | head -1 || true)"
if [[ -n "$LATEST_LOG" ]]; then
  VERIFY="$(grep -E '^\[(PASS|FAIL|SKIP)\]|^RESULT:' "$LATEST_LOG" | head -15)"
  VERIFY_SRC="$(basename "$LATEST_LOG")"
else
  VERIFY="(尚未跑過 scripts/verify.sh)"
  VERIFY_SRC="none"
fi

# --- PLAN 進度 --------------------------------------------------------------
plan_total="$(strip_comments "$AGENT_DIR/PLAN.md" | grep -cE '^[[:space:]]*- \[[ x]\]' || true)"
plan_done="$(strip_comments "$AGENT_DIR/PLAN.md" | grep -cE '^[[:space:]]*- \[x\]' || true)"
NEXT="$(strip_comments "$AGENT_DIR/PLAN.md" | grep -E '^[[:space:]]*- \[ \]' | head -10)"
[[ -n "$NEXT" ]] || NEXT="(PLAN.md 沒有未完成項)"

# --- STATUS 關鍵行（機器可讀欄位）-------------------------------------------
STATUS_SNIPPET="$(strip_comments "$AGENT_DIR/STATUS.md" \
  | grep -E '^- (目前|下一步|需要對方做|已知問題):' | head -6)"
[[ -n "$STATUS_SNIPPET" ]] || STATUS_SNIPPET="(STATUS.md 未填)"

# --- 產出 -------------------------------------------------------------------
cat > "$OUT" <<EOF
# HANDOFF — rev $rev

- 更新: $NOW
- 寫入者: $WHO
- 模型: ${MODEL:-（未標示）}
- VCS: $VCS
- 驗證來源: $VERIFY_SRC
- PLAN 進度: $plan_done / $plan_total

## STATUS 摘要
$STATUS_SNIPPET

## 本輪變更
\`\`\`
$CHANGES
\`\`\`

## diff --stat
\`\`\`
$DIFFSTAT
\`\`\`

## 驗證結果
\`\`\`
$VERIFY
\`\`\`

## PLAN 未完成項
$NEXT

---
接手者：先讀 \`../TASK.md\`（原始需求，永不變）與 \`./STATUS.md\`。
**不要相信上面的勾選，自己跑一次 \`scripts/verify.sh\` 再決定要做什麼。**
EOF

lines="$(wc -l < "$OUT" | tr -d ' ')"
echo "已更新: $OUT"
echo "  rev=$rev  who=$WHO  PLAN=$plan_done/$plan_total  lines=$lines"
if [[ "$lines" -gt 60 ]]; then
  echo "  [WARN] HANDOFF 超過 60 行，交接包開始膨脹了，請縮短 STATUS.md"
fi
