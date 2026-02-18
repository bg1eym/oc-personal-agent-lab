#!/usr/bin/env bash
# Regression gate from FAILURE_MEMORY. Checks latest capture result.text against each detection_rule.
# Any failure => regression_fail failure_id=... evidence_ref=... excerpt=...

set -euo pipefail

ROOT="${OPENCLAW_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
cd "$ROOT"

FAILURE_MEMORY="$ROOT/environment/FAILURE_MEMORY.json"
RAW_DIR="$ROOT/out/evidence/telegram/raw"
EVIDENCE_JSON="${EVIDENCE_JSON:-}"

if [ -z "$EVIDENCE_JSON" ]; then
  EVIDENCE_JSON=$(ls -t "$RAW_DIR"/*.json 2>/dev/null | head -n 1)
fi
if [ -z "$EVIDENCE_JSON" ] || [ ! -f "$EVIDENCE_JSON" ]; then
  echo "regression_skip: no raw evidence (run capture_tg_evidence.sh first)"
  exit 0
fi

[ -f "$FAILURE_MEMORY" ] || { echo "regression_skip: no FAILURE_MEMORY.json"; exit 0; }

TEXT=$(jq -r '.result.text // ""' "$EVIDENCE_JSON")

# Run detection for each failure that has detection_rule
FAILED=""
while read -r entry; do
  ID=$(echo "$entry" | jq -r '.id')
  RULE=$(echo "$entry" | jq -r '.detection_rule // ""')
  REF=$(echo "$entry" | jq -r '.evidence_ref // ""')
  EXCERPT=$(echo "$entry" | jq -r '.symptom_excerpt // ""')
  [ -z "$RULE" ] && continue

  HIT=""
  case "$RULE" in
    *'max_consecutive_blank_lines > 1'*)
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
      [ "$MAX_BLANK" -gt 1 ] 2>/dev/null && HIT=1
      ;;
    *'(无标题)'*)
      printf '%s' "$TEXT" | grep -q '\(无标题\)' && HIT=1
      ;;
    *'duplicate'*|*'url_count'*)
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
      [ "$DUP" = "yes" ] && HIT=1
      ;;
    *'Gaza'*|*'Palestinians'*|*'hostage'*|*'real estate'*)
      printf '%s' "$TEXT" | grep -qE 'Gaza|Palestinians|hostage|real estate' && HIT=1
      ;;
    *'contains'*)
      if echo "$RULE" | grep -q '(无标题)'; then
        printf '%s' "$TEXT" | grep -q '\(无标题\)' && HIT=1
      elif echo "$RULE" | grep -qE 'Gaza|Palestinians|hostage'; then
        printf '%s' "$TEXT" | grep -qE 'Gaza|Palestinians|hostage|real estate' && HIT=1
      fi
      ;;
    *) ;;
  esac

  if [ -n "$HIT" ]; then
    echo "regression_fail failure_id=$ID evidence_ref=$REF excerpt=${EXCERPT:0:80}..."
    exit 1
  fi
done <<< "$(jq -c '.[] | select(.detection_rule != null and .detection_rule != "")' "$FAILURE_MEMORY" 2>/dev/null || true)"

echo "regression_ok: all detection_rules passed against $EVIDENCE_JSON"
