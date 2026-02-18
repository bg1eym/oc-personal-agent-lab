#!/usr/bin/env bash
# Acceptance tests for Telegram sending contract.
# Validates: single exit, no raw HTML in delivered text, evidence ledger.
# For real send gate: set TELEGRAM_BOT_TOKEN and TELEGRAM_CHAT_ID.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"
EVIDENCE_DIR="$REPO_ROOT/out/evidence/telegram"

echo "=== Telegram contract acceptance ==="

# Gate 1: meta test — no .sendMessage( except in send_unified
echo "=== Gate 1: no direct sendMessage outside send_unified ==="
pnpm vitest run --config vitest.unit.config.ts src/telegram-integration/send-unified.meta.test.ts >/dev/null 2>&1 || {
  echo "  FAIL: meta test must pass (no .sendMessage outside send_unified)"
  exit 1
}
echo "  OK: meta test passed"

# Gate 2: unit tests — send_unified, delivery
echo "=== Gate 2: send_unified + delivery unit tests ==="
pnpm vitest run --config vitest.unit.config.ts src/telegram-integration/send_unified.test.ts src/telegram/bot/delivery.test.ts >/dev/null 2>&1 || {
  echo "  FAIL: unit tests must pass"
  exit 1
}
echo "  OK: unit tests passed"

# Gate 3: real send (requires TELEGRAM_BOT_TOKEN, TELEGRAM_CHAT_ID)
echo "=== Gate 3: real TG send + evidence verification ==="
if [ -z "${TELEGRAM_BOT_TOKEN:-}" ] || [ -z "${TELEGRAM_CHAT_ID:-}" ]; then
  echo "  SKIP: TELEGRAM_BOT_TOKEN and TELEGRAM_CHAT_ID not set (set for real send gate)"
  echo "  OK: dry-run gates passed"
  exit 0
fi

# Clear previous evidence
rm -rf "$EVIDENCE_DIR"
mkdir -p "$EVIDENCE_DIR"

# Run real send
EXIT_PROBE=0
OUT_PROBE=$(
  RADAR_SEND_TG=1 TELEGRAM_BOT_TOKEN="$TELEGRAM_BOT_TOKEN" TELEGRAM_CHAT_ID="$TELEGRAM_CHAT_ID" \
    pnpm radar tg probe 2>&1
) || EXIT_PROBE=$?

if [ "$EXIT_PROBE" -ne 0 ]; then
  echo "  FAIL: pnpm radar tg probe must exit 0 (got $EXIT_PROBE)"
  echo "$OUT_PROBE"
  exit 1
fi

# Assert evidence files exist
EVIDENCE_FILES=("$EVIDENCE_DIR"/*.json)
if [ ! -f "${EVIDENCE_FILES[0]}" ]; then
  echo "  FAIL: no evidence file in $EVIDENCE_DIR"
  ls -la "$EVIDENCE_DIR" 2>/dev/null || true
  exit 1
fi
echo "  OK: evidence files exist ($(ls -1 "$EVIDENCE_DIR"/*.json 2>/dev/null | wc -l | tr -d ' ') files)"

# Assert each evidence file passes contract
for EF in "$EVIDENCE_DIR"/*.json; do
  [ -f "$EF" ] || continue
  CONTAINS_RAW=$(jq -r '.metrics.contains_raw_tag_in_returned_text' "$EF" 2>/dev/null || echo "null")
  if [ "$CONTAINS_RAW" = "true" ]; then
    echo "  FAIL: $EF metrics.contains_raw_tag_in_returned_text must be false"
    jq . "$EF" 2>/dev/null || cat "$EF"
    exit 1
  fi

  PARSE_MODE=$(jq -r '.payload.parse_mode' "$EF" 2>/dev/null || echo "")
  RETURNED=$(jq -r '.response.returned_text_preview_first_200' "$EF" 2>/dev/null || echo "")
  # When parse_mode=NONE, user sees raw text — must not contain HTML tags
  if [ "$PARSE_MODE" = "NONE" ] && echo "$RETURNED" | grep -qE '<b|<a|<i|<br'; then
    echo "  FAIL: $EF parse_mode=NONE but returned_text contains raw tags"
    echo "  excerpt: $RETURNED"
    exit 1
  fi

  if [ "$PARSE_MODE" = "HTML" ]; then
    ENTITIES=$(jq -r '.response.entities_present' "$EF" 2>/dev/null || echo "false")
    if [ "$ENTITIES" != "true" ]; then
      echo "  WARN: parse_mode=HTML but entities_present=false (Telegram may not return entities in sendMessage response)"
    fi
  fi
done
echo "  OK: all evidence files pass contract"

echo "=== All Telegram contract gates passed ==="
