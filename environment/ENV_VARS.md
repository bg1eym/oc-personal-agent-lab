# Environment Variables (must match scripts)

## Telegram (real send)

| Variable             | Description                                                                                             |
| -------------------- | ------------------------------------------------------------------------------------------------------- |
| `TELEGRAM_BOT_TOKEN` | Bot token (format: `digit_id:secret`, min 30 chars after colon). Also: `TG_BOT_TOKEN`, `RADAR_TG_TOKEN` |
| `TELEGRAM_CHAT_ID`   | Target chat ID. Also: `TG_CHAT_ID`, `RADAR_TG_CHAT_ID`                                                  |
| `RADAR_SEND_TG=1`    | When set with token/chat_id, radar sends to Telegram. Required for real evidence.                       |

## Acceptance / workflow

| Variable                  | Description                                                                               |
| ------------------------- | ----------------------------------------------------------------------------------------- |
| `ACCEPTANCE_SKIP_TG=1`    | Local debug only. Skips TG send; uses radar evidence for gates. **Forbidden in CI/cron.** |
| `ACCEPTANCE_NO_NETWORK=1` | Local only. Skips network-dependent steps. **Forbidden in CI/cron.**                      |
| `CI=1`                    | Set by CI. Triggers `ci_guard.sh`: requires token + `RADAR_SEND_TG=1` or FAIL.            |
| `CRON=1`                  | Set by cron. Same as `CI=1` for evidence requirements.                                    |

## Radar

| Variable            | Description                                                                             |
| ------------------- | --------------------------------------------------------------------------------------- |
| `RADAR_SKIP_CORE=1` | Use placeholder radar (no oc-personal-agent-lab). For fast local runs.                  |
| `RADAR_SKIP_SEND=1` | Skip Telegram send even if `RADAR_SEND_TG=1`. For dry-run.                              |
| `CAPTURE_TG_RAW=1`  | When set during send, writes raw Telegram API response to `out/evidence/telegram/raw/`. |
