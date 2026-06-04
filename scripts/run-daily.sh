#!/usr/bin/env bash
# ONE pipeline the cron runs end-to-end. Pure scripts → the cron agent just calls `bash run-daily.sh`
# (no fragile agent-drives-camofox steps, no per-step LLM, so it can't stall mid-way).
# login → rotate next script → render-submit (camofox) → render-download → burn captions →
# gen unique caption → post TikTok (browser) → post IG (Postiz) → mark used → Slack #metrics report.
set -uo pipefail
SKILL="${MONK_SKILL_DIR:-$(cd "$(dirname "$0")/.." && pwd)}"; S="$SKILL/scripts"
OUT="${MONK_OUT_DIR:-$HOME/.local/share/ai-monk-factory/renders}"; mkdir -p "$OUT"
export GOG_KEYRING_PASSWORD="${GOG_KEYRING_PASSWORD:-}"

# 2026-06-01 mutex: prevent concurrent monk-factory-en runs. macOS doesn't ship
# `flock` so use PID-file based mutex with stale-pid detection.
LOCK_DIR="${MONK_STATE_DIR:-$HOME/.local/share/ai-monk-factory/state}"
LOCK="$LOCK_DIR/monk-factory-en.lock"
mkdir -p "$LOCK_DIR"
if [ -f "$LOCK" ]; then
  OLD_PID=$(cat "$LOCK" 2>/dev/null || echo 0)
  LOCK_AGE=$(( $(date +%s) - $(stat -f %m "$LOCK" 2>/dev/null || echo 0) ))
  if [ "$LOCK_AGE" -gt 7200 ]; then
    # 2026-06-04 P4: 2h 超は強制 stale 扱い (long-running run-daily を超える時間)
    echo "lock older than 2h (age=${LOCK_AGE}s, pid=$OLD_PID) — forcing stale clear"
    rm -f "$LOCK"
  elif [ "$OLD_PID" -gt 0 ] 2>/dev/null && kill -0 "$OLD_PID" 2>/dev/null; then
    echo "ALREADY_RUNNING: pid=$OLD_PID holds $LOCK — exit 75 (transient)"
    exit 75
  else
    # stale lock from killed process — clear it
    echo "stale lock (pid=$OLD_PID not alive) — cleaning"
  fi
fi
echo $$ > "$LOCK"
trap 'rm -f "$LOCK"' EXIT INT TERM

ID=""
# Optional: source a run-logger.sh if present for trace-id log + span-logs support.
# rl_fail, rl_step, rl_done are no-ops if run-logger.sh is not available.
if [ -f "${MONK_SKILL_DIR:-$SKILL}/scripts/lib/run-logger.sh" ]; then
  source "${MONK_SKILL_DIR:-$SKILL}/scripts/lib/run-logger.sh" "monk-factory-en"
else
  rl_fail() { echo "FAIL step=$1 reason=$2" >&2; exit 1; }
  rl_step()  { echo "STEP $1"; }
  rl_done()  { echo "RUN_LOGGER_DONE"; }
  RL_LOG="/dev/null"
fi
LOG="$RL_LOG"
fail(){ rl_fail "$1" "${ID:+($ID) }$2"; }   # delegate to run-logger (quotes WHY to #metrics + cron.failed event)

echo "=== [0] ensure HeyGen login ==="
bash "$S/ensure-heygen-login.sh" || fail login "ensure-heygen-login.sh failed"

echo "=== [0.5] reconcile used.log (P5) ==="
bash "$S/reconcile-used.sh" || true   # reconcile failure should not block run

echo "=== [1] pick next script (rotation) ==="
J=$(bash "$S/pick-next-script.sh" next) || fail pick "pick-next failed"
ID=$(printf '%s' "$J" | jq -r .id); SCRIPT=$(printf '%s' "$J" | jq -r .script)
[ -n "$ID" ] && [ "$ID" != "null" ] || fail pick "no script id"
echo "script: $ID"

