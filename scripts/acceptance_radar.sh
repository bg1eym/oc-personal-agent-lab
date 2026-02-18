#!/usr/bin/env bash
# Acceptance tests for radar entry unification + TG probe + Telegram HTML dialect.
# Covers: toolchain (Gate 0), fingerprint (Gate 1), deprecated entry (Gate 2), dry-run probe (Gate 3).
# For live probe: set TELEGRAM_BOT_TOKEN and TELEGRAM_CHAT_ID (valid format required).

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

# Valid token format for dry-run (digit:secret, 30+ chars after colon)
VALID_TOKEN="123456:ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghi_-012345"

# Gate 0: toolchain preflight — tsx must be available.
# Uses node_modules/.bin/tsx directly (pnpm exec can trigger ERR_PNPM_RECURSIVE_EXEC_FIRST_FAIL in workspaces).
echo "=== Radar acceptance Gate 0: toolchain ==="
TSX_BIN="$REPO_ROOT/node_modules/.bin/tsx"
if [ ! -f "$TSX_BIN" ]; then
  echo "  FAIL: tsx not found at node_modules/.bin/tsx (run: pnpm install)"
  echo "  tsx_path="
  exit 91
fi
OUT_TSX=$("$TSX_BIN" -e "console.log('tsx_ok')" 2>&1) || true
if ! echo "$OUT_TSX" | grep -qF "tsx_ok"; then
  echo "  FAIL: tsx not runnable"
  echo "$OUT_TSX"
  exit 91
fi
echo "  OK: tsx available"
echo "  toolchain_ok: tsx_path=$TSX_BIN"

# Gate 1: help — radar --help must exit 0 and show radar_entry + Usage
echo "=== Radar acceptance Gate 1: help ==="
EXIT_HELP=0
OUT_HELP=$(pnpm radar --help 2>&1) || EXIT_HELP=$?
if [ "$EXIT_HELP" -ne 0 ]; then
  echo "  FAIL: pnpm radar --help must exit 0 (got $EXIT_HELP)"
  echo "Output:"
  echo "$OUT_HELP"
  exit 1
fi
if ! echo "$OUT_HELP" | grep -qF "radar_entry:"; then
  echo "  FAIL: stdout must contain radar_entry:"
  echo "Output:"
  echo "$OUT_HELP"
  exit 1
fi
if ! echo "$OUT_HELP" | grep -qE "Usage:|radar_help:"; then
  echo "  FAIL: stdout must contain Usage: or radar_help:"
  echo "Output:"
  echo "$OUT_HELP"
  exit 1
fi
if ! echo "$OUT_HELP" | grep -qF "radar_fingerprint:"; then
  echo "  FAIL: stdout must contain radar_fingerprint:"
  echo "Output:"
  echo "$OUT_HELP"
  exit 1
fi
if ! echo "$OUT_HELP" | grep -qE "runner_repo=openclaw runner_pkg="; then
  echo "  FAIL: stdout must contain runner_repo=openclaw runner_pkg=..."
  echo "Output:"
  echo "$OUT_HELP"
  exit 1
fi
echo "  OK: radar_entry present"
echo "  OK: radar_fingerprint present"
echo "  OK: runner_repo/runner_pkg present"

# Gate 2a: wrong cwd must exit 10 (unit test)
echo "=== Radar acceptance Gate 2a: wrong cwd (unit test) ==="
EXIT_SENTINEL=0
pnpm vitest run --config vitest.unit.config.ts runtime/radar/fingerprint.test.ts -t "assertWorkspace" >/dev/null 2>&1 || EXIT_SENTINEL=$?
if [ "${EXIT_SENTINEL:-1}" -eq 0 ]; then
  echo "  OK: assertWorkspace exits 10 when not in repo"
else
  echo "  FAIL: sentinel unit test must pass"
  exit 1
fi

# Gate 2b: direct run_radar.ts is deprecated, exit 2
echo "=== Radar acceptance Gate 2b: deprecated run_radar entry ==="
EXIT_DIRECT=0
OUT_DIRECT=$("$TSX_BIN" runtime/radar/run_radar.ts schedule test 2>&1) || EXIT_DIRECT=$?
if [ "${EXIT_DIRECT:-0}" -eq 2 ] && echo "$OUT_DIRECT" | grep -qF "radar_deprecated_entry"; then
  echo "  OK: direct run_radar.ts exits 2 with deprecated message"
