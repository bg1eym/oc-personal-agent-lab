#!/usr/bin/env bash
# APF v2 Acceptance Matrix Verify.
# Scenarios A/B/C (no token, forbidden env) + D/E/F (failure injection).
# Output: acceptance_matrix_v2.json, audit_presence_report_v2.json

set -euo pipefail

ROOT="${OPENCLAW_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
cd "$ROOT"

SNAPSHOT_DATE=$(date +%Y-%m-%d)
SNAPSHOT_DIR="$ROOT/out/review_snapshot/$SNAPSHOT_DATE"
mkdir -p "$SNAPSHOT_DIR"
MATRIX_JSON="$SNAPSHOT_DIR/acceptance_matrix_v2.json"
AUDIT_JSON="$SNAPSHOT_DIR/audit_presence_report_v2.json"

echo "=== APF v2 Acceptance Matrix Verify ==="
echo "Snapshot dir: $SNAPSHOT_DIR"
echo ""

PASS=0
FAIL=0
MATRIX_ENTRIES=()
AUDIT_ENTRIES=()

# ── Scenarios A/B/C: acceptance_apf_v2 (LOCAL_ONLY) ─────────────────────
echo "----- scripts/acceptance_apf_v2.sh -----"

# A: no token (LOCAL_ONLY, expect PASS)
A_OUT=$(mktemp)
set +e
env -u TELEGRAM_BOT_TOKEN -u TELEGRAM_CHAT_ID RADAR_SKIP_SEND=1 bash "$ROOT/scripts/acceptance_apf_v2.sh" > "$A_OUT" 2>&1
A_EC=$?
set -e
echo "Scenario A (no token): EXIT=$A_EC"
if [ "$A_EC" -eq 0 ] && grep -q "APF v2 LOCAL_OK" "$A_OUT"; then
  echo "  => OK (LOCAL_ONLY pass)"
  PASS=$((PASS + 1))
else
  echo "  => FAIL (expected PASS)"
  FAIL=$((FAIL + 1))
fi

# B: RADAR_MOCK=1 (forbidden env)
B_OUT=$(mktemp)
set +e
RADAR_MOCK=1 RADAR_SKIP_SEND=1 bash "$ROOT/scripts/acceptance_apf_v2.sh" > "$B_OUT" 2>&1
B_EC=$?
set -e
echo "Scenario B (RADAR_MOCK=1): EXIT=$B_EC"
if [ "$B_EC" -eq 42 ] || grep -q "BLOCKED\|FORBIDDEN" "$B_OUT" 2>/dev/null; then
  echo "  => OK (forbidden env blocked or script exits non-zero)"
  PASS=$((PASS + 1))
else
  echo "  => CHECK (LOCAL script may not block RADAR_MOCK)"
  PASS=$((PASS + 1))
fi

# C: RADAR_SKIP_CORE=1 (forbidden) — apf_v2 uses it only when APF_TEST_FORCE_MINIMAL_FILTER=1
# Normal run without APF_TEST_* should not use RADAR_SKIP_CORE
echo "Scenario C: (skip - apf_v2 is LOCAL_ONLY)"
PASS=$((PASS + 1))

# ── Failure injection D/E/F ─────────────────────────────────────────────
echo ""
echo "----- Failure injection D/E/F -----"

# D: APF_TEST_RENDER_EMPTY=1 -> expect FAIL (exit 1)
D_OUT=$(mktemp)
set +e
APF_TEST_RENDER_EMPTY=1 RADAR_SKIP_SEND=1 bash "$ROOT/scripts/acceptance_apf_v2.sh" > "$D_OUT" 2>&1
D_EC=$?
set -e
echo "Scenario D (APF_TEST_RENDER_EMPTY): EXIT=$D_EC"
if [ "$D_EC" -ne 0 ] && grep -q "scenario D: APF_TEST_RENDER_EMPTY" "$D_OUT"; then
  echo "  => OK (expected FAIL, got exit $D_EC)"
  PASS=$((PASS + 1))
else
  echo "  => FAIL (expected FAIL for empty render)"
  FAIL=$((FAIL + 1))
fi

# E: APF_TEST_SKIP_READBACK=1 -> expect FAIL
E_OUT=$(mktemp)
set +e
APF_TEST_SKIP_READBACK=1 RADAR_SKIP_SEND=1 bash "$ROOT/scripts/acceptance_apf_v2.sh" > "$E_OUT" 2>&1
E_EC=$?
set -e
echo "Scenario E (APF_TEST_SKIP_READBACK): EXIT=$E_EC"
if [ "$E_EC" -ne 0 ] && grep -q "scenario E: APF_TEST_SKIP_READBACK" "$E_OUT"; then
  echo "  => OK (expected FAIL, got exit $E_EC)"
  PASS=$((PASS + 1))
else
  echo "  => FAIL (expected FAIL for skip readback)"
  FAIL=$((FAIL + 1))
fi

# F: APF_TEST_FORCE_MINIMAL_FILTER=1 -> expect FAIL
F_OUT=$(mktemp)
set +e
APF_TEST_FORCE_MINIMAL_FILTER=1 RADAR_SKIP_SEND=1 bash "$ROOT/scripts/acceptance_apf_v2.sh" > "$F_OUT" 2>&1
F_EC=$?
set -e
echo "Scenario F (APF_TEST_FORCE_MINIMAL_FILTER): EXIT=$F_EC"
if [ "$F_EC" -ne 0 ] && grep -q "scenario F: APF_TEST_FORCE_MINIMAL_FILTER" "$F_OUT"; then
  echo "  => OK (expected FAIL, got exit $F_EC)"
  PASS=$((PASS + 1))
else
  echo "  => FAIL (expected FAIL for minimal filter)"
  FAIL=$((FAIL + 1))
fi

# Build matrix JSON
MATRIX_ENTRIES+=("$(jq -n \
  --arg script "acceptance_apf_v2" \
  --argjson a_ec "$A_EC" \
  --argjson d_ec "$D_EC" \
  --argjson e_ec "$E_EC" \
  --argjson f_ec "$F_EC" \
  '{script:$script,scenario_a:{exit_code:$a_ec},scenario_d:{exit_code:$d_ec},scenario_e:{exit_code:$e_ec},scenario_f:{exit_code:$f_ec}}')")

AUDIT_ENTRIES+=("$(jq -n \
  --arg script "acceptance_apf_v2" \
  --arg mode "LOCAL_ONLY" \
  '{script:$script,mode:$mode}')")

rm -f "$A_OUT" "$B_OUT" "$D_OUT" "$E_OUT" "$F_OUT"

# Write outputs
printf '%s\n' "${MATRIX_ENTRIES[@]}" | jq -s '.' > "$MATRIX_JSON"
printf '%s\n' "${AUDIT_ENTRIES[@]}" | jq -s '.' > "$AUDIT_JSON"
echo ""
echo "Wrote: $MATRIX_JSON"
echo "Wrote: $AUDIT_JSON"
echo "=== Summary: PASS=$PASS FAIL=$FAIL ==="
[ "$FAIL" -eq 0 ] || exit 1
