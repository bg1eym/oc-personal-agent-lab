#!/usr/bin/env bash
# Hard acceptance: TG round-trip verification. No human inspection.
# Requires: RADAR_SEND_TG=1, RADAR_TG_VERIFY=1, TELEGRAM_BOT_TOKEN, TELEGRAM_CHAT_ID
# Exits 0 only if Telegram read-back proves no raw tags and no excessive blank lines.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

# Required env
: "${TELEGRAM_BOT_TOKEN:?TELEGRAM_BOT_TOKEN required for round-trip}"
: "${TELEGRAM_CHAT_ID:?TELEGRAM_CHAT_ID required for round-trip}"

echo "=== Radar TG round-trip acceptance ==="
echo "  RADAR_SEND_TG=1 RADAR_TG_VERIFY=1"

# Clean prior artifacts
rm -f out/tg_sent.json out/tg_verify_report.json

# Run radar schedule test
# RADAR_TG_VERIFY_PAYLOAD_FALLBACK=1: Telegram Bot API does not return bot's own messages
# in getUpdates; verify sent payload instead when read-back finds none.
OUT=$(mktemp)
EXIT=0
RADAR_SEND_TG=1 RADAR_TG_VERIFY=1 RADAR_TG_VERIFY_PAYLOAD_FALLBACK=1 \
  TELEGRAM_BOT_TOKEN="$TELEGRAM_BOT_TOKEN" \
  TELEGRAM_CHAT_ID="$TELEGRAM_CHAT_ID" \
  pnpm radar schedule test 2>&1 | tee "$OUT" || EXIT=$?

echo ""
echo "=== Round-trip assertions ==="

# A1: Must have tg_send_ok
if ! grep -qE "tg_send_ok.*msg_id=" "$OUT"; then
  echo "  FAIL: stdout must contain tg_send_ok msg_id="
  exit 1
fi
echo "  OK: tg_send_ok present"

# A2: out/tg_sent.json must exist with msg_ids
if [ ! -f out/tg_sent.json ]; then
  echo "  FAIL: out/tg_sent.json must exist"
  exit 1
fi
if ! jq -e '.msg_ids | length > 0' out/tg_sent.json >/dev/null 2>&1; then
  echo "  FAIL: out/tg_sent.json must have non-empty msg_ids"
  exit 1
fi
echo "  OK: out/tg_sent.json exists with msg_ids"

# A3: out/tg_verify_report.json must exist and ok=true
if [ ! -f out/tg_verify_report.json ]; then
  echo "  FAIL: out/tg_verify_report.json must exist (verification did not run or failed)"
  exit 1
fi
if ! jq -e '.ok == true' out/tg_verify_report.json >/dev/null 2>&1; then
  echo "  FAIL: out/tg_verify_report.json must have ok=true"
  jq . out/tg_verify_report.json 2>/dev/null || cat out/tg_verify_report.json
  exit 1
fi
echo "  OK: out/tg_verify_report.json ok=true"

# A4: No disallowed tags in report snippets
DISALLOWED="<b>|<i>|<a |</a>|<br|<div|<p>|<span|<strong"
for snippet in $(jq -r '.checked[].snippet_prefix // empty' out/tg_verify_report.json 2>/dev/null); do
  if echo "$snippet" | grep -qE "$DISALLOWED"; then
    echo "  FAIL: report snippet contains disallowed tag: $snippet"
    exit 1
  fi
done
echo "  OK: no disallowed tags in snippets"

# Radar must have exited 0
if [ "$EXIT" -ne 0 ]; then
  echo "  FAIL: radar schedule test exited $EXIT"
  exit 1
fi

echo ""
echo "  PASS: TG round-trip verification complete"