else
  echo "  FAIL: direct run_radar.ts must exit 2 with radar_deprecated_entry (got $EXIT_DIRECT)"
  echo "$OUT_DIRECT"
  exit 1
fi

# Entry verification (must pass)
echo "=== Radar acceptance: entry verification ==="
if grep '"radar"' package.json | grep -q 'node_modules/.bin/tsx' && grep '"radar"' package.json | grep -q 'bin_radar' && ! grep '"radar"' package.json | grep -q 'run_radar'; then
  echo "  OK: package.json radar script uses node_modules/.bin/tsx bin_radar.ts"
else
  echo "  FAIL: radar script must use node_modules/.bin/tsx runtime/radar/bin_radar.ts (not run_radar.ts)"
  grep '"radar"' package.json || true
  exit 1
fi

# Gate 3: dry-run probe (no network, must pass) - probe uses \n not <br>
echo "=== Radar acceptance Gate 3: dry-run tg probe ==="
OUT_DRY=$(
  RADAR_SEND_TG=1 \
    TELEGRAM_BOT_TOKEN="$VALID_TOKEN" TELEGRAM_CHAT_ID=-100 \
    pnpm radar tg probe 2>&1
) || true

must_contain() {
  if echo "$OUT_DRY" | grep -qF "$1"; then
    echo "  OK: stdout contains '$1'"
  else
    echo "  FAIL: stdout must contain '$1'"
    echo "Output:"
    echo "$OUT_DRY"
    exit 1
  fi
}

must_contain "tg_send:"
must_contain "parse_mode=HTML"
must_contain "isProbe=1"
must_contain "parse_mode=NONE"
must_contain "isProbe=0"
must_contain "tg_payload_html_checks:"
must_contain "hasTagB=1"
must_contain "hasBr=0"
must_contain "hasAnchor=1"
must_contain "hasEscapedTags=0"
must_contain "tg_payload_preview_path="
must_contain "tg_metrics:"

if echo "$OUT_DRY" | grep -qE "tg_send_failed|404|401|ECONNREFUSED|fetch failed"; then
  echo "  FAIL: dry-run must NOT show network errors"
  echo "$OUT_DRY"
  exit 1
fi
if echo "$OUT_DRY" | grep -qE 'text_prefix=.*<br'; then
  echo "  FAIL: dry-run probe must NOT contain <br in text_prefix"
  echo "$OUT_DRY"
  exit 1
fi
echo "  OK: no network errors in dry-run"
echo "  OK: probe html uses \\n not <br>"

# Gate 3a: payload preview must exist and pass constraints
echo "=== Radar acceptance Gate 3a: payload preview ==="
if [ ! -f out/tg_payload_preview.txt ]; then
  echo "  FAIL: out/tg_payload_preview.txt must exist after dry-run"
  exit 1
fi
if grep -qE '<br|&lt;br' out/tg_payload_preview.txt 2>/dev/null; then
  echo "  FAIL: preview must NOT contain <br"
  grep -n 'br' out/tg_payload_preview.txt || true
  exit 1
fi
# Max consecutive blank lines <= 1 (i.e. no more than \n\n)
if tr '\n' '\r' < out/tg_payload_preview.txt | grep -qF $'\r\r\r' 2>/dev/null; then
  echo "  FAIL: preview must NOT have 3+ consecutive newlines"
  exit 1
fi
if grep -qE '\[HTML_FALLBACK\]' out/tg_payload_preview.txt 2>/dev/null; then
  echo "  FAIL: normal probe run must NOT contain [HTML_FALLBACK]"
  exit 1
fi
echo "  OK: preview exists, no br, max newlines capped, no fallback in normal run"

# 2b) Dialect gate: disallowed tags trigger fallback (not exit)
echo "=== Radar acceptance 2b: dialect gate (unit test) ==="
EXIT_DIALECT=0
pnpm vitest run --config vitest.unit.config.ts runtime/radar/tg/send_tg.test.ts -t "div" >/dev/null 2>&1 || EXIT_DIALECT=$?
if [ "${EXIT_DIALECT:-1}" -eq 0 ]; then
  echo "  OK: send_tg dialect triggers fallback to NONE for disallowed tags"
