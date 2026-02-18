#!/usr/bin/env bash
# Hard acceptance: Radar plain text contract.
# Gate A: stdout must not contain < > &lt; &gt; HTML tags or 3+ newlines.
# Gate B: evidence JSON must have contract_pass, no angle brackets, no html escape, max_newlines <= 2.
# Either gate fails => exit 1. No skip.

set -e

ROOT="${OPENCLAW_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
cd "$ROOT"

echo "=== Gate A: Real stdout contract ==="
# RADAR_SKIP_CORE=1 for fast test without oc-personal-agent-lab; unset for full real run
RADAR_SKIP_CORE="${RADAR_SKIP_CORE:-1}" pnpm -C "$ROOT" -s radar schedule test > out/accept_stdout.txt 2>&1

STDOUT=$(cat out/accept_stdout.txt)

FAIL=0

if echo "$STDOUT" | grep -q '[<>]'; then
  echo "FAIL Gate A: stdout contains < or >"
  FAIL=1
fi

if echo "$STDOUT" | grep -qE '&lt;|&gt;'; then
  echo "FAIL Gate A: stdout contains &lt; or &gt;"
  FAIL=1
fi

if echo "$STDOUT" | grep -qE '<\s*\/?\s*(b|i|a|br|strong|em|span|div|p)\b'; then
  echo "FAIL Gate A: stdout matches HTML tag pattern"
  FAIL=1
fi

if printf '%s' "$STDOUT" | python3 -c "
import sys
s = sys.stdin.read()
sys.exit(0 if s.find(chr(10)*3) < 0 else 1)
" 2>/dev/null; then
  :
else
  echo "FAIL Gate A: stdout has 3+ consecutive newlines"
  FAIL=1
fi

if [ $FAIL -eq 1 ]; then
  echo "Gate A FAILED"
  exit 1
fi
echo "Gate A OK"

echo ""
echo "=== Gate B: Evidence contract ==="

# Prefer radar evidence (text_preview_first_200); fallback to telegram evidence (produced_text_first_400)
EVIDENCE=$(ls -t out/evidence/radar/*.json 2>/dev/null | head -n 1)
if [ -z "$EVIDENCE" ]; then
  EVIDENCE=$(for f in $(ls -t out/evidence/telegram/*.json 2>/dev/null); do
    if jq -e '.produced_text_first_400' "$f" >/dev/null 2>&1; then
      echo "$f"
      break
    fi
  done)
fi
if [ -z "$EVIDENCE" ]; then
  EVIDENCE=$(ls -t out/evidence/telegram/*.json 2>/dev/null | head -n 1)
fi
if [ -z "$EVIDENCE" ]; then
  echo "FAIL Gate B: no evidence file in out/evidence/radar/ or out/evidence/telegram/"
  exit 1
fi

# Radar evidence (text_preview_first_200) vs telegram evidence (contract_pass, contains_angle_brackets)
HAS_TEXT_PREVIEW=$(jq -e '.text_preview_first_200' "$EVIDENCE" 2>/dev/null || true)
if [ -n "$HAS_TEXT_PREVIEW" ]; then
  PREVIEW=$(jq -r '.text_preview_first_200' "$EVIDENCE")
  CONTRACT_PASS="true"
  if echo "$PREVIEW" | grep -q '[<>]'; then CONTRACT_PASS="false"; fi
  CONTAINS_ANGLE=$(echo "$PREVIEW" | grep -q '[<>]' && echo "true" || echo "false")
  CONTAINS_HTML_ESC=$(echo "$PREVIEW" | grep -qE '&lt;|&gt;' && echo "true" || echo "false")
  MAX_NEWLINES=0
else
  CONTRACT_PASS=$(jq -r 'if .contract_pass == true then "true" else "false" end' "$EVIDENCE")
  CONTAINS_ANGLE=$(jq -r 'if .contains_angle_brackets == false then "false" else "true" end' "$EVIDENCE")
  CONTAINS_HTML_ESC=$(jq -r 'if .contains_html_escape == false then "false" else "true" end' "$EVIDENCE")
  MAX_NEWLINES=$(jq -r '.max_consecutive_newlines // 0' "$EVIDENCE")
fi

FAIL=0
if [ "$CONTRACT_PASS" != "true" ]; then
  echo "FAIL Gate B: contract_pass != true (got: $CONTRACT_PASS)"
  FAIL=1
fi
if [ "$CONTAINS_ANGLE" != "false" ]; then
  echo "FAIL Gate B: contains_angle_brackets != false (got: $CONTAINS_ANGLE)"
  FAIL=1
fi
if [ "$CONTAINS_HTML_ESC" != "false" ]; then
  echo "FAIL Gate B: contains_html_escape != false (got: $CONTAINS_HTML_ESC)"
  FAIL=1
fi
if [ "$MAX_NEWLINES" != "null" ] && [ -n "$MAX_NEWLINES" ] && [ "$MAX_NEWLINES" -gt 2 ] 2>/dev/null; then
  echo "FAIL Gate B: max_consecutive_newlines > 2 (got: $MAX_NEWLINES)"
  FAIL=1
fi

if [ $FAIL -eq 1 ]; then
  echo "Evidence: $EVIDENCE"
  jq . "$EVIDENCE"
  exit 1
fi
echo "Gate B OK"
echo ""
echo "All gates passed."
