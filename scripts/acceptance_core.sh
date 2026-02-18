#!/usr/bin/env bash
# Core acceptance: environment setup, directory structure.
# Must run in any repo root.

set -euo pipefail

ROOT="${OPENCLAW_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
cd "$ROOT"

echo "GATE 1 START"
mkdir -p out out/evidence
echo "GATE 1 OK"

echo "GATE 2 START"
[ -d environment ] || { echo "GATE 2 FAIL: environment/ missing"; exit 1; }
[ -f environment/AGENT_WORKFLOW_CONTRACT.md ] || { echo "GATE 2 FAIL: AGENT_WORKFLOW_CONTRACT.md missing"; exit 1; }
[ -f environment/EVIDENCE_SPEC.md ] || { echo "GATE 2 FAIL: EVIDENCE_SPEC.md missing"; exit 1; }
[ -f environment/FAILURE_MEMORY.json ] || { echo "GATE 2 FAIL: FAILURE_MEMORY.json missing"; exit 1; }
[ -f environment/ITERATION_LEDGER.json ] || { echo "GATE 2 FAIL: ITERATION_LEDGER.json missing"; exit 1; }
[ -f environment/HARD_RULES.json ] || { echo "GATE 2 FAIL: HARD_RULES.json missing"; exit 1; }
jq empty environment/HARD_RULES.json 2>/dev/null || { echo "GATE 2 FAIL: HARD_RULES.json invalid JSON"; exit 1; }
echo "GATE 2 OK (HARD_RULES version=$(jq -r '.version' environment/HARD_RULES.json))"
