#!/usr/bin/env bash
# R3 acceptance: Radar TG plain text only.
# Gate 1: meta test (no sendMessage bypass)
# Gate 2: rg scan 0 matches (<b>/<i>/<a/<br forbidden in send path)
# Gate 3: real send + evidence check (requires TELEGRAM_BOT_TOKEN, TELEGRAM_CHAT_ID)

set -e

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

echo "=== Gate 1: meta test ==="
pnpm exec vitest run runtime/radar/tg/send_tg.meta.test.ts --reporter=verbose
echo "Gate 1 OK"

echo ""
echo "=== Gate 2: rg scan (0 matches for <b>/<i>/<a/<br in radar TG send path) ==="
# Scan only radar TG send path: runtime/radar + plaintext_safe (exclude tests)
MATCHES=$(rg -l --glob '!*.test.ts' --glob '!*.meta.test.ts' \
  '<b>|</b>|<i>|</i>|<a |</a>|<br' \
  runtime/radar src/telegram-integration/plaintext_safe.ts 2>/dev/null || true)
if [ -n "$MATCHES" ]; then
  echo "FAIL: found angle-bracket/br literals in send path:"
  echo "$MATCHES"
  exit 1
fi
echo "Gate 2 OK"

echo ""
echo "=== Gate 3: real send + evidence check ==="
if [ -z "${TELEGRAM_BOT_TOKEN:-}" ] || [ -z "${TELEGRAM_CHAT_ID:-}" ]; then
  echo "SKIP Gate 3: TELEGRAM_BOT_TOKEN and TELEGRAM_CHAT_ID required for real send"
  echo "Set env and re-run to validate evidence ledger."
  exit 0
fi

RADAR_SEND_TG=1 pnpm radar tg probe

EVIDENCE_DIR="$REPO_ROOT/out/evidence/telegram"
if [ ! -d "$EVIDENCE_DIR" ]; then
  echo "FAIL: evidence dir not found: $EVIDENCE_DIR"
  exit 1
fi

LATEST=$(ls -t "$EVIDENCE_DIR"/*.json 2>/dev/null | head -1)
if [ -z "$LATEST" ]; then
  echo "FAIL: no evidence file found in $EVIDENCE_DIR"
  exit 1
fi

echo "Checking evidence: $LATEST"
PLAINTEXT_STRICT=$(jq -r '.contract.plaintext_strict // empty' "$LATEST")
PAYLOAD_ANGLE=$(jq -r '.payload.contains_angle_brackets // true' "$LATEST")
RESPONSE_ANGLE=$(jq -r '.response.contains_angle_brackets // true' "$LATEST")
CONTRACT_PASS=$(jq -r '.contract.pass // false' "$LATEST")

FAIL=0
if [ "$PLAINTEXT_STRICT" != "true" ]; then
  echo "FAIL: contract.plaintext_strict != true (got: $PLAINTEXT_STRICT)"
  FAIL=1
fi
if [ "$PAYLOAD_ANGLE" != "false" ]; then
  echo "FAIL: payload.contains_angle_brackets != false (got: $PAYLOAD_ANGLE)"
  FAIL=1
fi
if [ "$RESPONSE_ANGLE" != "false" ]; then
  echo "FAIL: response.contains_angle_brackets != false (got: $RESPONSE_ANGLE)"
  FAIL=1
fi
if [ "$CONTRACT_PASS" != "true" ]; then
  echo "FAIL: contract.pass != true (got: $CONTRACT_PASS)"
  FAIL=1
fi

if [ $FAIL -eq 1 ]; then
  echo "Evidence content:"
  jq . "$LATEST"
  exit 1
fi

echo "Gate 3 OK"
echo ""
echo "All gates passed."
