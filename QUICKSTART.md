# Quickstart (5 minutes)

## 1. Prereqs

```bash
brew install ffmpeg jq oathtool imagemagick
pip install openai-whisper
```

## 2. Clone + install the skill

```bash
git clone https://github.com/Daisuke134/ai-monk-factory
cd ai-monk-factory
bash install.sh   # symlinks ~/.claude/skills/ai-monk-factory/ + runs doctor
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

## 5. Bring up the camoufox bridge

The scripts need a [`daijro/camoufox`](https://github.com/daijro/camoufox) instance reachable over a small REST API at `http://localhost:9377`. The expected endpoints are: POST `/tabs`, POST `/tabs/<id>/navigate`, POST `/tabs/<id>/click`, POST `/tabs/<id>/upload`, POST `/tabs/<id>/evaluate`, GET `/tabs/<id>/snapshot`. The easiest path:

```bash
pip install camoufox
# Then run a tiny REST wrapper of your choice that exposes the endpoints above.
# A community wrapper: https://github.com/Bin-Huang/camoufox-cli (adapt as needed)
```

You only need the bridge running; the monk scripts call it via curl.

## 6. First run

```bash
bash scripts/run-daily.sh
```

Expected:
- `RUN_DONE id=<your-script-id> tiktok=https://... ig=https://...`
- New video on your TikTok + Instagram.

## Troubleshooting

See `docs/TROUBLESHOOTING.md`.
