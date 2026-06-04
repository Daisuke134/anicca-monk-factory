#!/usr/bin/env bash
# Poll a HeyGen Video Agent project until the rendered mp4 is ready, then download it.
# Usage: render-download.sh <project_url_or_id> <out.mp4>
#
# HeyGen が完成すると Gmail ($GOOGLE_LOGIN_EMAIL) に
# "Your Video is Ready!" mail を送る → mail = canonical signal。
# polling /evaluate は HeyGen UI 変更で壊れる (今日 RENDER_TIMEOUT した実例)。
# mail wait → 開いて <video> src grab → download。
set -uo pipefail
source "$(dirname "$0")/lib/camo.sh"
PROJ="$1"; OUT="$2"
case "$PROJ" in http*) URL="$PROJ";; *) URL="https://app.heygen.com/video-agent/$PROJ";; esac

# --- step 1: wait for HeyGen ready-email NEWER than script start ---
# 2026-06-01 fix: was filtering newer_than:25m which catches mails from previous
# renders (A16/A22 leftovers) → false-positive trigger before THIS project rendered.
# Now: record script start, wait minimum 5min before first check (HeyGen never finishes
# in <5min), then check for mails newer than start_ts.
SKILL_DIR="${MONK_SKILL_DIR:-$(cd "$(dirname "$0")/.." && pwd)}"
[ -f "$SKILL_DIR/.env" ] && set -a && source "$SKILL_DIR/.env" && set +a || true
: "${GOG_ACCOUNT:?GOG_ACCOUNT not set in .env}"
START_TS=$(date +%s)
TIMEOUT_MIN="${HEYGEN_MAIL_TIMEOUT_MIN:-60}"
[ "$TIMEOUT_MIN" -lt 6 ] && TIMEOUT_MIN=6   # min 6: sleep 300 + at least 1 poll
POLL_ITER=$(( TIMEOUT_MIN - 5 ))
echo "MAIL_WAIT_START ts=$START_TS — minimum 5min before first check, total timeout ${TIMEOUT_MIN}min"
sleep 300  # 5 min — render takes 5-10 min, so this is safe lower bound

MAIL_READY=0
for i in $(seq 1 "$POLL_ITER"); do  # poll up to (TIMEOUT_MIN - 5) iterations × 60s
  ELAPSED_MIN=$(( ($(date +%s) - START_TS) / 60 + 1 ))  # +1 to round up
  if gog gmail search "from:heygen.com newer_than:${ELAPSED_MIN}m" --account "$GOG_ACCOUNT" --max 5 --json 2>/dev/null \
     | python3 -c "
import json, sys
try:
    d=json.load(sys.stdin); msgs=d if isinstance(d,list) else d.get('messages',d.get('threads',[]))
    for m in (msgs if isinstance(msgs,list) else [])[:5]:
        sub=str(m.get('subject', m.get('snippet','')))
        if 'video is ready' in sub.lower() or 'is ready' in sub.lower():
            sys.exit(0)
    sys.exit(1)
except: sys.exit(1)
"; then
    MAIL_READY=1
    echo "MAIL_READY (poll $i, ~$((($(date +%s) - START_TS)))s elapsed, filter newer_than:${ELAPSED_MIN}m): HeyGen mail detected"
    break
  fi
  sleep 60
done
[ "$MAIL_READY" = "1" ] || { echo "RENDER_TIMEOUT: no HeyGen ready-mail after ${TIMEOUT_MIN} min on $URL"; exit 1; }

# --- step 2: open project + grab longest <video> src (the assembled render) ---
TAB=$(camo_open "$URL"); sleep 15
for j in 1 2 3 4 5 6; do
  SRC=$(camo_eval "$TAB" '(()=>{const vs=[...document.querySelectorAll("video")].map(v=>({s:v.src||v.currentSrc||"",d:v.duration||0})).filter(v=>v.s&&/files2?\.heygen\.ai|resource2?\.heygen|heygen-resources-prod\.s3/.test(v.s));if(!vs.length)return"";vs.sort((a,b)=>b.d-a.d);return vs[0].d>=12?vs[0].s:"";})()' 2>/dev/null | jq -r '.result // ""')
  if [ -n "$SRC" ] && [ "$SRC" != "null" ]; then
    echo "RENDER_VIDEO_FOUND (try $j): $(echo "$SRC" | head -c 120)..."
    curl -sSL "$SRC" -o "$OUT"
    DUR=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$OUT" 2>/dev/null | cut -d. -f1)
    if [ -s "$OUT" ] && [ "${DUR:-0}" -ge 10 ] 2>/dev/null; then
      WH=$(ffprobe -v error -show_entries stream=width,height -of csv=p=0:s=x "$OUT" 2>/dev/null | head -1)
      echo "DOWNLOAD_OK $OUT (${DUR}s ${WH})"
      camo_nav "$TAB" "about:blank" >/dev/null 2>&1; exit 0
    fi
    echo "got ${DUR:-?}s clip — too short, retry..."
  fi
  sleep 30
done
echo "RENDER_DOWNLOAD_FAILED: mail said ready but couldn't grab <video> src on $URL"
exit 2
