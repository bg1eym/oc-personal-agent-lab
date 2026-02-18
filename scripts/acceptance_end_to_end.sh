#!/usr/bin/env bash
# End-to-end: capture → update failure memory → regression.
# Order: 1) capture_tg_evidence 2) update_failure_memory_from_evidence 3) acceptance_regression_from_failure_memory

set -euo pipefail

ROOT="${OPENCLAW_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
cd "$ROOT"

echo "=== Step 1: Capture TG evidence ==="
CAPTURE_DEMO_BAD="${CAPTURE_DEMO_BAD:-}" bash "$ROOT/scripts/capture_tg_evidence.sh"

EVIDENCE_JSON=$(ls -t "$ROOT/out/evidence/telegram/raw"/*.json 2>/dev/null | head -n 1)
export EVIDENCE_JSON

echo ""
echo "=== Step 2: Update failure memory from evidence ==="
EVIDENCE_JSON="$EVIDENCE_JSON" bash "$ROOT/scripts/update_failure_memory_from_evidence.sh"

echo ""
echo "=== Step 3: Regression from failure memory ==="
EVIDENCE_JSON="$EVIDENCE_JSON" bash "$ROOT/scripts/acceptance_regression_from_failure_memory.sh"

echo ""
echo "acceptance_end_to_end_ok"
