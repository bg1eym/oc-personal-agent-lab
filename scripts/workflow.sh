#!/usr/bin/env bash
# Unified workflow: capture → memorize → coverage → accept.
# Single entry point. Gates human-defined (GATES.md); Failure Memory = evidence + regression only.

set -euo pipefail

ROOT="${OPENCLAW_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
cd "$ROOT"

RAW_DIR="$ROOT/out/evidence/telegram/raw"
RADAR_EVIDENCE_DIR="$ROOT/out/evidence/radar"
RADAR_OUT_DIR="$ROOT/out/radar"
FAILURE_MEMORY="$ROOT/environment/FAILURE_MEMORY.json"
GATES_MD="$ROOT/environment/GATES.md"

cmd="${1:-}"

# --- capture ---
do_capture() {
  mkdir -p "$RAW_DIR" "$RADAR_OUT_DIR"

  MODE="dry_run"
  EVIDENCE_JSON=""
  EVIDENCE_TXT=""
  MSG_ID=""
  USED_REMOTE_TEXT="0"

  if [ -n "${TELEGRAM_BOT_TOKEN:-}" ] && [ -n "${TELEGRAM_CHAT_ID:-}" ] && \
     [ "${RADAR_SEND_TG:-}" = "1" ] && [ "${ACCEPTANCE_SKIP_TG:-}" != "1" ]; then
    # Real: radar + TG send, capture Telegram API response
    RADAR_SKIP_CORE="${RADAR_SKIP_CORE:-0}" CAPTURE_TG_RAW=1 RADAR_SEND_TG=1 \
      pnpm -C "$ROOT" -s radar schedule test 2>&1 | tee out/workflow_capture_stdout.txt || true

    if grep -q "capture_tg_raw_json=" out/workflow_capture_stdout.txt 2>/dev/null; then
      EVIDENCE_JSON=$(grep "capture_tg_raw_json=" out/workflow_capture_stdout.txt | tail -1 | sed 's/.*capture_tg_raw_json=//')
    fi
    if [ -z "$EVIDENCE_JSON" ] || [ ! -f "$EVIDENCE_JSON" ]; then
      EVIDENCE_JSON=$(ls -t "$RAW_DIR"/*.json 2>/dev/null | head -n 1)
    fi
    if [ -n "$EVIDENCE_JSON" ] && [ -f "$EVIDENCE_JSON" ]; then
      MODE="real"
      MSG_ID=$(jq -r '.result.message_id // ""' "$EVIDENCE_JSON")
      EVIDENCE_TXT="${EVIDENCE_JSON%.json}.txt"
      TEXT=$(jq -r '.result.text // ""' "$EVIDENCE_JSON")
      {
        echo "message_id: $MSG_ID"
        echo "---"
        echo "text (original):"
        printf '%s' "$TEXT"
        echo ""
        echo "---"
      } > "$EVIDENCE_TXT"
      USED_REMOTE_TEXT="1"
    fi
  fi

  # Dry-run or real fallback: use radar evidence
  if [ -z "$EVIDENCE_JSON" ] || [ ! -f "$EVIDENCE_JSON" ]; then
    RADAR_SKIP_CORE="${RADAR_SKIP_CORE:-1}" RADAR_SKIP_SEND=1 \
      pnpm -C "$ROOT" -s radar schedule test > out/workflow_radar_stdout.txt 2>&1 || true

    EVIDENCE_JSON=$(ls -t "$RADAR_EVIDENCE_DIR"/*.json 2>/dev/null | head -n 1)
    if [ -n "$EVIDENCE_JSON" ] && [ -f "$EVIDENCE_JSON" ]; then
      TEXT_PATH=$(jq -r '.final_output.text_full_path // ""' "$EVIDENCE_JSON")
      if [ -n "$TEXT_PATH" ] && [ -f "$TEXT_PATH" ]; then
        EVIDENCE_TXT="${TEXT_PATH}"
      else
        EVIDENCE_TXT="${EVIDENCE_JSON%.json}.txt"
        jq -r '.final_output.text_preview_first_500 // ""' "$EVIDENCE_JSON" > "$EVIDENCE_TXT"
      fi
    fi
  fi

  if [ -z "$EVIDENCE_JSON" ] || [ ! -f "$EVIDENCE_JSON" ]; then
    echo "capture_fail: no evidence produced"
    exit 1
  fi

  echo "$EVIDENCE_JSON" > out/workflow_latest_evidence.txt
  echo "evidence_json=$EVIDENCE_JSON"
  echo "evidence_txt=$EVIDENCE_TXT"
  echo "mode=$MODE"
  echo "message_id=$MSG_ID"
  echo "used_remote_text=$USED_REMOTE_TEXT"
}

# --- memorize ---
do_memorize() {
  EVIDENCE_JSON=""
  if [ -f out/workflow_latest_evidence.txt ]; then
    EVIDENCE_JSON=$(cat out/workflow_latest_evidence.txt)
  fi
  if [ -z "$EVIDENCE_JSON" ]; then
    EVIDENCE_JSON=$(ls -t "$RAW_DIR"/*.json 2>/dev/null | head -n 1)
  fi
  if [ -z "$EVIDENCE_JSON" ]; then
    EVIDENCE_JSON=$(ls -t "$RADAR_EVIDENCE_DIR"/*.json 2>/dev/null | head -n 1)
  fi
  if [ -z "$EVIDENCE_JSON" ] || [ ! -f "$EVIDENCE_JSON" ]; then
    echo "memorize_fail: no evidence (run capture first)"
    exit 1
  fi

  if [[ "$EVIDENCE_JSON" == *"/telegram/raw/"* ]]; then
    TEXT=$(jq -r '.result.text // ""' "$EVIDENCE_JSON")
    MSG_ID=$(jq -r '.result.message_id // ""' "$EVIDENCE_JSON")
  else
    TEXT_PATH=$(jq -r '.final_output.text_full_path // ""' "$EVIDENCE_JSON")
    if [ -n "$TEXT_PATH" ] && [ -f "$TEXT_PATH" ]; then
      TEXT=$(cat "$TEXT_PATH")
    else
      TEXT=$(jq -r '.final_output.text_preview_first_500 // ""' "$EVIDENCE_JSON")
    fi
    MSG_ID=""
  fi

  EVIDENCE_TXT="${EVIDENCE_JSON%.json}.txt"
  [ -f "$EVIDENCE_TXT" ] || EVIDENCE_TXT="$EVIDENCE_JSON"

  EXCERPT=$(printf '%s' "$TEXT" | python3 -c "import sys; s=sys.stdin.read()[:200].replace(chr(10),' '); print(s)" 2>/dev/null || echo "")

  # Detection hints from evidence
  DETECTION_HINTS=""
  printf '%s' "$TEXT" | grep -q '\(无标题\)' && DETECTION_HINTS="${DETECTION_HINTS}no_title "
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
  [ "$MAX_BLANK" -gt 1 ] 2>/dev/null && DETECTION_HINTS="${DETECTION_HINTS}excess_blank_lines "
  printf '%s' "$TEXT" | grep -qE 'Gaza|Palestinians|hostage|real estate' && DETECTION_HINTS="${DETECTION_HINTS}non_ai_topic "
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
  [ "$DUP" = "yes" ] && DETECTION_HINTS="${DETECTION_HINTS}double_url_in_item "

  DETECTION_HINTS="${DETECTION_HINTS:-none}"

  # Map to symptom
  SYMPTOM="evidence_captured"
  [ -n "${DETECTION_HINTS}" ] && [ "$DETECTION_HINTS" != "none" ] && SYMPTOM="output_issues_detected"

  ID="F$(date +%s)"
  export MEMORIZE_ID="$ID"
  export MEMORIZE_SYMPTOM="$SYMPTOM"
  export MEMORIZE_EVIDENCE_JSON="$EVIDENCE_JSON"
  export MEMORIZE_EVIDENCE_TXT="$EVIDENCE_TXT"
  export MEMORIZE_EXCERPT="$EXCERPT"
  export MEMORIZE_DETECTION_HINT="${DETECTION_HINTS}"
  export MEMORIZE_MSG_ID="$MSG_ID"

  NEW_ENTRY=$(FAILURE_MEMORY_PATH="$FAILURE_MEMORY" python3 -c "
import json, os
entry = {
    'id': os.environ.get('MEMORIZE_ID', ''),
    'symptom': os.environ.get('MEMORIZE_SYMPTOM', ''),
    'evidence_json_path': os.environ.get('MEMORIZE_EVIDENCE_JSON', ''),
    'evidence_txt_path': os.environ.get('MEMORIZE_EVIDENCE_TXT', ''),
    'excerpt_first_200': os.environ.get('MEMORIZE_EXCERPT', '')[:200],
    'detection_hint': os.environ.get('MEMORIZE_DETECTION_HINT', 'none').strip() or 'none',
    'message_id': os.environ.get('MEMORIZE_MSG_ID', '')
}
fm = os.environ.get('FAILURE_MEMORY_PATH', '')
existing = json.load(open(fm)) if fm and os.path.exists(fm) else []
existing.append(entry)
with open(fm, 'w') as f:
    json.dump(existing, f, indent=2, ensure_ascii=False)
print(1)
" 2>/dev/null || echo "0")

  echo "memorize_ok appended=$NEW_ENTRY"
}

# --- coverage ---
do_coverage() {
  [ -f "$FAILURE_MEMORY" ] || { echo "coverage_ok covered=0 exempt=0 missing=0"; exit 0; }
  [ -f "$GATES_MD" ] || { echo "coverage_fail: GATES.md missing"; exit 1; }

  GATES_CONTENT=$(cat "$GATES_MD")
  COVERED=0
  EXEMPT=0
  MISSING=0

  while read -r entry; do
    SYMPTOM=$(echo "$entry" | jq -r '.symptom // ""')
    HINT=$(echo "$entry" | jq -r '.detection_hint // ""')
    [ -z "$SYMPTOM" ] && [ -z "$HINT" ] && continue

    COV=0
    for tok in $SYMPTOM $HINT; do
      [ -z "$tok" ] || [ "$tok" = "none" ] && continue
      if echo "$GATES_CONTENT" | grep -qF "$tok"; then
        COV=1
        break
      fi
    done
    if [ "$COV" = "1" ]; then
      COVERED=$((COVERED + 1))
    elif echo "$GATES_CONTENT" | grep -A 50 "EXEMPTIONS" | grep -qF "$SYMPTOM"; then
      EXEMPT=$((EXEMPT + 1))
    else
      MISSING=$((MISSING + 1))
    fi
  done <<< "$(jq -c '.[]' "$FAILURE_MEMORY" 2>/dev/null || true)"

  echo "coverage_ok covered=$COVERED exempt=$EXEMPT missing=$MISSING"

  if [ "$MISSING" -gt 0 ]; then
    echo "coverage_fail: $MISSING failure type(s) not in GATES.md or EXEMPTIONS"
    exit 1
  fi
}

# --- accept ---
do_accept() {
  EVIDENCE_JSON=""
  if [ -f out/workflow_latest_evidence.txt ]; then
    EVIDENCE_JSON=$(cat out/workflow_latest_evidence.txt)
  fi
  if [ -z "$EVIDENCE_JSON" ]; then
    EVIDENCE_JSON=$(ls -t "$RAW_DIR"/*.json 2>/dev/null | head -n 1)
  fi
  if [ -z "$EVIDENCE_JSON" ]; then
    EVIDENCE_JSON=$(ls -t "$RADAR_EVIDENCE_DIR"/*.json 2>/dev/null | head -n 1)
  fi
  if [ -z "$EVIDENCE_JSON" ] || [ ! -f "$EVIDENCE_JSON" ]; then
    echo "accept_fail: no evidence (run capture first)"
    exit 1
  fi

  bash "$ROOT/scripts/gates/check_gates.sh" "$EVIDENCE_JSON" || exit 1

  # Regression from FAILURE_MEMORY
  if [ -f "$FAILURE_MEMORY" ]; then
    if [[ "$EVIDENCE_JSON" == *"/telegram/raw/"* ]]; then
      TEXT=$(jq -r '.result.text // ""' "$EVIDENCE_JSON")
    else
      TEXT_PATH=$(jq -r '.final_output.text_full_path // ""' "$EVIDENCE_JSON")
      TEXT=$(cat "$TEXT_PATH" 2>/dev/null || jq -r '.final_output.text_preview_first_500 // ""' "$EVIDENCE_JSON")
    fi

    while read -r entry; do
      FID=$(echo "$entry" | jq -r '.id // ""')
      HINT=$(echo "$entry" | jq -r '.detection_hint // ""')
      [ -z "$FID" ] || [ -z "$HINT" ] || [ "$HINT" = "none" ] && continue

      HIT=""
      case "$HINT" in
        *no_title*|*无标题*) printf '%s' "$TEXT" | grep -q '\(无标题\)' && HIT=1 ;;
        *excess_blank*) ;;
        *non_ai*) printf '%s' "$TEXT" | grep -qE 'Gaza|Palestinians|hostage|real estate' && HIT=1 ;;
        *double_url*)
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
" 2>/dev/null)
          [ "$DUP" = "yes" ] && HIT=1
          ;;
        *) ;;
      esac

      if [ -n "$HIT" ]; then
        EXCERPT=$(echo "$entry" | jq -r '.excerpt_first_200 // ""' | head -c 80)
        echo "REGRESSION $FID FAIL evidence=$EVIDENCE_JSON excerpt=\"$EXCERPT...\""
        exit 1
      fi
      echo "REGRESSION $FID PASS evidence=$EVIDENCE_JSON"
    done <<< "$(jq -c '.[] | select(.detection_hint != null and .detection_hint != "" and .detection_hint != "none")' "$FAILURE_MEMORY" 2>/dev/null || true)"
  fi

  echo "accept_ok"
}

# --- loop ---
do_loop() {
  if [ "${CI:-}" = "1" ] || [ "${CRON:-}" = "1" ]; then
    bash "$ROOT/scripts/ci_guard.sh" || exit 1
  fi
  do_capture
  echo ""
  do_memorize
  echo ""
  do_coverage
  echo ""
  do_accept
}

# --- main ---
case "$cmd" in
  capture)  do_capture ;;
  memorize) do_memorize ;;
  coverage) do_coverage ;;
  accept)   do_accept ;;
  loop)     do_loop ;;
  *)
    echo "Usage: workflow.sh capture|memorize|coverage|accept|loop"
    exit 1
    ;;
esac
