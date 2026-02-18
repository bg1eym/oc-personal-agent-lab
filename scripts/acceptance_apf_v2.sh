#!/usr/bin/env bash
# APF v2 Acceptance — LOCAL_ONLY. Runs orchestrator, verifies artifacts + provenance.
# Supports failure injection via APF_TEST_RENDER_EMPTY, APF_TEST_SKIP_READBACK, APF_TEST_FORCE_MINIMAL_FILTER.
# These test envs must be BLOCKED in TG_E2E (handled by matrix verify).

set -euo pipefail

ROOT="${OPENCLAW_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
cd "$ROOT"

echo "MODE: LOCAL_ONLY"
echo "=== APF v2 Acceptance ==="

# Run orchestrator (no TG send)
RADAR_SKIP_SEND=1 pnpm radar apf-run 2>&1 | tee /tmp/apf_run.log || true

RUN_ID=$(ls -t "$ROOT/out/artifacts" 2>/dev/null | head -1)
if [ -z "$RUN_ID" ]; then
  RUN_ID=$(grep -a 'apf_run_id=' /tmp/apf_run.log 2>/dev/null | tail -1 | sed 's/.*apf_run_id=//' | tr -d '\r\n ')
fi
if [ -z "$RUN_ID" ]; then
  echo "FAIL: no run_id from orchestrator"
  exit 1
fi

ARTIFACTS_DIR="$ROOT/out/artifacts/$RUN_ID"
echo "run_id: $RUN_ID"
echo "artifacts_dir: $ARTIFACTS_DIR"

# Gate 1: artifacts dir exists
if [ ! -d "$ARTIFACTS_DIR" ]; then
  echo "GATE FAIL: artifacts dir missing"
  exit 1
fi
echo "GATE 1 OK: artifacts dir exists"

# Gate 2: renderer output non-empty (scenario D: APF_TEST_RENDER_EMPTY=1 -> expect FAIL)
RENDERED="$ARTIFACTS_DIR/renderer/rendered_text.txt"
if [ ! -f "$RENDERED" ]; then
  echo "GATE FAIL: renderer/rendered_text.txt missing"
  exit 1
fi
RENDER_LEN=$(wc -c < "$RENDERED" | tr -d ' ')
if [ "$RENDER_LEN" -lt 10 ]; then
  echo "GATE FAIL: renderer output empty or minimal (scenario D: APF_TEST_RENDER_EMPTY)"
  exit 1
fi
echo "GATE 2 OK: renderer output non-empty (bytes=$RENDER_LEN)"

# Gate 3: readback non-empty (scenario E: APF_TEST_SKIP_READBACK=1 -> expect FAIL)
READBACK="$ARTIFACTS_DIR/sender/readback_text.txt"
if [ ! -f "$READBACK" ]; then
  echo "GATE FAIL: sender/readback_text.txt missing"
  exit 1
fi
RB_LEN=$(wc -c < "$READBACK" | tr -d ' ')
if [ "$RB_LEN" -lt 5 ]; then
  echo "GATE FAIL: readback empty (scenario E: APF_TEST_SKIP_READBACK)"
  exit 1
fi
echo "GATE 3 OK: readback non-empty (bytes=$RB_LEN)"

# Gate 4: filter coverage (scenario F: filter <=1 with sources_raw>5 -> FAIL)
SOURCES_RAW="$ARTIFACTS_DIR/fetcher/sources_raw.json"
FILTERED="$ARTIFACTS_DIR/filter_rank/filtered_items.json"
if [ -f "$SOURCES_RAW" ] && [ -f "$FILTERED" ]; then
  SRC_CNT=$(jq -r '.item_count // 0' "$SOURCES_RAW" 2>/dev/null || echo 0)
  FLT_CNT=$(jq -r '.item_count // 0' "$FILTERED" 2>/dev/null || echo 0)
  if [ "$SRC_CNT" -gt 5 ] && [ "$FLT_CNT" -le 1 ]; then
    echo "GATE FAIL: filter output <=1 with sources_raw=$SRC_CNT (scenario F: APF_TEST_FORCE_MINIMAL_FILTER)"
    exit 1
  fi
fi
echo "GATE 4 OK: filter coverage acceptable"

# Gate 5: evidence_manifest provenance chain
MANIFEST="$ARTIFACTS_DIR/evidence_manifest.json"
if [ ! -f "$MANIFEST" ]; then
  echo "GATE FAIL: evidence_manifest.json missing"
  exit 1
fi
RENDER_SHA=$(jq -r '.provenance.render_sha // empty' "$MANIFEST")
SEND_SHA=$(jq -r '.provenance.send_sha // empty' "$MANIFEST")
RB_SHA=$(jq -r '.provenance.readback_sha // empty' "$MANIFEST")
if [ -z "$RENDER_SHA" ] || [ -z "$SEND_SHA" ]; then
  echo "GATE FAIL: provenance chain incomplete (render_sha=$RENDER_SHA send_sha=$SEND_SHA)"
  exit 1
fi
echo "GATE 5 OK: provenance chain present (render_sha=$RENDER_SHA send_sha=$SEND_SHA readback_sha=$RB_SHA)"

# Gate 6: Role boundary — renderer must not have send artifacts
if [ -f "$ARTIFACTS_DIR/renderer/send_response_raw.json" ] || [ -f "$ARTIFACTS_DIR/renderer/sent_text.txt" ]; then
  echo "GATE FAIL: renderer must not produce send artifacts (role boundary)"
  exit 1
fi
echo "GATE 6 OK: role boundary (renderer has no send artifacts)"

echo "APF v2 LOCAL_OK (no TG E2E)"
