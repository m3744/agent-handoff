#!/usr/bin/env bash
# 把 agent-handoff 骨架安裝到目標專案。
#
#   ./install.sh <目標目錄>                 安裝（不覆蓋既有狀態檔與設定）
#   ./install.sh <目標目錄> --force         覆蓋 scripts/ 與 .agent 文件（會先備份）
#   ./install.sh <目標目錄> --who claude    設定預設寫入者
#   ./install.sh <目標目錄> --preset NAME   指定 gate preset（python / java-maven / generic）
#
# 保證：
#   1. 永不覆蓋 .agent/TASK.md / PLAN.md / STATUS.md / config.sh（你的工作狀態與校正）
#   2. CLAUDE.md / AGENTS.md 用 marker 包住插入，重複執行是幂等的
set -uo pipefail

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TPL="$SRC/templates"

FORCE=0
WHO="pi"
PRESET=""
TARGET=""

usage() {
  sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --force) FORCE=1; shift ;;
    --who) WHO="${2:?--who 需要一個值}"; shift 2 ;;
    --preset) PRESET="${2:?--preset 需要一個值}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    -*) echo "未知選項: $1" >&2; usage >&2; exit 2 ;;
    *) TARGET="$1"; shift ;;
  esac
done

if [[ -z "$TARGET" ]]; then
  echo "錯誤：請指定目標目錄" >&2
  usage >&2
  exit 2
fi

if [[ ! -d "$TPL" ]]; then
  echo "錯誤：找不到模板目錄 $TPL" >&2
  exit 2
fi

if [[ -n "$PRESET" && ! -f "$TPL/presets/$PRESET.sh" ]]; then
  echo "錯誤：找不到 preset '$PRESET'。可用的有：" >&2
  ls "$TPL/presets" | sed 's/\.sh$//; s/^/  /' >&2
  exit 2
fi

mkdir -p "$TARGET"
TARGET="$(cd "$TARGET" && pwd)"
STAMP="$(date +%Y%m%d-%H%M%S)"

created=(); updated=(); skipped=(); backed=()

mkdir -p "$TARGET/scripts" "$TARGET/.agent"

# 備份一律收進 .agent/BACKUPS/<timestamp>/，不留在專案根目錄污染變更清單
BACKUP_DIR="$TARGET/.agent/BACKUPS/$STAMP"
backup() {  # backup <絕對路徑> <相對於 TARGET 的路徑>
  local rel="$2" dir
  dir="$(dirname "$rel")"
  mkdir -p "$BACKUP_DIR/$dir"
  cp -p "$1" "$BACKUP_DIR/$rel"
}

# --- 0) 選 gate preset（寫進 .agent/config.sh 的起始內容）------------------
#   verify.sh 是通用核心；語言相關的設定（建置指令、禁用寫法）都在 preset 裡
if [[ -z "$PRESET" ]]; then
  if [[ -f "$TARGET/pom.xml" ]]; then
    PRESET="java-maven"
  elif [[ -f "$TARGET/pyproject.toml" || -f "$TARGET/setup.py" || -f "$TARGET/setup.cfg" \
          || -f "$TARGET/requirements.txt" ]] \
       || [[ -n "$(find "$TARGET" -maxdepth 3 -name '*.py' -not -path '*/.venv/*' 2>/dev/null | head -1)" ]]; then
    PRESET="python"
  else
    PRESET="generic"
  fi
fi

# --- 1) scripts/（可覆蓋，但先備份）----------------------------------------
for name in verify.sh verify-selftest.sh handoff.sh; do
  dst="$TARGET/scripts/$name"
  if [[ -e "$dst" ]]; then
    if [[ $FORCE -eq 1 ]]; then
      backup "$dst" "scripts/$name"
      backed+=("scripts/$name")
      cp "$TPL/scripts/$name" "$dst"
      updated+=("scripts/$name")
    else
      skipped+=("scripts/${name}（已存在，用 --force 才會覆蓋）")
    fi
  else
    cp "$TPL/scripts/$name" "$dst"
    created+=("scripts/$name")
  fi
  chmod +x "$dst"
done

# --- 2) .agent/ 文件（可覆蓋，但先備份）-------------------------------------
for f in README.md RULES.md; do
  dst="$TARGET/.agent/$f"
  if [[ -e "$dst" ]]; then
    if [[ $FORCE -eq 1 ]]; then
      backup "$dst" ".agent/$f"
      backed+=(".agent/$f")
      cp "$TPL/.agent/$f" "$dst"
      updated+=(".agent/$f")
    else
      skipped+=(".agent/${f}（已存在，用 --force 才會覆蓋）")
    fi
  else
    cp "$TPL/.agent/$f" "$dst"
    created+=(".agent/$f")
  fi
done