rl_step "render-submit"   # camofox HeyGen
# Capture render-submit's FULL output to a span-log (was: $(...|grep) which swallowed the
# FATAL reason — the A06 "no PROJECT_URL" bug. Now the WHY lands in the run-log + Slack). W1.
bash "$S/render-submit.sh" "$SCRIPT" > "$OUT/$ID.render-submit.log" 2>&1; rs_rc=$?
cat "$OUT/$ID.render-submit.log"
PURL=$(grep '^PROJECT_URL=' "$OUT/$ID.render-submit.log" | cut -d= -f2-)
[ -n "$PURL" ] || fail render-submit "no PROJECT_URL (rc=$rs_rc) — $(tail -n 8 "$OUT/$ID.render-submit.log" | tr '\n' '|')"
echo "project: $PURL"
# 2026-06-04 P2: 旧 #41 rotation fix は render-download 失敗時の script 喪失を起こした。
# Mark は post 成功直後に移動 (step 7 の後)。 全 platform fail 時は次 cron で同 script を retry。

echo "=== [3] render-download (poll /evaluate until mp4) ==="
bash "$S/render-download.sh" "$PURL" "$OUT/$ID.mp4" || fail render-download "$PURL"

echo "=== [3.5] quality gate: verify FULL script rendered (not truncated by Video Agent) ==="
# #41: HeyGen Video Agent sometimes summarizes long scripts to ~25-30s. whisper the render and require
# >=70% of the script's words actually spoken; else FAIL (do not post a truncated/incomplete video).
QWORDS=$(printf '%s' "$SCRIPT" | wc -w | tr -d ' ')
mkdir -p "$OUT/qa"; rm -f "$OUT/qa/$ID.txt"
whisper "$OUT/$ID.mp4" --model base --language en --output_format txt --output_dir "$OUT/qa" >/dev/null 2>&1 || true
VWORDS=$(wc -w < "$OUT/qa/$ID.txt" 2>/dev/null | tr -d ' ' || echo 0); VWORDS=${VWORDS:-0}
PCT=$(( VWORDS * 100 / ( QWORDS > 0 ? QWORDS : 1 ) ))
echo "quality: rendered ${VWORDS}/${QWORDS} words (${PCT}%)"
[ "$PCT" -ge 70 ] 2>/dev/null || fail quality "video TRUNCATED: only ${VWORDS}/${QWORDS} words (${PCT}%) — HeyGen shortened the script; strengthen render-submit INSTR / re-render"

echo "=== [4] burn captions ==="
bash "$S/burn-captions.sh" "$OUT/$ID.mp4" "$OUT/${ID}_captioned.mp4" || fail burn "burn-captions failed"

echo "=== [5] gen unique caption ==="
bash "$S/gen-caption.sh" "$ID" "$OUT/${ID}_tiktok.txt" "$OUT/${ID}_ig.txt" || fail caption "gen-caption failed"

echo "=== [6] post TikTok (browser) ==="
TTOUT=$(bash "$S/post-tiktok.sh" "$OUT/${ID}_captioned.mp4" "$OUT/${ID}_tiktok.txt" 2>&1 || true)
echo "$TTOUT" | tail -6
TTURL=$(printf '%s' "$TTOUT" | grep -oE 'TIKTOK_URL=\S+' | tail -1 | cut -d= -f2-)

echo "=== [7] post IG (Postiz) ==="
IGOUT=$(bash "$S/post-ig-postiz.sh" "$OUT/${ID}_captioned.mp4" "$OUT/${ID}_ig.txt" 2>&1 || true)
echo "$IGOUT" | tail -4
IGURL=$(printf '%s' "$IGOUT" | grep -oE 'https://www\.instagram\.com/reel/[A-Za-z0-9_-]+' | tail -1)

# 2026-06-04 P2: 1 platform でも post 成功なら mark、 全 fail なら次 cron で retry
if [ -n "$TTURL" ] || [ -n "$IGURL" ]; then
  bash "$S/pick-next-script.sh" mark "$ID" >/dev/null 2>&1 || true
  echo "MARKED_USED: $ID (>=1 platform success)"
else
  echo "ALL_PLATFORMS_FAILED — script $ID kept unused for retry"
fi

echo "=== [8] report ==="
bash "$S/report-slack.sh" "🧎 Monk Factory $ID DONE — TikTok=${TTURL:-FAILED} | IG=${IGURL:-FAILED}"
echo "RUN_DONE id=$ID tiktok=${TTURL:-FAILED} ig=${IGURL:-FAILED}"
rl_done   # W1: mark clean finish so the EXIT trap stays quiet (no false cron.halted)
