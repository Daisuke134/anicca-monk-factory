#!/usr/bin/env bash
# reconcile-used.sh — used.log と renders_v3 / posted.jsonl の整合性を回復
# 2026-06-04 P5: render-download 失敗で「mark 済 / mp4 無し / 未 post」 になった script を
# unused に戻すことで、 次 cron で retry されるようにする。
# Usage: bash reconcile-used.sh (= run-daily.sh の step [1] 直前に呼ぶ)
set -uo pipefail

SKILL="${MONK_SKILL_DIR:-$(cd "$(dirname "$0")/.." && pwd)}"
USED="${MONK_STATE_DIR:-$HOME/.local/share/ai-monk-factory/state}/used.log"
OUT_DIR="${MONK_OUT_DIR:-$HOME/.local/share/ai-monk-factory/renders}"
POSTED="${MONK_STATE_DIR:-$HOME/.local/share/ai-monk-factory/state}/posted.jsonl"

[ -f "$USED" ] || { echo "no used.log — skip reconcile"; exit 0; }

NEW_USED=$(mktemp)
RESTORED=0
KEPT=0
while IFS= read -r ID; do
  [ -z "$ID" ] && continue
  if [ -f "$OUT_DIR/${ID}_captioned.mp4" ] || grep -q "\"$ID\"" "$POSTED" 2>/dev/null; then
    echo "$ID" >> "$NEW_USED"
    KEPT=$((KEPT + 1))
  else
    echo "RECONCILE: $ID was marked but never posted → restoring to unused"
    RESTORED=$((RESTORED + 1))
  fi
done < "$USED"

mv "$NEW_USED" "$USED"
echo "reconcile done: kept=$KEPT restored=$RESTORED total=$((KEPT + RESTORED))"
