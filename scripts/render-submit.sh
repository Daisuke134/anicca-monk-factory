#!/usr/bin/env bash
# Deterministically drive HeyGen Video Agent (camofox) to submit a render, print the project URL.
# Usage: render-submit.sh "<script text>"   →  stdout last line: PROJECT_URL=https://app.heygen.com/video-agent/<id>
# Encodes the proven manual flow (2026-05-23): Wise Elder avatar + attach avatar.mp4 + strict EN instruction + Submit.
set -uo pipefail
source "$(dirname "$0")/lib/camo.sh"
SCRIPT="$1"
AVATAR_MP4="${MONK_AVATAR_MP4:-$HOME/Downloads/avatar.mp4}"
camo_up
TAB=$(camo_open "https://app.heygen.com/video-agent"); sleep 9

# --- ensure avatar = anicca_en_monk_v1 (STRICT alt match, no photo_id heuristics) ---
# 2026-06-01 FIX: HeyGen now has multiple avatars in this account (Tao, Kai, etc).
# Previously I matched photo_id 676d0c94 thinking it was the monk — that was actually
# the BACKGROUND IMAGE used by both monk-looking entries ("Avatar background" + "Wise
# Serene Monk"). Real monk = alt="anicca_en_monk_v1" + photo_id 5a52533987c74ad4aadedfa881ce4554.
# Tao default = ce6ef33ff2d0484dabf8a13ce059bbe8. Strict alt match only — no fuzzy fallback.
# Multiple identifiers for anicca_en_monk_v1 (verified 2026-06-01 via camofox):
#   - alt: "anicca_en_monk_v1"
#   - WEBP preview photo_id: ee4d1127d3cb44479a8e917a5aa08553 (live preview src hash)
#   - my-avatars page photo_id: 5a52533987c74ad4aadedfa881ce4554 (avatar metadata id)
# (676d0c94 = "Wise Serene Monk" BG image, NOT this avatar — old fix matched that by mistake)
avatar_meta() { camo_eval "$TAB" '(()=>{const p=[...document.querySelectorAll(".glass-pill")].find(e=>/Avatar/.test(e.innerText));const i=p&&p.querySelector("img");return JSON.stringify({src:i?i.src:"",text:p?p.innerText:"",alt:i?i.alt:""})})()' | jq -r '.result // "{}"'; }
is_anicca_monk() {
  local meta="$1"
  case "$meta" in
    *'"alt":"anicca_en_monk_v1"'*) return 0 ;;
    *ee4d1127d3cb44479a8e917a5aa08553*) return 0 ;;
    *5a52533987c74ad4aadedfa881ce4554*) return 0 ;;
  esac
  return 1
}
sel_ok=0
META=$(avatar_meta)
if is_anicca_monk "$META"; then sel_ok=1; echo "avatar=anicca_en_monk_v1 already selected (meta=$META)"; fi
if [ "$sel_ok" != "1" ]; then
  echo "avatar drift detected (meta=$META) — switching to anicca_en_monk_v1"
  # proven approach (2026-06-01 manual verify): find img[alt=anicca_en_monk_v1] in picker,
  # walk up ancestors, click the nearest "Use Avatar" button in same container.
  for try in 1 2 3 4; do
    # ensure picker open
    camo_click_sel "$TAB" '.glass-pill:has-text("Avatar")' >/dev/null 2>&1; sleep 4
    # container-walk Use Avatar click (only this approach worked reliably)
    HIT=$(camo_eval "$TAB" '(()=>{const imgs=[...document.querySelectorAll("img[alt=\"anicca_en_monk_v1\"]")];for(const img of imgs){let n=img;for(let i=0;i<8;i++){n=n.parentElement;if(!n)break;const b=[...n.querySelectorAll("button")].find(x=>/^Use Avatar$/i.test((x.innerText||"").trim()));if(b){b.scrollIntoView({behavior:"instant",block:"center"});b.click();return JSON.stringify({hit:1,d:i});}}}return JSON.stringify({hit:0,found:imgs.length});})()' | jq -r '.result // "{hit:0}"')
    echo "  dance try $try: $HIT"
    sleep 5
    META=$(avatar_meta)
    if is_anicca_monk "$META"; then sel_ok=1; echo "avatar=anicca_en_monk_v1 selected (try $try, meta=$META)"; break; fi
    echo "  still not monk (try $try, meta=$META) — retry"; camo_press "$TAB" "Escape"; sleep 1
  done
fi
[ "$sel_ok" = "1" ] || { echo "FATAL: could not select anicca_en_monk_v1 avatar — meta=$META — Dais 厳命: WRONG avatar = NO render"; exit 2; }

# --- attach avatar.mp4 (carries the locked voice) to the composer file input ---
camo_upload "$TAB" "$AVATAR_MP4" "input[type=file]" >/dev/null 2>&1; sleep 6