# --- 3) .agent/ 狀態檔與設定：只在不存在時建立，永不覆蓋 --------------------
#   config.sh 是人類校正 gate 的地方，蓋掉等於丟掉所有校正
for f in TASK.md PLAN.md STATUS.md; do
  dst="$TARGET/.agent/$f"
  if [[ -e "$dst" ]]; then
    skipped+=(".agent/${f}（既有狀態，保留）")
  else
    cp "$TPL/.agent/$f" "$dst"
    created+=(".agent/$f")
  fi
done

dst="$TARGET/.agent/config.sh"
if [[ -e "$dst" ]]; then
  skipped+=(".agent/config.sh（既有設定，保留；preset 未套用）")
else
  cp "$TPL/presets/$PRESET.sh" "$dst"
  created+=(".agent/config.sh（preset：${PRESET}）")
fi

# --- 4) CLAUDE.md / AGENTS.md：marker 區塊插入（幂等）----------------------
BEGIN="<!-- agent-handoff:begin -->"
END="<!-- agent-handoff:end -->"

upsert_block() {
  local dst="$1" block="$2"
  [[ -f "$block" ]] || return 0

  if [[ ! -e "$dst" ]]; then
    { printf '%s\n' "$BEGIN"; cat "$block"; printf '%s\n' "$END"; } > "$dst"
    created+=("$(basename "$dst")")
    return 0
  fi

  if grep -qF "$BEGIN" "$dst"; then
    awk -v b="$BEGIN" -v e="$END" -v blk="$block" '
      $0 == b { print; while ((getline line < blk) > 0) print line; close(blk); skip=1; next }
      $0 == e { skip=0 }
      !skip   { print }
    ' "$dst" > "$dst.tmp" && mv "$dst.tmp" "$dst"
    updated+=("$(basename "$dst")（區塊已更新）")
  else
    { printf '\n%s\n' "$BEGIN"; cat "$block"; printf '%s\n' "$END"; } >> "$dst"
    updated+=("$(basename "$dst")（已附加區塊）")
  fi
}

upsert_block "$TARGET/AGENTS.md" "$TPL/block-agents.md"
upsert_block "$TARGET/CLAUDE.md" "$TPL/block-claude.md"

# 把預設寫入者寫進 STATUS.md（只在新建立、且還是模板值時）
status="$TARGET/.agent/STATUS.md"
if [[ -f "$status" ]] && grep -q '^- 寫入者: pi$' "$status" && [[ "$WHO" != "pi" ]]; then
  sed -i.bak "s|^- 寫入者: pi$|- 寫入者: $WHO|" "$status" && rm -f "$status.bak"
fi

# --- 5) 報告 -----------------------------------------------------------------
echo "目標專案: $TARGET"
echo "gate preset: ${PRESET}"
echo

report() {
  local title="$1"; shift
  [[ $# -eq 0 ]] && return 0
  echo "$title"
  local item
  for item in "$@"; do echo "  - $item"; done
  echo
}

# 空陣列展開在 bash 3.2 + set -u 下會報 unbound，所以要先檢查長度
[[ ${#created[@]} -gt 0 ]] && report "建立:" "${created[@]}"
[[ ${#updated[@]} -gt 0 ]] && report "更新:" "${updated[@]}"
[[ ${#skipped[@]} -gt 0 ]] && report "略過:" "${skipped[@]}"
[[ ${#backed[@]} -gt 0 ]] && {
  report "備份:" "${backed[@]}"
  echo "（存於 .agent/BACKUPS/$STAMP/）"
  echo
}
# --- 6) 立刻跑一次驗證，證明裝得起來 ----------------------------------------
echo "跑一次驗證確認可用…"
echo
if "$TARGET/scripts/verify.sh"; then
  echo
  echo "✅ 安裝完成。下一步："
  echo "   1. 編輯 .agent/TASK.md 寫下真實需求（人類專屬）"
  echo "   2. 檢查 .agent/config.sh（建置指令、禁用寫法、out of scope）"
  echo "   3. 跑 scripts/verify-selftest.sh，證明 gate 真的會擋"
  echo "   4. 開發與驗收分給「不同家」的 LLM，各開一次，讓它們讀到 AGENTS.md / CLAUDE.md"
else
  echo
  echo "⚠️  骨架已裝好，但驗證沒通過（上面有原因）。"
  echo "   通常是工具路徑或建置設定不對 —— 檢查 .agent/config.sh。"
fi

echo
echo "ℹ️  ignore 建議（詳見 README「ignore 規則」）："
echo "   交付型：agent 檔案寫進 .git/info/exclude（不要寫進 .gitignore —— 它會被 commit）"
echo "     .agent/  scripts/verify.sh  scripts/verify-selftest.sh  scripts/handoff.sh  CLAUDE.md  AGENTS.md"
echo "   團隊共享型：協議檔進版控，只忽略 .agent/EVIDENCE/  .agent/BACKUPS/  .agent/.rev"
