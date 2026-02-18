#!/usr/bin/env bash
# Output contract gate: reads final_output from evidence, checks forbidden tokens and blank lines.
# Runs ACCEPTANCE_TARGET_CMD (default: demo_emit_output.sh) to produce output + evidence.

set -euo pipefail

ROOT="${OPENCLAW_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
cd "$ROOT"

TARGET_CMD="${ACCEPTANCE_TARGET_CMD:-$ROOT/scripts/demo_emit_output.sh}"
EVIDENCE_DOMAIN="${ACCEPTANCE_EVIDENCE_DOMAIN:-demo}"

echo "GATE OUTPUT_CONTRACT START"
echo "Running target: $TARGET_CMD"

# Run target (produces output + evidence)
"$TARGET_CMD" > out/acceptance_output.txt 2> out/acceptance_stderr.txt || true

# Find latest evidence
EVIDENCE=$(ls -t out/evidence/"$EVIDENCE_DOMAIN"/*.json 2>/dev/null | head -n 1)
if [ -z "$EVIDENCE" ]; then
  echo "GATE OUTPUT_CONTRACT FAIL: no evidence in out/evidence/$EVIDENCE_DOMAIN/"
  exit 1
fi

TEXT=$(jq -r '.final_output.text_preview_first_500 // .final_output.text_preview_first_200 // .text_preview_first_200 // .produced_text_first_400 // ""' "$EVIDENCE" 2>/dev/null || echo "")
if [ -z "$TEXT" ] || [ "$TEXT" = "null" ]; then
  echo "GATE OUTPUT_CONTRACT FAIL: evidence missing final_output.text_preview_first_500"
  exit 1
fi

# Forbidden tokens (configurable via env, default list)
FORBIDDEN="${ACCEPTANCE_FORBIDDEN_TOKENS:-<|>|&lt;|&gt;|<b|<i|<a|<br}"
FAILED_TOKEN=""
for tok in $(echo "$FORBIDDEN" | tr '|' '\n'); do
  if printf '%s' "$TEXT" | grep -qF "$tok"; then
    FAILED_TOKEN="$tok"
    break
  fi
done

if [ -n "$FAILED_TOKEN" ]; then
  echo "GATE OUTPUT_CONTRACT FAIL: forbidden token '$FAILED_TOKEN' in final output"
  echo "Excerpt: $(printf '%s' "$TEXT" | head -c 200)"
  exit 1
fi

# Max consecutive blank lines <= 2
MAX_BLANK=$(jq -r '.final_output.byte_scan_metrics.max_consecutive_blank_lines // 0' "$EVIDENCE" 2>/dev/null || echo "0")
if [ "$MAX_BLANK" = "null" ]; then
  MAX_BLANK=$(printf '%s' "$TEXT" | python3 -c "
import sys
s = sys.stdin.read()
maxb = 0
cur = 0
for c in s:
    if c == chr(10):
        cur += 1
    else:
        if cur >= 2:
            blanks = cur - 1
            if blanks > maxb: maxb = blanks
        cur = 0
if cur >= 2:
    blanks = cur - 1
    if blanks > maxb: maxb = blanks
print(maxb)
" 2>/dev/null || echo "0")
fi

if [ -n "$MAX_BLANK" ] && [ "$MAX_BLANK" != "null" ] && [ "$MAX_BLANK" -gt 1 ] 2>/dev/null; then
  echo "GATE OUTPUT_CONTRACT FAIL: max_consecutive_blank_lines=$MAX_BLANK (must be <= 1)"
  exit 1
fi

echo "GATE OUTPUT_CONTRACT OK"
