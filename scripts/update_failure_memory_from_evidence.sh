#!/usr/bin/env bash
# Generate failure memory entries from raw evidence. No hand-written rules.
# Input: latest out/evidence/telegram/raw/*.json (or EVIDENCE_JSON=path)
# Output: updates environment/FAILURE_MEMORY.json with evidence-backed entries.

set -euo pipefail

ROOT="${OPENCLAW_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
cd "$ROOT"

RAW_DIR="$ROOT/out/evidence/telegram/raw"
FAILURE_MEMORY="$ROOT/environment/FAILURE_MEMORY.json"

EVIDENCE_JSON="${EVIDENCE_JSON:-}"
if [ -z "$EVIDENCE_JSON" ]; then
  EVIDENCE_JSON=$(ls -t "$RAW_DIR"/*.json 2>/dev/null | head -n 1)
fi
if [ -z "$EVIDENCE_JSON" ] || [ ! -f "$EVIDENCE_JSON" ]; then
  echo "update_failure_memory_fail: no raw evidence in $RAW_DIR (run capture_tg_evidence.sh first)"
  exit 1
fi

TEXT=$(jq -r '.result.text // ""' "$EVIDENCE_JSON")
MSG_ID=$(jq -r '.result.message_id // ""' "$EVIDENCE_JSON")
EVIDENCE_BASENAME=$(basename "$EVIDENCE_JSON" .json)
EVIDENCE_REF="$EVIDENCE_BASENAME message_id=$MSG_ID"

# Compute metrics
MAX_BLANK=0
if command -v python3 >/dev/null 2>&1; then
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

URL_COUNT=0
URL_COUNT=$(printf '%s' "$TEXT" | grep -oE 'https?://[^\s\)]+' | wc -l | tr -d ' ')
HAS_DUP_URL="false"
if [ "$URL_COUNT" -gt 1 ] 2>/dev/null; then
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
  [ "$DUP" = "yes" ] && HAS_DUP_URL="true"
fi

HAS_NO_TITLE="false"
printf '%s' "$TEXT" | grep -q '\(无标题\)' && HAS_NO_TITLE="true"

HAS_NON_AI="false"
NON_AI_KEYWORD=""
if printf '%s' "$TEXT" | grep -qE 'Gaza|Palestinians|hostage|real estate'; then
  HAS_NON_AI="true"
  NON_AI_KEYWORD=$(printf '%s' "$TEXT" | grep -oE 'Gaza|Palestinians|hostage|real estate' | head -1)
fi

SYMPTOM_EXCERPT=$(printf '%s' "$TEXT" | head -c 200 | tr '\n' ' ')

# Build new entries from evidence (only add if evidence shows the issue)
export UPDATE_EVIDENCE_REF="$EVIDENCE_REF"
export UPDATE_EVIDENCE_PATH="$EVIDENCE_JSON"
export UPDATE_SYMPTOM="$SYMPTOM_EXCERPT"
export UPDATE_MAX_BLANK=$MAX_BLANK
export UPDATE_HAS_DUP=$HAS_DUP_URL
export UPDATE_HAS_NO_TITLE=$HAS_NO_TITLE
export UPDATE_HAS_NON_AI=$HAS_NON_AI
export UPDATE_NON_AI_KW="$NON_AI_KEYWORD"

NEW_ENTRIES=$(python3 << 'PYEOF'
import json, os
evidence_ref = os.environ.get("UPDATE_EVIDENCE_REF", "")
symptom_excerpt = os.environ.get("UPDATE_SYMPTOM", "")
max_blank = int(os.environ.get("UPDATE_MAX_BLANK", "0"))
has_dup_url = os.environ.get("UPDATE_HAS_DUP") == "true"
has_no_title = os.environ.get("UPDATE_HAS_NO_TITLE") == "true"
has_non_ai = os.environ.get("UPDATE_HAS_NON_AI") == "true"
non_ai_kw = os.environ.get("UPDATE_NON_AI_KW", "")
evidence_path = os.environ.get("UPDATE_EVIDENCE_PATH", "")

entries = []
today = "2026-02-18"

if max_blank > 1:
    entries.append({
        "id": "F005",
        "date": today,
        "symptom": "Radar output has 3+ consecutive blank lines, unreadable",
        "root_cause_hypothesis": "HTML-to-plain conversion or template produced excessive newlines",
        "detection_gate": "output_contract",
        "prevention_rule": "byte_scan_metrics.max_consecutive_blank_lines must be <= 1",
        "evidence_ref": evidence_ref,
        "symptom_excerpt": symptom_excerpt[:200],
        "detection_rule": "max_consecutive_blank_lines > 1",
        "reproduction": "Use evidence file: " + evidence_path
    })

if has_no_title:
    entries.append({
        "id": "F007",
        "date": today,
        "symptom": "Radar output shows (无标题) placeholder",
        "root_cause_hypothesis": "Fallback placeholder used instead of dropping item",
        "detection_gate": "output_contract",
        "prevention_rule": "Never emit (无标题); drop item and increment dropped_count",
        "evidence_ref": evidence_ref,
        "symptom_excerpt": symptom_excerpt[:200],
        "detection_rule": 'contains "(无标题)"',
        "reproduction": "Use evidence file: " + evidence_path
    })

if has_dup_url:
    entries.append({
        "id": "F011",
        "date": today,
        "symptom": "Duplicate URLs in same item/entry",
        "root_cause_hypothesis": "Multiple links concatenated or template error",
        "detection_gate": "output_contract",
        "prevention_rule": "One link per item; deduplicate URLs",
        "evidence_ref": evidence_ref,
        "symptom_excerpt": symptom_excerpt[:200],
        "detection_rule": "url_count >= 2 with duplicate in same block",
        "reproduction": "Use evidence file: " + evidence_path
    })

if has_non_ai:
    entries.append({
        "id": "F009",
        "date": today,
        "symptom": "Non-AI news (Gaza, real estate, sports) mixed into radar",
        "root_cause_hypothesis": "AI relevance filter not applied or too permissive",
        "detection_gate": "ai_relevance",
        "prevention_rule": "All items must be ALLOW; scan for Gaza/Palestine/hostage/real estate",
        "evidence_ref": evidence_ref,
        "symptom_excerpt": symptom_excerpt[:200],
        "detection_rule": "contains " + repr(non_ai_kw),
        "reproduction": "Use evidence file: " + evidence_path
    })

print(json.dumps(entries))
PYEOF
)

# Merge with existing FAILURE_MEMORY (update by id, add new)
export FAILURE_MEMORY_PATH="$FAILURE_MEMORY"
UPDATED=$(echo "$NEW_ENTRIES" | python3 -c "
import json, sys, os
fm = os.environ.get('FAILURE_MEMORY_PATH', '')
existing = json.load(open(fm)) if fm and os.path.exists(fm) else []
new_list = json.load(sys.stdin)
ids_seen = {e['id'] for e in existing}
for e in new_list:
    if e['id'] in ids_seen:
        existing = [x if x['id'] != e['id'] else e for x in existing]
    else:
        existing.append(e)
        ids_seen.add(e['id'])
print(json.dumps(existing, indent=2, ensure_ascii=False))
" 2>/dev/null)

if [ -n "$UPDATED" ]; then
  echo "$UPDATED" > "$FAILURE_MEMORY"
fi
echo "update_failure_memory_ok: evidence=$EVIDENCE_JSON entries_from_evidence=$(echo "$NEW_ENTRIES" | python3 -c "import json,sys; print(len(json.load(sys.stdin)))" 2>/dev/null || echo "0")"
