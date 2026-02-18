# How to Run Radar in Production

## Single Runner (openclaw)

Radar has a strict two-layer architecture:

1. **Radar Core** (oc-personal-agent-lab): fetch, aggregate, filter, render. Library only. No Telegram, no CLI.
2. **Radar Runner** (openclaw): the only place with CLI, cron, and Telegram sending.

**Do not run radar from oc-personal-agent-lab anymore.** Use openclaw only.

## Canonical Command

From the openclaw repo root:

```bash
# Real run (sends to Telegram; no dry-run)
RADAR_SEND_TG=1 \
  TELEGRAM_BOT_TOKEN=<valid> TELEGRAM_CHAT_ID=<chat_id> \
  pnpm radar run schedule test
```

For local dev without sending, use `scripts/acceptance_radar_dev.sh` (writes to out/evidence/dev/).

## Cron / CI

Point cron or CI to the **openclaw** repo only. Example:

```bash
# In crontab or CI job
cd /path/to/openclaw
RADAR_SEND_TG=1 TELEGRAM_BOT_TOKEN=... TELEGRAM_CHAT_ID=... pnpm radar run schedule test
```

## Run from Any Directory

From oc-personal-agent-lab (or any workspace package), `pnpm radar tg probe` delegates to openclaw. The script uses `pnpm -C <openclaw_path> -s radar`, so the actual execution and TG sending always happen in openclaw. Set `OPENCLAW_ROOT` if openclaw is not at the default relative path.

## Real Verification (No Human Inspection)

Round-trip verification ensures no raw HTML tags or excessive newlines appear in delivered messages. Run:

```bash
TELEGRAM_BOT_TOKEN=<token> TELEGRAM_CHAT_ID=<chat_id> \
  bash scripts/acceptance_radar_tg_roundtrip.sh
```

Required env: `TELEGRAM_BOT_TOKEN`, `TELEGRAM_CHAT_ID`. The script sets `RADAR_SEND_TG=1`, `RADAR_TG_VERIFY=1`, and `RADAR_TG_VERIFY_PAYLOAD_FALLBACK=1` (Telegram Bot API does not return the bot's own messages in getUpdates; payload fallback verifies the sent content instead).
