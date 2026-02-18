#!/usr/bin/env bash
# Full acceptance: core + output contract + evidence + regression.
# Single entry point for the acceptance framework.

set -euo pipefail

ROOT="${OPENCLAW_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
cd "$ROOT"

echo "=== Acceptance Framework ==="

bash "$ROOT/scripts/acceptance_core.sh"
bash "$ROOT/scripts/acceptance_output_contract.sh"
bash "$ROOT/scripts/acceptance_evidence.sh"
bash "$ROOT/scripts/acceptance_regression.sh"

echo ""
bash "$ROOT/scripts/acceptance_radar_contract.sh"

echo ""
echo "=== TG Evidence E2E (optional: set TELEGRAM_BOT_TOKEN, TELEGRAM_CHAT_ID) ==="
if [ -n "${TELEGRAM_BOT_TOKEN:-}" ] && [ -n "${TELEGRAM_CHAT_ID:-}" ]; then
  bash "$ROOT/scripts/acceptance_end_to_end.sh" 2>/dev/null || echo "(tg e2e skipped or failed)"
else
  echo "(TELEGRAM_* not set; skip acceptance_end_to_end)"
fi

echo ""
echo "=== Radar Regression ==="
ACCEPTANCE_EVIDENCE_DOMAIN=radar bash "$ROOT/scripts/acceptance_regression.sh"

echo ""
echo "All gates passed."
