#!/usr/bin/env bash
# install.sh — register skill into ~/.claude/skills/ + prereq doctor
set -euo pipefail

SKILL_NAME="ai-monk-factory"
REPO_DIR="$(cd "$(dirname "$0")" && pwd)"
TARGET="$HOME/.claude/skills/$SKILL_NAME"

if [ -L "$TARGET" ] || [ -d "$TARGET" ]; then
  echo "removing existing $TARGET"
  rm -rf "$TARGET"
fi
mkdir -p "$HOME/.claude/skills"
ln -s "$REPO_DIR" "$TARGET"
echo "✓ symlinked $TARGET → $REPO_DIR"

echo
echo "=== prereq doctor ==="
miss=0
for bin in ffmpeg ffprobe jq oathtool magick; do
  if command -v "$bin" >/dev/null 2>&1; then echo "✓ $bin"; else echo "✗ $bin not found"; miss=1; fi
done
python3 -c "import whisper" 2>/dev/null && echo "✓ whisper (python)" || { echo "✗ whisper not installed (pip install openai-whisper)"; miss=1; }
[ -f "$REPO_DIR/.env" ] && echo "✓ .env present" || { echo "✗ .env missing — cp .env.example .env"; miss=1; }
[ -f "$REPO_DIR/character.yaml" ] && echo "✓ character.yaml present" || { echo "✗ character.yaml missing — cp examples/character.yaml.example character.yaml"; miss=1; }
[ -f "$REPO_DIR/bank.jsonl" ] && echo "✓ bank.jsonl present" || { echo "✗ bank.jsonl missing — cp examples/scripts/bank_en.example.jsonl bank.jsonl"; miss=1; }

curl -sf http://localhost:9377/health >/dev/null 2>&1 && echo "✓ camoufox bridge running on :9377" || { echo "✗ camoufox bridge not running on :9377 (see daijro/camoufox)"; miss=1; }

echo
[ "$miss" = "0" ] && echo "🟢 ready to run: bash scripts/run-daily.sh" || echo "🟡 install missing prereqs first"
exit "$miss"
