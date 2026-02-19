#!/usr/bin/env bash
# Radar 08:30 daily run. Invoke from cron: 30 8 * * * /path/to/scripts/radar-0830.sh
# Uses audit framework: runs/radar_daily/<YYYY-MM-DD_HHMM>/run.json, result.md, stdout.log, stderr.log
# RADAR_SKIP_SEND=1: skip Telegram send (for acceptance / dry run)
# RADAR_SEND_TG=1: send to Telegram (production)

set -e

ROOT="${OPENCLAW_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
cd "$ROOT"

# Run via audit framework (creates runs/radar_daily/<ts>/ with run.json, result.md, logs)
RADAR_SKIP_SEND="${RADAR_SKIP_SEND:-0}" RADAR_SKIP_CORE="${RADAR_SKIP_CORE:-0}" \
  RADAR_SEND_TG="${RADAR_SEND_TG:-0}" \
  pnpm -C "$ROOT" -s radar:run -- --task radar_daily

# Verify run artifact
LATEST_RUN=$(ls -td runs/radar_daily/*/ 2>/dev/null | head -n 1)
LATEST_EVIDENCE=$(ls -t out/evidence/radar/*.json 2>/dev/null | head -n 1)
if [ -n "$LATEST_RUN" ] && [ -f "${LATEST_RUN}run.json" ]; then
  echo "radar_0830_ok: run=$LATEST_RUN evidence=${LATEST_EVIDENCE:-none}"
else
  echo "radar_0830_warn: no run artifact at runs/radar_daily/"
  exit 1
fi
