#!/usr/bin/env bash
# Rotation through the prepared bank — pick the next UNUSED script (never generate new).
# Usage:
#   pick-next-script.sh next   → prints the next unused script's ID + its script text (JSON {id, script})
#   pick-next-script.sh mark <ID>   → record <ID> as used (call AFTER a successful post)
# When all 30 are used, the used log resets → rotation cycles from the top again.
set -euo pipefail
SKILL="${MONK_SKILL_DIR:-$(cd "$(dirname "$0")/.." && pwd)}"
BANK="${BANK:-$SKILL/scripts/bank_en.jsonl}"
USED="${MONK_STATE_DIR:-$HOME/.local/share/ai-monk-factory/state}/used.log"
touch "$USED"
MODE="${1:-next}"

if [ "$MODE" = "mark" ]; then
  [ -n "${2:-}" ] || { echo "usage: mark <ID>"; exit 1; }
  echo "$2" >> "$USED"; echo "marked $2 used"; exit 0
fi

# #60 防御: 手動 reconcile などで mark を忘れても、renders_v3/<id>_captioned.mp4 が
# <24h 以内に存在する script は used 扱いとして除外する。これで dup-post を構造的に防ぐ。
RENDERS_DIR="${MONK_OUT_DIR:-$HOME/.local/share/ai-monk-factory/renders}"
python3 - "$BANK" "$USED" "$RENDERS_DIR" <<'PY'
import json, sys, os, time
bank, used, renders = sys.argv[1], sys.argv[2], sys.argv[3]
ids=[]; rec={}
for line in open(bank):
    line=line.strip()
    if not line: continue
    o=json.loads(line); ids.append(o['id']); rec[o['id']]=o
usedset=set(x.strip() for x in open(used) if x.strip())
# defense-in-depth: any captioned mp4 with mtime < 24h is treated as used
now=time.time()
if os.path.isdir(renders):
    for fn in os.listdir(renders):
        if not fn.endswith('_captioned.mp4'): continue
        full=os.path.join(renders, fn)
        try: mt=os.path.getmtime(full)
        except OSError: continue
        if now - mt < 86400:
            sid=fn[:-len('_captioned.mp4')]
            usedset.add(sid)
nxt=next((i for i in ids if i not in usedset), None)
if nxt is None:           # all used (or all rendered <24h) → reset rotation
    open(used,'w').close(); nxt=ids[0]
o=rec[nxt]
print(json.dumps({"id":nxt,"track":o.get("track"),"script":o.get("script","")}))
PY
