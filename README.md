# ai-monk-factory

> Daily AI monk videos on TikTok + Instagram, end-to-end automated.
> Inspired by [@yangmun2](https://www.tiktok.com/@yangmun2) and [@shalevhvs](https://x.com/shalevhvs/status/2042242260784537736).

## What it does

Every cron run, this skill:

1. Picks the next unused script from your bank of 30.
2. Renders it as a talking-head 9:16 video using HeyGen (with your locked face + voice).
3. Burns word-synced captions (Yang Mun style: 2-word UPPERCASE chunks, one yellow keyword).
4. Posts to TikTok (browser upload via camofox) + Instagram (Postiz API).
5. Reports the live URLs to Slack #metrics.

You set up the locked face + voice + 30-script bank **once**, then the rotation runs forever.

## Cost

| Service | Monthly cost |
|---|---|
| HeyGen Creator | $24 |
| ElevenLabs Starter | $5 |
| Postiz (self-host) | $0 |
| Total | **~$30/mo** |

> **Don't use HeyGen's REST API.** It costs ~$20 per video. We use the HeyGen Web UI (driven by [camoufox](https://github.com/daijro/camoufox) — anti-detect browser) so you stay in the Creator plan's flat fee.

## Quickstart

See `QUICKSTART.md` (5 minutes).

## Prereqs

- macOS (tested) or Linux with brew + python 3.10+
- `brew install ffmpeg jq oathtool imagemagick`
- `pip install openai-whisper`
- HeyGen account + ElevenLabs voice + Postiz integration
- A camoufox bridge running at `http://localhost:9377` (we drive [`daijro/camoufox`](https://github.com/daijro/camoufox) via a thin REST wrapper; you can use [`Bin-Huang/camoufox-cli`](https://github.com/Bin-Huang/camoufox-cli) or roll your own — the scripts only need POST `/tabs`, `/click`, `/upload`, `/evaluate` endpoints)

## Architecture

```
cron (0 8,14,21 * * * JST)
   │
   ▼
run-daily.sh
   ├── ensure HeyGen login (camofox)
   ├── reconcile used.log (P5)
   ├── pick next script (rotation)
   ├── render-submit (camofox + HeyGen Video Agent UI)
   ├── render-download (poll gmail for "Your Video is Ready!" up to 60min)
   ├── quality gate (whisper >=70% words)
   ├── burn captions (whisper word-timestamp + ffmpeg ass)
   ├── gen unique caption
   ├── post TikTok (camofox + tiktok.com/upload)
   ├── post IG (Postiz API)
   ├── mark used (only if >=1 platform success)
   └── report to Slack

parallel (0 */2 * * * JST): resume-render.sh
   └── recover any project whose download timed out
```

## Inspiration + credits

- @yangmun2 (TikTok) — the original Yang Mun monk format
- @shalevhvs (X) — system description
- @maboroshi_app — Mau, for the "clone proven viral content" philosophy

## License

MIT
