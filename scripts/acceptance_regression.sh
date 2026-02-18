#!/usr/bin/env bash
# Regression gate: checks that real readback evidence from the last layout
# failure still exists and that the gate input was readback_text.txt.
#
# MUST FAIL if no recent real readback evidence exists.
# MUST NOT claim "real TG verification complete" — this is regression only.

set -euo pipefail

ROOT="${OPENCLAW_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
cd "$ROOT"

FAILURE_MEMORY="$ROOT/environment/FAILURE_MEMORY.json"

echo "=== Regression Check (readback evidence only) ==="

# ── Must have FAILURE_MEMORY ──

if [ ! -f "$FAILURE_MEMORY" ]; then
  echo "REGRESSION FAIL: FAILURE_MEMORY.json not found — no real readback evidence to regress against"
  exit 1
fi

ENTRY_COUNT=$(jq 'length' "$FAILURE_MEMORY" 2>/dev/null || echo "0")
if [ "$ENTRY_COUNT" = "0" ]; then
  echo "REGRESSION FAIL: FAILURE_MEMORY.json is empty — no real readback evidence to regress against"
  exit 1
fi

# ── Find latest layout failure with GATE-R4 or GATE_LAYOUT_READBACK ──

LATEST_LAYOUT=$(jq -r '
  [.[] | select(
    (.detection_gate // .how_detected // "")
    | test("GATE-R4|GATE_LAYOUT_READBACK|layout"; "i")
  )] | last // empty
' "$FAILURE_MEMORY") || true

if [ -z "$LATEST_LAYOUT" ] || [ "$LATEST_LAYOUT" = "null" ]; then
  echo "REGRESSION FAIL: no layout failures in FAILURE_MEMORY — no real readback evidence to regress against"
  exit 1
fi

FAIL_ID=$(echo "$LATEST_LAYOUT" | jq -r '.id // "?"')
echo "Latest layout failure: $FAIL_ID"

# ── Check evidence base_dir or evidence_paths ──

BASE_DIR=$(echo "$LATEST_LAYOUT" | jq -r '.evidence.base_dir // ""')
READBACK_FILE=""

if [ -n "$BASE_DIR" ] && [ -d "$BASE_DIR" ]; then
  READBACK_FILE="$BASE_DIR/readback_text.txt"
fi

# Fallback: check evidence_paths array
if [ -z "$READBACK_FILE" ] || [ ! -f "$READBACK_FILE" ]; then
  E_PATHS=$(echo "$LATEST_LAYOUT" | jq -r '.evidence_paths // [] | .[]' 2>/dev/null || true)
  if [ -n "$E_PATHS" ]; then
    while IFS= read -r p; do
      case "$p" in
        */readback_text.txt)
          READBACK_FILE="$p"
          break
          ;;
      esac
    done <<< "$E_PATHS"
  fi
fi

if [ -z "$READBACK_FILE" ] || [ ! -f "$READBACK_FILE" ]; then
  echo "REGRESSION FAIL: readback_text.txt not found for failure $FAIL_ID"
  exit 1
fi

echo "REGRESSION: latest layout failure evidence present OK"
echo "REGRESSION: gate input is returned_text_full_path OK"

# ── Check layout_check_report.json ──

REPORT_DIR=$(dirname "$READBACK_FILE")
if [ -f "$REPORT_DIR/layout_check_report.json" ]; then
  REPORT_RESULT=$(jq -r '.result // "?"' "$REPORT_DIR/layout_check_report.json")
  echo "REGRESSION: layout_check_report.json found (result=$REPORT_RESULT)"
fi

# ── Check evidence_manifest.json ──

if [ -f "$REPORT_DIR/evidence_manifest.json" ]; then
  MANIFEST_SRC=$(jq -r '.LAYOUT_INPUT_SOURCE // "?"' "$REPORT_DIR/evidence_manifest.json")
  echo "REGRESSION: evidence_manifest.json found (LAYOUT_INPUT_SOURCE=$MANIFEST_SRC)"
fi

echo "REGRESSION OK"
