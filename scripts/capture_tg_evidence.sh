#!/usr/bin/env bash
# Capture real Telegram send evidence. Uses production send path (radar tg probe).
# Writes: out/evidence/telegram/raw/<timestamp>_<run_id>.json + .txt
# Requires: TELEGRAM_BOT_TOKEN, TELEGRAM_CHAT_ID

set -euo pipefail

ROOT="${OPENCLAW_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
cd "$ROOT"

if [ -z "${TELEGRAM_BOT_TOKEN:-}" ] || [ -z "${TELEGRAM_CHAT_ID:-}" ]; then
  echo "capture_fail: TELEGRAM_BOT_TOKEN and TELEGRAM_CHAT_ID required"
  exit 1
fi

RAW_DIR="$ROOT/out/evidence/telegram/raw"
mkdir -p "$RAW_DIR"

# Run real send (same path as production)
# CAPTURE_DEMO_BAD=no_title|double_link|non_ai: send bad message for FAIL testing
if [ -n "${CAPTURE_DEMO_BAD:-}" ]; then
  CAPTURE_DEMO_BAD="${CAPTURE_DEMO_BAD}" pnpm -C "$ROOT" exec tsx scripts/capture_tg_demo_bad.ts 2>&1 | tee out/capture_tg_stdout.txt || true
else
  CAPTURE_TG_RAW=1 RADAR_SEND_TG=1 pnpm -C "$ROOT" -s radar tg probe 2>&1 | tee out/capture_tg_stdout.txt || true
fi

# Find latest raw JSON (from capture_tg_raw_json= line or newest file)
EVIDENCE_JSON=""
if grep -q "capture_tg_raw_json=" out/capture_tg_stdout.txt 2>/dev/null; then
  EVIDENCE_JSON=$(grep "capture_tg_raw_json=" out/capture_tg_stdout.txt | tail -1 | sed 's/.*capture_tg_raw_json=//')
fi
if [ -z "$EVIDENCE_JSON" ] || [ ! -f "$EVIDENCE_JSON" ]; then
  EVIDENCE_JSON=$(ls -t "$RAW_DIR"/*.json 2>/dev/null | head -n 1)
fi
if [ -z "$EVIDENCE_JSON" ] || [ ! -f "$EVIDENCE_JSON" ]; then
  echo "capture_fail: no raw evidence JSON produced"
  exit 1
fi

# Build txt snapshot
EVIDENCE_TXT="${EVIDENCE_JSON%.json}.txt"
TEXT=$(jq -r '.result.text // ""' "$EVIDENCE_JSON")
MSG_ID=$(jq -r '.result.message_id // ""' "$EVIDENCE_JSON")

# Newline stats
NEWLINE_COUNT=$(printf '%s' "$TEXT" | tr -cd '\n' | wc -c | tr -d ' ')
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

# Link stats
URL_COUNT=$(printf '%s' "$TEXT" | grep -oE 'https?://[^\s\)]+' | wc -l | tr -d ' ')
# Duplicate URL detection: same URL in one item block
DUP_LINKS=""
if [ "$URL_COUNT" -gt 1 ] 2>/dev/null; then
  DUP_LINKS=$(printf '%s' "$TEXT" | python3 -c "
import sys, re
s = sys.stdin.read()
urls = re.findall(r'https?://[^\s\)]+', s)
seen = {}
for u in urls:
    u = u.rstrip('.,;:)')
    if u in seen:
        print('duplicate:', u[:60])
        break
    seen[u] = 1
" 2>/dev/null || echo "")
fi

# Title missing
TITLE_MISSING=""
if printf '%s' "$TEXT" | grep -qE '\(无标题\)|^Source:|^Link:'; then
  if printf '%s' "$TEXT" | grep -q '\(无标题\)'; then
    TITLE_MISSING="(无标题) found"
  fi
fi

# AI relevance screening
AI_RELEVANCE_HIT=""
if printf '%s' "$TEXT" | grep -qE 'Gaza|Palestinians|hostage|real estate'; then
  AI_RELEVANCE_HIT=$(printf '%s' "$TEXT" | grep -oE 'Gaza|Palestinians|hostage|real estate' | head -1)
fi

{
  echo "message_id: $MSG_ID"
  echo "---"
  echo "text (original):"
  echo "$TEXT"
  echo "---"
  echo "newline_count: $NEWLINE_COUNT"
  echo "max_consecutive_blank_lines: $MAX_BLANK"
  echo "url_count: $URL_COUNT"
  echo "duplicate_links: ${DUP_LINKS:-none}"
  echo "title_missing: ${TITLE_MISSING:-none}"
  echo "ai_relevance_hit: ${AI_RELEVANCE_HIT:-none}"
} > "$EVIDENCE_TXT"

echo "capture_ok evidence_json=$EVIDENCE_JSON evidence_txt=$EVIDENCE_TXT"
