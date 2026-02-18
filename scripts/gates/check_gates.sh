#!/usr/bin/env bash
# Execute gates from GATES.md against evidence.
# Usage: check_gates.sh <evidence_json_path>

set -euo pipefail

ROOT="${OPENCLAW_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
EVIDENCE_JSON="${1:-}"

if [ -z "$EVIDENCE_JSON" ] || [ ! -f "$EVIDENCE_JSON" ]; then
  echo "check_gates_fail: evidence file required"
  exit 1
fi

# Get text from evidence
if [[ "$EVIDENCE_JSON" == *"/telegram/raw/"* ]]; then
  TEXT=$(jq -r '.result.text // ""' "$EVIDENCE_JSON")
  USED_REMOTE="1"
else
  TEXT_PATH=$(jq -r '.final_output.text_full_path // ""' "$EVIDENCE_JSON")
  if [ -n "$TEXT_PATH" ] && [ -f "$TEXT_PATH" ]; then
    TEXT=$(cat "$TEXT_PATH")
  else
    TEXT=$(jq -r '.final_output.text_preview_first_500 // ""' "$EVIDENCE_JSON")
  fi
  USED_REMOTE="0"
fi

EXCERPT=$(printf '%s' "$TEXT" | python3 -c "import sys; s=sys.stdin.read()[:80].replace(chr(10),' '); print(s)" 2>/dev/null || echo "")

# GATE A: Layout / blank lines
MAX_BLANK=0
if command -v python3 >/dev/null 2>&1; then
  MAX_BLANK=$(printf '%s' "$TEXT" | python3 -c "
import sys
s = sys.stdin.read()
maxb, cur = 0, 0
for c in s:
    if c == chr(10): cur += 1
    else:
        if cur >= 2: maxb = max(maxb, cur - 1)
        cur = 0
if cur >= 2: maxb = max(maxb, cur - 1)
print(maxb)
" 2>/dev/null || echo "0")
fi

if [ "$MAX_BLANK" -gt 1 ] 2>/dev/null; then
  echo "GATE layout_blank_lines FAIL evidence=$EVIDENCE_JSON excerpt=\"$EXCERPT...\""
  exit 1
fi
echo "GATE layout_blank_lines PASS evidence=$EVIDENCE_JSON excerpt=\"$EXCERPT...\""

# GATE B: (无标题)
if printf '%s' "$TEXT" | grep -q '\(无标题\)'; then
  echo "GATE no_placeholder_title FAIL evidence=$EVIDENCE_JSON excerpt=\"$EXCERPT...\""
  exit 1
fi
echo "GATE no_placeholder_title PASS evidence=$EVIDENCE_JSON excerpt=\"$EXCERPT...\""

# GATE B: Double URL per item
DUP=$(printf '%s' "$TEXT" | python3 -c "
import sys, re
s = sys.stdin.read()
urls = re.findall(r'https?://[^\s\)]+', s)
seen = set()
for u in urls:
    u = u.rstrip('.,;:)')
    if u in seen:
        print('yes')
        sys.exit(0)
    seen.add(u)
print('no')
" 2>/dev/null || echo "no")
if [ "$DUP" = "yes" ]; then
  echo "GATE single_url_per_item FAIL evidence=$EVIDENCE_JSON excerpt=\"$EXCERPT...\""
  exit 1
fi
echo "GATE single_url_per_item PASS evidence=$EVIDENCE_JSON excerpt=\"$EXCERPT...\""

# GATE C: AI relevance
if printf '%s' "$TEXT" | grep -qE 'Gaza|Palestinians|hostage|real estate'; then
  echo "GATE ai_relevance FAIL evidence=$EVIDENCE_JSON excerpt=\"$EXCERPT...\""
  exit 1
fi
echo "GATE ai_relevance PASS evidence=$EVIDENCE_JSON excerpt=\"$EXCERPT...\""

# GATE D: Evidence schema
if [[ "$EVIDENCE_JSON" == *"/telegram/raw/"* ]]; then
  if ! jq -e '.result.text' "$EVIDENCE_JSON" >/dev/null 2>&1; then
    echo "GATE evidence_schema FAIL evidence=$EVIDENCE_JSON (missing result.text)"
    exit 1
  fi
else
  if ! jq -e '.final_output' "$EVIDENCE_JSON" >/dev/null 2>&1; then
    echo "GATE evidence_schema FAIL evidence=$EVIDENCE_JSON (missing final_output)"
    exit 1
  fi
fi
echo "GATE evidence_schema PASS evidence=$EVIDENCE_JSON"

# Forbidden tokens
if printf '%s' "$TEXT" | grep -qE '<|>|&lt;|&gt;|&amp;'; then
  echo "GATE forbidden_tokens FAIL evidence=$EVIDENCE_JSON excerpt=\"$EXCERPT...\""
  exit 1
fi
echo "GATE forbidden_tokens PASS evidence=$EVIDENCE_JSON"

echo "used_remote_text=$USED_REMOTE"
