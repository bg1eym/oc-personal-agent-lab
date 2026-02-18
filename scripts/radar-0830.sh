#!/usr/bin/env bash
# Radar 08:30 daily run. Invoke from cron: 30 8 * * * /path/to/scripts/radar-0830.sh
# Produces evidence at out/evidence/radar/<run_id>.json
# RADAR_SKIP_SEND=1: skip Telegram send (for acceptance / dry run)

set -e

ROOT="${OPENCLAW_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
cd "$ROOT"

# Run radar schedule test (uses oc-personal-agent-lab when available)
# RADAR_SKIP_CORE=1 for fast/acceptance run; RADAR_SKIP_SEND=1 to skip TG; RADAR_SEND_TG=1 to send
RADAR_SKIP_SEND="${RADAR_SKIP_SEND:-0}" RADAR_SKIP_CORE="${RADAR_SKIP_CORE:-0}" pnpm -C "$ROOT" -s radar schedule test

# Evidence written to out/evidence/radar/<run_id>.json
LATEST=$(ls -t out/evidence/radar/*.json 2>/dev/null | head -n 1)
if [ -n "$LATEST" ]; then
  echo "radar_0830_ok: evidence=$LATEST"
else
  echo "radar_0830_warn: no evidence file"
  exit 1
fi
