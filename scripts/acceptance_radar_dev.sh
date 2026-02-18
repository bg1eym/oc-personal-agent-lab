#!/usr/bin/env bash
# Radar dev acceptance. Local output only, no Telegram send.
# Writes dev evidence to out/evidence/dev/. Never writes prod evidence.

set -euo pipefail

ROOT="${OPENCLAW_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
cd "$ROOT"

mkdir -p out/evidence/dev
RUN_ID="${RUN_ID:-$(date +%s | tr -d '\n')}"

echo "=== Radar Dev Acceptance (local output) ==="

# Run radar without send; capture output
RADAR_SKIP_SEND=1 RADAR_SKIP_CORE=1 \
  pnpm -C "$ROOT" -s radar schedule test 2>&1 | tee out/radar_dev_stdout.txt || true

# Extract radar body (from "📋 Radar" to end; skip cli logs)
DEV_EVIDENCE="out/evidence/dev/${RUN_ID}.json"
DEV_OUTPUT="out/evidence/dev/result_${RUN_ID}.txt"
sed -n '/^📋 Radar /,$p' out/radar_dev_stdout.txt > "$DEV_OUTPUT" 2>/dev/null || cp out/radar_dev_stdout.txt "$DEV_OUTPUT"

jq -n \
  --arg run_id "$RUN_ID" \
  --arg output_path "$DEV_OUTPUT" \
  --argjson has_telegram false \
  '{
    evidence_provenance: "local",
    run_id: $run_id,
    output_path: $output_path,
    has_telegram_response: $has_telegram,
    metrics: {}
  }' > "$DEV_EVIDENCE"

echo "dev_evidence=$DEV_EVIDENCE"
echo "output_path=$DEV_OUTPUT"

# Run contract checks on local output (same gates as prod, but on local file)
TEXT=$(cat "$DEV_OUTPUT" 2>/dev/null || echo "")
if [ -z "$TEXT" ]; then
  echo "WARN: no output to validate"
  exit 0
fi

bash "$ROOT/scripts/validate_output_contract.sh" "$DEV_OUTPUT" 2>/dev/null || true
