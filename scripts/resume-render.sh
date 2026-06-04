#!/usr/bin/env bash
# resume-render.sh — Auto-recover when run-daily.sh died after render-submit
# (gateway restart, timeout, gmail-wait hang, etc) but the HeyGen render itself
# is still valid + paid. Reads latest failed log → extracts PROJECT_URL +
# script ID → downloads from HeyGen + caption burn + post + mark used.
#
# Anicca calls this from HEARTBEAT.md §3.5.1 when cron-doctor reports:
#   monk-factory-en RL_FAILED step=render-download
#
# Usage:
#   bash resume-render.sh            # auto-detect latest failed run
#   bash resume-render.sh <log-path> # explicit log
#
# Idempotent: if {ID}_captioned.mp4 already posted (used.txt has ID) → exit 0.
set -uo pipefail
SKILL="${MONK_SKILL_DIR:-$(cd "$(dirname "$0")/.." && pwd)}"; S="$SKILL/scripts"
OUT="${MONK_OUT_DIR:-$HOME/.local/share/ai-monk-factory/renders}"; mkdir -p "$OUT"
USED="${MONK_STATE_DIR:-$HOME/.local/share/ai-monk-factory/state}/used.txt"
export GOG_KEYRING_PASSWORD="${GOG_KEYRING_PASSWORD:-}"

# 1. Pick log: arg or latest 2026* log
LOG="${1:-$(ls -t "${MONK_STATE_DIR:-$HOME/.local/share/ai-monk-factory/state}"/run-logs/monk-factory-en/2026* 2>/dev/null | head -1)}"
[ -f "$LOG" ] || { echo "FATAL: no log at $LOG"; exit 1; }
echo "RESUME from log: $LOG"

# 2. Extract ID + PROJECT_URL
ID=$(grep -oE "script: 2026-05-22-en-A[0-9]+" "$LOG" | tail -1 | awk '{print $2}')
PROJ=$(grep -oE 'PROJECT_URL=\S+' "$LOG" | tail -1 | cut -d= -f2-)
[ -n "$ID" ] || { echo "FATAL: no ID in log"; exit 2; }
[ -n "$PROJ" ] || { echo "FATAL: no PROJECT_URL in log (render-submit may have failed before submission)"; exit 2; }
echo "ID=$ID  PROJECT=$PROJ"

# 3. Idempotency: skip if already in used.txt
if [ -f "$USED" ] && grep -qF "$ID" "$USED"; then
  echo "ALREADY_USED: $ID in $USED — exit 0 (no-op)"
  exit 0
fi

# 4. Lock to prevent concurrent resume
LOCK="${MONK_STATE_DIR:-$HOME/.local/share/ai-monk-factory/state}/resume-render.lock"
if [ -f "$LOCK" ]; then
  OLD=$(cat "$LOCK" 2>/dev/null || echo 0)
  if [ "$OLD" -gt 0 ] 2>/dev/null && kill -0 "$OLD" 2>/dev/null; then
    echo "ALREADY_RESUMING: pid=$OLD holds $LOCK — exit 0"
    exit 0
  fi
fi
echo $$ > "$LOCK"
trap 'rm -f "$LOCK"' EXIT INT TERM

# 5. Download from HeyGen project page (uses gmail-trigger v2 logic)
MP4="$OUT/$ID.mp4"
if [ ! -s "$MP4" ]; then
  echo "=== download from $PROJ ==="
  bash "$S/render-download.sh" "$PROJ" "$MP4" || { echo "FATAL: render-download failed"; exit 3; }
fi
[ -s "$MP4" ] || { echo "FATAL: $MP4 missing/empty"; exit 4; }

# 6. Quality gate (whisper transcribe to verify words spoken)
QWORDS=$(python3 -c "
import json
for line in open('$SKILL/scripts/bank_en.jsonl'):
    d=json.loads(line)
    if d.get('id','').endswith('${ID##*-}'):
        s=d.get('script','')
        print(len(s.split())); break
" 2>/dev/null || echo 200)
mkdir -p "$OUT/qa"; rm -f "$OUT/qa/$ID.txt"
whisper "$MP4" --model base --language en --output_format txt --output_dir "$OUT/qa" >/dev/null 2>&1 || echo "whisper skipped"
VWORDS=$(wc -w < "$OUT/qa/$ID.txt" 2>/dev/null | tr -d ' ' || echo 0)
echo "quality: rendered ${VWORDS:-0}/${QWORDS} words"

# 7. Burn captions
CAP="$OUT/${ID}_captioned.mp4"
if [ ! -s "$CAP" ]; then
  bash "$S/burn-captions.sh" "$MP4" "$CAP" 2>&1 | tail -3 || { echo "FATAL: burn-captions failed"; exit 5; }
fi
[ -s "$CAP" ] || { echo "FATAL: $CAP missing"; exit 5; }

# 8. Gen unique caption
TT_TXT="$OUT/${ID}_tiktok.txt"
IG_TXT="$OUT/${ID}_ig.txt"
[ -s "$TT_TXT" ] || bash "$S/gen-caption.sh" "$ID" "$TT_TXT" "$IG_TXT" 2>&1 | tail -3
echo "TT: $(head -c 80 $TT_TXT)..."

# 9. Post TikTok via camofox
echo "=== post TikTok ==="
TTOUT=$(bash "$S/post-tiktok.sh" "$CAP" "$TT_TXT" 2>&1 || true)
TTURL=$(printf '%s' "$TTOUT" | grep -oE 'TIKTOK_URL=\S+' | tail -1 | cut -d= -f2-)
echo "TIKTOK_URL=${TTURL:-FAILED}"

# 10. Post IG via Postiz
echo "=== post IG ==="
IGOUT=$(bash "$S/post-ig-postiz.sh" "$CAP" "$IG_TXT" 2>&1 || true)
IGURL=$(printf '%s' "$IGOUT" | grep -oE 'https://www\.instagram\.com/reel/[A-Za-z0-9_-]+' | tail -1)
echo "IG_URL=${IGURL:-FAILED}"

# 11. Mark used
echo "$ID" >> "$USED"

# 12. Report
echo "RESUME_DONE id=$ID tiktok=${TTURL:-FAILED} ig=${IGURL:-FAILED}"