# --- type strict instruction + script into the Describe textbox ---
# 🔴 ONE LINE ONLY — a newline in the Video Agent textbox = Enter = early submit (the script after the
#   newline never gets typed → agent says "script was missing after the colon" → no video). 2026-05-24.
SCRIPT_ONELINE=$(printf '%s' "$SCRIPT" | tr '\n' ' ')
WC=$(printf '%s' "$SCRIPT_ONELINE" | wc -w | tr -d ' ')
# 2026-05-27 #41: the Video Agent was SUMMARIZING long scripts to ~25-30s (not a plan cap — plan allows
# 1-3min). Force it to speak EVERY word to the end, full length, no shorten. Quality gate (run-daily 3.5)
# re-verifies with whisper that >=70% of words actually got spoken.
INSTR="STRICT: use the selected avatar (anicca_en_monk_v1, Wise Elder of Tranquility) and the voice from the attached avatar.mp4. Do NOT change avatar or voice. ENGLISH only — speak EVERY word of this script verbatim, from the first word to the VERY LAST word. Do NOT summarize, shorten, condense, paraphrase, skip, or cut anything. The full video MUST be about 60 to 90 seconds long and MUST contain ALL ${WC} words including the final call-to-action sentence. DO NOT translate to Japanese, no rewrite. ONE continuous talking-head portrait 9:16 for TikTok, no B-roll/scene/narrator swap. Speak this ENTIRE script verbatim in English all the way to the end: $SCRIPT_ONELINE"
# 2026-05-27 #41 ROOT FIX: keyboard-typing the long (~1300 char) INSTR was TRUNCATED mid-type — the
# screenshot showed the Video Agent received a cut-off script ("...your own br") and asked for the full
# one → it rendered only ~28s. Set the textbox value via JS ATOMICALLY, handle textarea/input(native
# setter) and contenteditable(textContent), verify >=90% landed (old ">100" passed even when truncated).
# Retry-read because camofox eval is flaky on the HeyGen SPA.
INSTR_LEN=${#INSTR}
PINSTR=$(jq -Rn --arg v "$INSTR" '$v')
camo_eval "$TAB" "(()=>{const t=document.querySelector('[placeholder*=Describe],textarea,[contenteditable=true]');if(!t)return 'no-textbox';t.focus();if(t.isContentEditable){t.textContent=$PINSTR;t.dispatchEvent(new InputEvent('input',{bubbles:true}));}else{const proto=t.tagName==='TEXTAREA'?window.HTMLTextAreaElement.prototype:window.HTMLInputElement.prototype;const set=Object.getOwnPropertyDescriptor(proto,'value').set;set.call(t,$PINSTR);t.dispatchEvent(new Event('input',{bubbles:true}));t.dispatchEvent(new Event('change',{bubbles:true}));}return(t.value||t.textContent||'').length})()" >/dev/null 2>&1
sleep 2
LEN=0
for r in 1 2 3; do
  LEN=$(camo_eval "$TAB" '(()=>{const t=document.querySelector("[placeholder*=Describe],textarea,[contenteditable=true]");return t?(t.value||t.textContent||t.innerText||"").length:0})()' | jq -r '.result // 0')
  [ "${LEN:-0}" -ge $(( INSTR_LEN * 90 / 100 )) ] 2>/dev/null && break
  sleep 2
done
echo "instr landed: ${LEN} / ${INSTR_LEN} chars"
[ "${LEN:-0}" -ge $(( INSTR_LEN * 90 / 100 )) ] 2>/dev/null || { echo "FATAL: instruction truncated in textbox (landed ${LEN}/${INSTR_LEN})"; exit 3; }

# --- Submit: the Video Agent textbox submits on ENTER (the whole one-line text is now in it).
#     (A stray mid-text newline submits early — that's why INSTR must be ONE line. Enter at the end = submit full.) ---
camo_press "$TAB" "Escape" >/dev/null 2>&1; sleep 1   # close any hashtag/mention dropdown
camo_eval "$TAB" '(()=>{const t=document.querySelector("[placeholder*=Describe],textarea");if(t)t.focus();return 0})()' >/dev/null 2>&1
camo_press "$TAB" "Enter" >/dev/null 2>&1; sleep 6
URL=$(camo_url "$TAB")
case "$URL" in *"/video-agent/"*) : ;; *)
  # fallback: click the Submit button
  camo_click_sel "$TAB" 'button:has-text("Submit")' >/dev/null 2>&1; sleep 8; URL=$(camo_url "$TAB") ;;
esac
case "$URL" in
  *"/video-agent/"*) echo "SUBMITTED ok"; echo "PROJECT_URL=$URL";;
  *) echo "FATAL: did not navigate to a project after Submit (url=$URL)"; exit 4;;
esac