else
  echo "  FAIL: dialect gate unit test must pass (exit $EXIT_DIALECT)"
  pnpm vitest run --config vitest.unit.config.ts runtime/radar/tg/send_tg.test.ts -t "div" 2>&1 || true
  exit 1
fi

# Gate 3b: forced-bad fixture must trigger fallback (unit test)
echo "=== Radar acceptance Gate 3b: fallback on bad HTML ==="
EXIT_FB=0
pnpm vitest run --config vitest.unit.config.ts runtime/radar/tg/send_tg.test.ts -t "fallback" >/dev/null 2>&1 || EXIT_FB=$?
if [ "${EXIT_FB:-1}" -eq 0 ]; then
  echo "  OK: fallback unit tests pass (disallowed/escaped tags -> NONE)"
else
  echo "  FAIL: fallback tests must pass"
  pnpm vitest run --config vitest.unit.config.ts runtime/radar/tg/send_tg.test.ts -t "fallback" 2>&1 || true
  exit 1
fi

# Gate 4: RADAR_TG_FORCE_BAD_BR=1 — sender sanitizes br, payload hasBr=0
echo "=== Radar acceptance Gate 4: TG sanitize (RADAR_TG_FORCE_BAD_BR) ==="
EXIT_BR=0
OUT_BR=$(
  RADAR_SEND_TG=1 RADAR_TG_FORCE_BAD_BR=1 \
    TELEGRAM_BOT_TOKEN="$VALID_TOKEN" TELEGRAM_CHAT_ID=-100 \
    pnpm radar tg probe 2>&1
) || EXIT_BR=$?
if [ "${EXIT_BR:-0}" -eq 0 ] && echo "$OUT_BR" | grep -q "tg_sanitize: br_replaced=" && echo "$OUT_BR" | grep -q "hasBr=0"; then
  echo "  OK: RADAR_TG_FORCE_BAD_BR=1 sanitized, payload hasBr=0"
else
  echo "  FAIL: RADAR_TG_FORCE_BAD_BR=1 must sanitize and show hasBr=0 (got exit $EXIT_BR)"
  echo "$OUT_BR"
  exit 1
fi

# 2c) tg_last_text.txt and tg_latest.html (dry-run) must not contain <br
echo "=== Radar acceptance 2c: tg_last_text.txt no br ==="
if [ -f out/tg_last_text.txt ]; then
  if grep -qE '<br|&lt;br' out/tg_last_text.txt 2>/dev/null; then
    echo "  FAIL: out/tg_last_text.txt must NOT contain br tag"
    grep -n 'br' out/tg_last_text.txt || true
    exit 1
  fi
  echo "  OK: out/tg_last_text.txt contains no br tag"
else
  echo "  OK: (out/tg_last_text.txt not present, skip)"
fi
echo "=== Radar acceptance 2d: out/tg_latest.html no br ==="
if [ -f out/tg_latest.html ]; then
  if grep -qE '<br|&lt;br' out/tg_latest.html 2>/dev/null; then
    echo "  FAIL: out/tg_latest.html must NOT contain br tag"
    grep -n 'br' out/tg_latest.html || true
    exit 1
  fi
  echo "  OK: out/tg_latest.html contains no br tag"
else
  echo "  OK: (out/tg_latest.html not present, skip)"
fi

# 3) Config missing (must hard-fail exit 2)
echo "=== Radar acceptance 3: config missing hard-fail ==="
EXIT_CODE=0
OUT_MISSING=$(
  unset TELEGRAM_BOT_TOKEN TELEGRAM_CHAT_ID TG_BOT_TOKEN TG_CHAT_ID RADAR_TG_TOKEN RADAR_TG_CHAT_ID 2>/dev/null || true
  RADAR_SEND_TG=1 pnpm radar tg probe 2>&1
) || EXIT_CODE=$?

if [ "${EXIT_CODE:-0}" -eq 2 ] && echo "$OUT_MISSING" | grep -qF "tg_config_missing:"; then
  echo "  OK: config missing prints tg_config_missing and exits 2"
else
  echo "  FAIL: must output tg_config_missing and exit code 2 (got $EXIT_CODE)"
  echo "$OUT_MISSING"
  exit 1
fi

echo "=== All acceptance checks passed ==="
