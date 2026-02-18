#!/usr/bin/env bash
# Radar acceptance — 6 gates, all read from evidence (not stdout).
# DEMO_BAD_HTML=1 / DEMO_BAD_NEWLINES=1 / DEMO_NON_AI_ITEM=1 for controlled FAIL tests.

set -euo pipefail

ROOT="${OPENCLAW_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
cd "$ROOT"

echo "=== Radar Acceptance ==="

# GATE 1: Toolchain
echo ""
echo "GATE 1 START (toolchain)"
command -v pnpm >/dev/null 2>&1 || { echo "GATE 1 FAIL: pnpm not found"; exit 1; }
command -v node >/dev/null 2>&1 || { echo "GATE 1 FAIL: node not found"; exit 1; }
echo "GATE 1 OK"

# GATE 2: Run radar schedule test
echo ""
echo "GATE 2 START (run radar schedule test)"
RADAR_SKIP_CORE=1 RADAR_SKIP_SEND=1 \
  DEMO_BAD_HTML="${DEMO_BAD_HTML:-0}" \
  DEMO_BAD_NEWLINES="${DEMO_BAD_NEWLINES:-0}" \
  DEMO_NON_AI_ITEM="${DEMO_NON_AI_ITEM:-0}" \
  pnpm -C "$ROOT" -s radar schedule test > out/radar_acceptance_stdout.txt 2>&1 || true

EVIDENCE=$(ls -t out/evidence/radar/*.json 2>/dev/null | head -n 1)
if [ -z "$EVIDENCE" ]; then
  echo "GATE 2 FAIL: no evidence file in out/evidence/radar/"
  exit 1
fi
RUN_ID=$(jq -r '.run_id' "$EVIDENCE")
echo "GATE 2 OK run_id=$RUN_ID"

# GATE 3: OUTPUT_CONTRACT (from evidence only)
echo ""
echo "GATE 3 START (OUTPUT_CONTRACT)"
TEXT_PATH=$(jq -r '.final_output.text_full_path // ""' "$EVIDENCE")
if [ -n "$TEXT_PATH" ] && [ -f "$TEXT_PATH" ]; then
  TEXT=$(cat "$TEXT_PATH")
else
  TEXT=$(jq -r '.final_output.text_preview_first_500 // ""' "$EVIDENCE")
fi
if [ -z "$TEXT" ] || [ "$TEXT" = "null" ]; then
  echo "GATE 3 FAIL: evidence missing final_output"
  exit 1
fi

# Forbidden tokens
for tok in "<" ">" "&lt;" "&gt;" "&amp;"; do
  if printf '%s' "$TEXT" | grep -qF "$tok"; then
    echo "GATE 3 FAIL: forbidden token '$tok' in final output"
    exit 1
  fi
done

# Max consecutive blank lines <= 1
MAX_BLANK=$(jq -r '.final_output.byte_scan_metrics.max_consecutive_blank_lines // 0' "$EVIDENCE" 2>/dev/null || echo "0")
if [ "$MAX_BLANK" = "null" ]; then
  MAX_BLANK=$(printf '%s' "$TEXT" | python3 -c "
import sys
s = sys.stdin.read()
maxb = 0
cur = 0
for c in s:
    if c == chr(10): cur += 1
    else:
        if cur >= 2: maxb = max(maxb, cur - 1)
        cur = 0
if cur >= 2: maxb = max(maxb, cur - 1)
print(maxb)
" 2>/dev/null || echo "0")
fi
if [ -n "$MAX_BLANK" ] && [ "$MAX_BLANK" != "null" ] && [ "$MAX_BLANK" -gt 1 ] 2>/dev/null; then
  echo "GATE 3 FAIL: max_consecutive_blank_lines=$MAX_BLANK (must be <= 1)"
  exit 1
fi

# Structure: must have 📋 Radar
if ! printf '%s' "$TEXT" | grep -q "📋 Radar"; then
  echo "GATE 3 FAIL: missing 📋 Radar header"
  exit 1
fi
echo "GATE 3 OK"

# GATE 4: AI_RELEVANCE (from evidence / output)
echo ""
echo "GATE 4 START (AI_RELEVANCE)"
NON_AI=$(jq -r '.counts.non_ai_filtered_count // 0' "$EVIDENCE" 2>/dev/null || echo "0")
# Scan output for forbidden non-AI keywords
NON_AI_KEYWORDS="Gaza|Palestinians|hostage|real estate"
if printf '%s' "$TEXT" | grep -qE "$NON_AI_KEYWORDS"; then
  echo "GATE 4 FAIL: non-AI content in final output"
  exit 1
fi
echo "GATE 4 OK non_ai_filtered_count=$NON_AI"

# GATE 5: EVIDENCE schema
echo ""
echo "GATE 5 START (EVIDENCE)"
for key in run_id timestamp fingerprint counts final_output; do
  if ! jq -e ".$key" "$EVIDENCE" >/dev/null 2>&1; then
    echo "GATE 5 FAIL: evidence missing key: $key"
    exit 1
  fi
done
for fp in repo_path pkg_name git_sha entry node cwd; do
  VAL=$(jq -r ".fingerprint.$fp // \"\"" "$EVIDENCE")
  if [ -z "$VAL" ] || [ "$VAL" = "null" ]; then
    echo "GATE 5 FAIL: fingerprint.$fp empty"
    exit 1
  fi
done
TEXT_PREVIEW=$(jq -r '.final_output.text_preview_first_500 // ""' "$EVIDENCE")
if [ -z "$TEXT_PREVIEW" ] || [ "$TEXT_PREVIEW" = "null" ]; then
  echo "GATE 5 FAIL: final_output.text_preview_first_500 missing"
  exit 1
fi
echo "GATE 5 OK evidence_file=$EVIDENCE"

# GATE 6: 0830 automation
echo ""
echo "GATE 6 START (0830)"
RADAR_SKIP_SEND=1 RADAR_SKIP_CORE=1 bash "$ROOT/scripts/radar-0830.sh" > out/radar_0830_stdout.txt 2>&1 || true
LATEST_0830=$(ls -t out/evidence/radar/*.json 2>/dev/null | head -n 1)
if [ -z "$LATEST_0830" ]; then
  echo "GATE 6 FAIL: no evidence after radar-0830.sh"
  exit 1
fi
TS=$(jq -r '.timestamp' "$LATEST_0830")
TODAY=$(TZ=Asia/Singapore date +%Y-%m-%d)
if ! printf '%s' "$TS" | grep -q "^$TODAY"; then
  echo "GATE 6 FAIL: evidence date $TS does not match today $TODAY (Asia/Singapore)"
  exit 1
fi
echo "GATE 6 OK evidence_file=$LATEST_0830"

echo ""
echo "All gates passed."
