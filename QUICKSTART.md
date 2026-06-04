# Quickstart (5 minutes)

## 1. Prereqs

```bash
brew install ffmpeg jq oathtool imagemagick
pip install openai-whisper
```

## 2. Clone + install the skill

```bash
git clone https://github.com/Daisuke134/anicca-monk-factory
cd anicca-monk-factory
bash install.sh   # symlinks ~/.claude/skills/anicca-monk-factory/ + runs doctor
```

## 3. Set credentials

```bash
cp .env.example .env
$EDITOR .env   # fill HEYGEN_*, ELEVENLABS_*, POSTIZ_*, GOOGLE_LOGIN_EMAIL
```

## 4. Define your character

```bash
cp examples/character.yaml.example character.yaml
$EDITOR character.yaml   # name, voice IDs, face JPEG path, HeyGen avatar
cp examples/scripts/bank_en.example.jsonl bank.jsonl
# Edit bank.jsonl — at least 1 script (75-120s text, T1 body/wellness or T2 mind/suffering)
```

## 5. Bring up camofox-browser

```bash
# In another terminal:
git clone https://github.com/Daisuke134/camofox-browser
cd camofox-browser && bash scripts/start.sh   # listens on :9377
```

## 6. First run

```bash
bash scripts/run-daily.sh
```

Expected:
- `RUN_DONE id=<your-script-id> tiktok=https://... ig=https://...`
- New video on your TikTok + Instagram.

## Troubleshooting

See `docs/TROUBLESHOOTING.md`.
