#!/usr/bin/env bash
# Auditable Radar Pipeline-Bound Acceptance v2 — Immutable E2E Contract
#
# Every run produces tamper-evident artifacts under out/audit/<run_id>/.
# Gates are bound to REAL pipeline output via provenance sha256 chain.
# Layout validation uses ONLY TG readback text.
# Render manifest is REQUIRED evidence.
# Anti-cheat rules prevent placeholder/stale data.
#
# Exit codes (from HARD_RULES.json):
#   0  = PASS  (real pipeline + TG send + readback + all gates OK)
#   1  = FAIL  (pipeline ran but gates failed)
#   42 = BLOCKED (missing token/chat_id or forbidden env var)

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

# ── Validate HARD_RULES.json presence (immutable contract) ───────────
HARD_RULES="$ROOT/environment/HARD_RULES.json"
if [ ! -f "$HARD_RULES" ]; then
  echo "FATAL: environment/HARD_RULES.json missing — cannot enforce contract"
  exit 1
fi
if ! jq empty "$HARD_RULES" 2>/dev/null; then
  echo "FATAL: environment/HARD_RULES.json is invalid JSON"
  exit 1
fi
HR_IMMUTABLE=$(jq -r '.immutable // false' "$HARD_RULES")
HR_VERSION=$(jq -r '.version // "?"' "$HARD_RULES")
if [ "$HR_IMMUTABLE" != "true" ]; then
  echo "FATAL: HARD_RULES.json immutable=false — contract not enforced"
  exit 1
fi

# ── Forbidden env vars (R0) — from config + hardcoded superset ──────
FORBIDDEN_VARS=(RADAR_SKIP_CORE MOCK DRY_RUN PREVIEW TG_MOCK RADAR_MOCK RADAR_DRYRUN RADAR_DRY_RUN RADAR_PREVIEW TG_DRYRUN)

# ── Generate run_id FIRST (R1) ──────────────────────────────────────
RUN_ID="$(date +%s)-$$-$(head -c 4 /dev/urandom | od -An -tx1 | tr -d ' \n')"
AUDIT_DIR="$ROOT/out/audit/$RUN_ID"
mkdir -p "$AUDIT_DIR"

DECISIONS="$AUDIT_DIR/decisions.jsonl"
COMMANDS_LOG="$AUDIT_DIR/commands.log"
SUMMARY="$AUDIT_DIR/summary.json"
ACCEPTANCE_LOG="$AUDIT_DIR/acceptance.log"

: > "$DECISIONS"
: > "$COMMANDS_LOG"

FAILURE_MEMORY="${ROOT}/environment/FAILURE_MEMORY.json"
ITERATION_LEDGER="${ROOT}/environment/ITERATION_LEDGER.json"

GATES_RUN=()
GATES_FAILED=()
PIPELINE_RUN_ID=""
EVIDENCE_DIR=""
MSG_ID=""
PIPELINE_VERIFIED=false
PROVENANCE_VERIFIED=false
LAYOUT_VERIFIED=false
RENDER_MANIFEST_VERIFIED=false

# ── Audit helpers ────────────────────────────────────────────────────

log_cmd() {
  local cmd="$1" cwd="$2" rc="$3"
  printf '[%s] cwd=%s exit=%s cmd=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$cwd" "$rc" "$cmd" >> "$COMMANDS_LOG"
}

log_decision() {
  local json="$1"
  echo "$json" >> "$DECISIONS"
}

ts() { date -u +%Y-%m-%dT%H:%M:%SZ; }

write_summary() {
  local verdict="$1" exit_code="$2"
  local gates_run_str gates_failed_str
  if [ ${#GATES_RUN[@]} -gt 0 ]; then
    gates_run_str=$(printf '%s\n' "${GATES_RUN[@]}" | jq -R . | jq -s .)
  else
    gates_run_str="[]"
  fi
  if [ ${#GATES_FAILED[@]} -gt 0 ]; then
    gates_failed_str=$(printf '%s\n' "${GATES_FAILED[@]}" | jq -R . | jq -s .)
  else
    gates_failed_str="[]"
  fi
  jq -n \
    --arg run_id "$RUN_ID" \
    --arg started_at "$STARTED_AT" \
    --arg finished_at "$(ts)" \
    --arg verdict "$verdict" \
    --argjson exit_code "$exit_code" \
    --arg pipeline_run_id "${PIPELINE_RUN_ID:-}" \
    --argjson gates_run "$gates_run_str" \
    --argjson gates_failed "$gates_failed_str" \
    --arg evidence_dir "${EVIDENCE_DIR:-}" \
    --arg audit_dir "$AUDIT_DIR" \
    --argjson pipeline_verified "${PIPELINE_VERIFIED:-false}" \
    --argjson provenance_verified "${PROVENANCE_VERIFIED:-false}" \
    --argjson layout_verified "${LAYOUT_VERIFIED:-false}" \
    --argjson render_manifest_verified "${RENDER_MANIFEST_VERIFIED:-false}" \
    --arg status "$verdict" \
    --arg hard_rules_version "$HR_VERSION" \
    '{run_id:$run_id,started_at:$started_at,finished_at:$finished_at,verdict:$verdict,status:$status,exit_code:$exit_code,pipeline_run_id:$pipeline_run_id,gates_run:$gates_run,gates_failed:$gates_failed,evidence_dir:$evidence_dir,audit_dir:$audit_dir,pipeline_verified:$pipeline_verified,provenance_verified:$provenance_verified,layout_verified:$layout_verified,render_manifest_verified:$render_manifest_verified,hard_rules_version:$hard_rules_version}' \
    > "$SUMMARY"
}

blocked_exit() {
  local reason="$1"
  write_summary "BLOCKED" 42
  echo "$reason"
  exit 42
}

gate_fail() {
  local gate="$1" msg="$2"
  GATES_FAILED+=("$gate")
  if [ -n "${PIPELINE_RUN_ID:-}" ] && [ -n "${EVIDENCE_DIR:-}" ]; then
    local gr=""
    if [ ${#GATES_RUN[@]} -gt 0 ]; then gr=$(IFS=,; echo "${GATES_RUN[*]}"); fi
    append_failure_memory "$msg" "radar_pipeline_bound/$gate"
    append_ledger "FAIL: $gate — $msg" "$gr" "$gate"
  fi
  write_summary "FAIL" 1
  echo "FAIL: $gate $msg"
  exit 1
}

# ── Ledger/memory helpers ────────────────────────────────────────────

append_ledger() {
  local summary="$1" gates_run="$2" gates_failed="${3:-}"
  mkdir -p "$(dirname "$ITERATION_LEDGER")"
  local entry
  entry=$(jq -n \
    --arg ts "$(ts)" --arg run_id "${PIPELINE_RUN_ID:-$RUN_ID}" \
    --arg gates_run "$gates_run" --arg gates_failed "$gates_failed" \
    --arg evidence_dir "${EVIDENCE_DIR:-}" --arg summary "$summary" \
    --arg audit_dir "$AUDIT_DIR" \
    '{timestamp:$ts,run_id:$run_id,gates_run:$gates_run,gates_failed:$gates_failed,evidence_dir:$evidence_dir,summary:$summary,audit_dir:$audit_dir}')
  if [ -f "$ITERATION_LEDGER" ]; then
    jq -s '.[0] + [.[1]]' "$ITERATION_LEDGER" <(echo "$entry") \
      > "${ITERATION_LEDGER}.tmp" && mv "${ITERATION_LEDGER}.tmp" "$ITERATION_LEDGER"
  else
    echo "[$entry]" > "$ITERATION_LEDGER"
  fi
}

append_failure_memory() {
  local symptom="$1" gate="$2"
  local fid="F$(date +%s)"
  mkdir -p "$(dirname "$FAILURE_MEMORY")"
  local fm_entry
  fm_entry=$(jq -n \
    --arg id "$fid" --arg date "$(date +%Y-%m-%d)" \
    --arg symptom "$symptom" --arg gate "$gate" \
    --arg run_id "${PIPELINE_RUN_ID:-$RUN_ID}" --arg base_dir "${EVIDENCE_DIR:-}" \
    --arg msg_id "${MSG_ID:-0}" --arg audit_dir "$AUDIT_DIR" \
    --arg prevention "Pipeline-bound acceptance: provenance sha256 chain from pipeline → render → send → TG readback" \
    '{id:$id,date:$date,symptom:$symptom,detection_gate:$gate,evidence:{run_id:$run_id,base_dir:$base_dir,message_id:($msg_id|tonumber),audit_dir:$audit_dir},prevention_rule:$prevention}')
  if [ -f "$FAILURE_MEMORY" ]; then
    jq -s '.[0] + [.[1]]' "$FAILURE_MEMORY" <(echo "$fm_entry") \
      > "${FAILURE_MEMORY}.tmp" && mv "${FAILURE_MEMORY}.tmp" "$FAILURE_MEMORY"
  else
    echo "[$fm_entry]" > "$FAILURE_MEMORY"
  fi
}

# ── Begin (tee everything into acceptance.log) ───────────────────────

STARTED_AT="$(ts)"

exec > >(tee -a "$ACCEPTANCE_LOG") 2>&1

# ── GATE-P0: Environment + token check (BLOCKER) ────────────────────

FOUND_FORBIDDEN=()
for v in "${FORBIDDEN_VARS[@]}"; do
  if [ -n "${!v:-}" ]; then
    FOUND_FORBIDDEN+=("$v")
  fi
done

if [ ${#FOUND_FORBIDDEN[@]} -gt 0 ]; then
  FIRST="${FOUND_FORBIDDEN[0]}"
  log_decision "$(jq -n \
    --arg gate "P0" --arg status "BLOCKED" \
    --arg reason "forbidden_env" \
    --arg timestamp "$(ts)" --arg run_id "$RUN_ID" \
    --argjson forbidden_vars "$(printf '%s\n' "${FOUND_FORBIDDEN[@]}" | jq -R . | jq -s .)" \
    '{gate:$gate,status:$status,reason:$reason,forbidden_vars:$forbidden_vars,timestamp:$timestamp,run_id:$run_id}')"
  blocked_exit "BLOCKED: forbidden env $FIRST"
fi

if [ -z "${TELEGRAM_BOT_TOKEN:-}" ] || [ -z "${TELEGRAM_CHAT_ID:-}" ]; then
  log_decision "$(jq -n \
    --arg gate "P0" --arg status "BLOCKED" \
    --arg reason "missing_token" \
    --arg timestamp "$(ts)" --arg run_id "$RUN_ID" \
    '{gate:$gate,status:$status,reason:$reason,timestamp:$timestamp,run_id:$run_id}')"
  blocked_exit "BLOCKED: missing TELEGRAM_BOT_TOKEN or TELEGRAM_CHAT_ID"
fi

GATES_RUN+=("P0")
log_decision "$(jq -n \
  --arg gate "P0" --arg status "PASS" \
  --arg reason "token_present_no_forbidden_env" \
  --arg timestamp "$(ts)" --arg run_id "$RUN_ID" \
  '{gate:$gate,status:$status,reason:$reason,timestamp:$timestamp,run_id:$run_id}')"

# ── Run REAL pipeline (GATE-P1) ─────────────────────────────────────

rm -rf out/evidence/prod_layout/*/

mkdir -p out
log_cmd "pnpm -s radar schedule test" "$ROOT" "-"

PIPELINE_RC=0
RADAR_PROD_LAYOUT_EVIDENCE=1 RADAR_SEND_TG=1 \
  pnpm -C "$ROOT" -s radar schedule test > out/radar_pipeline_stdout.txt 2>&1 || PIPELINE_RC=$?

log_cmd "pnpm -s radar schedule test" "$ROOT" "$PIPELINE_RC"

if [ "$PIPELINE_RC" -ne 0 ]; then
  log_decision "$(jq -n \
    --arg gate "P1" --arg status "FAIL" \
    --arg reason "pipeline_exit_$PIPELINE_RC" \
    --arg timestamp "$(ts)" --arg run_id "$RUN_ID" \
    '{gate:$gate,status:$status,reason:$reason,timestamp:$timestamp,run_id:$run_id}')"
  gate_fail "P1" "pipeline exited with code $PIPELINE_RC"
fi

# Locate evidence
SEND_EVIDENCE=$(ls -t out/evidence/prod_layout/*/send_evidence.json 2>/dev/null | head -n 1 || true)
if [ -z "$SEND_EVIDENCE" ] || [ ! -f "$SEND_EVIDENCE" ]; then
  log_decision "$(jq -n \
    --arg gate "P1" --arg status "FAIL" --arg reason "no_send_evidence" \
    --arg timestamp "$(ts)" --arg run_id "$RUN_ID" \
    '{gate:$gate,status:$status,reason:$reason,timestamp:$timestamp,run_id:$run_id}')"
  gate_fail "P1" "no send evidence — pipeline did not send to TG"
fi

SEND_RUN_ID=$(jq -r '.run_id // ""' "$SEND_EVIDENCE")
EVIDENCE_DIR=$(jq -r '.evidence_dir // ""' "$SEND_EVIDENCE")
MSG_ID=$(jq -r '.message_id // 0' "$SEND_EVIDENCE")
SEND_SHA=$(jq -r '.send_sha256 // ""' "$SEND_EVIDENCE")
SENT_TEXT_PATH=$(jq -r '.sent_text_full_path // ""' "$SEND_EVIDENCE")

if [ -z "$SENT_TEXT_PATH" ] || [ ! -f "$SENT_TEXT_PATH" ] || [ ! -s "$SENT_TEXT_PATH" ]; then
  log_decision "$(jq -n \
    --arg gate "P1" --arg status "FAIL" --arg reason "sent_text_missing" \
    --arg timestamp "$(ts)" --arg run_id "$RUN_ID" \
    '{gate:$gate,status:$status,reason:$reason,timestamp:$timestamp,run_id:$run_id}')"
  gate_fail "P1" "sent_text.txt missing or empty"
fi

if [ -z "$MSG_ID" ] || [ "$MSG_ID" = "0" ]; then
  log_decision "$(jq -n \
    --arg gate "P1" --arg status "FAIL" --arg reason "message_id_zero" \
    --arg timestamp "$(ts)" --arg run_id "$RUN_ID" \
    '{gate:$gate,status:$status,reason:$reason,timestamp:$timestamp,run_id:$run_id}')"
  gate_fail "P1" "message_id=0 — TG send did not succeed"
fi

# Extract pipeline run_id
LINE2=$(sed -n '2p' "$SENT_TEXT_PATH")
if echo "$LINE2" | grep -qE '^run_id: '; then
  PIPELINE_RUN_ID=$(echo "$LINE2" | sed 's/^run_id: //')
fi
if [ -z "$PIPELINE_RUN_ID" ]; then
  PIPELINE_RUN_ID=$(grep -oE 'run_id: [^ |]+' "$SENT_TEXT_PATH" | head -1 | sed 's/^run_id: //')
fi
if [ -z "$PIPELINE_RUN_ID" ]; then
  log_decision "$(jq -n \
    --arg gate "P1" --arg status "FAIL" --arg reason "no_pipeline_run_id" \
    --arg timestamp "$(ts)" --arg run_id "$RUN_ID" \
    '{gate:$gate,status:$status,reason:$reason,timestamp:$timestamp,run_id:$run_id}')"
  gate_fail "P1" "cannot extract pipeline run_id from sent text"
fi

RADAR_EV="out/evidence/radar/${PIPELINE_RUN_ID}.json"
if [ ! -f "$RADAR_EV" ]; then
  log_decision "$(jq -n \
    --arg gate "P1" --arg status "FAIL" --arg reason "radar_evidence_missing" \
    --arg evidence_radar_path "$RADAR_EV" \
    --arg timestamp "$(ts)" --arg run_id "$RUN_ID" \
    '{gate:$gate,status:$status,reason:$reason,evidence_radar_path:$evidence_radar_path,timestamp:$timestamp,run_id:$run_id}')"
  gate_fail "P1" "radar evidence not found at $RADAR_EV"
fi

PROV_CHECK=$(jq 'has("provenance")' "$RADAR_EV" 2>/dev/null || echo "false")
if [ "$PROV_CHECK" != "true" ]; then
  log_decision "$(jq -n \
    --arg gate "P1" --arg status "FAIL" --arg reason "no_provenance" \
    --arg evidence_radar_path "$RADAR_EV" \
    --arg timestamp "$(ts)" --arg run_id "$RUN_ID" \
    '{gate:$gate,status:$status,reason:$reason,evidence_radar_path:$evidence_radar_path,timestamp:$timestamp,run_id:$run_id}')"
  gate_fail "P1" "no provenance object in radar evidence"
fi

# Freshness: evidence mtime must be from this run window
EV_MTIME=$(stat -f %m "$RADAR_EV" 2>/dev/null || stat -c %Y "$RADAR_EV" 2>/dev/null || echo "0")
RUN_START_EPOCH=$(echo "$RUN_ID" | cut -d'-' -f1)
FRESHNESS_WINDOW=$(jq -r '.freshness_window_seconds // 300' "$HARD_RULES")
if [ "$EV_MTIME" -lt "$RUN_START_EPOCH" ] 2>/dev/null; then
  log_decision "$(jq -n \
    --arg gate "P1" --arg status "FAIL" --arg reason "stale_evidence" \
    --arg evidence_radar_path "$RADAR_EV" \
    --arg timestamp "$(ts)" --arg run_id "$RUN_ID" \
    '{gate:$gate,status:$status,reason:$reason,evidence_radar_path:$evidence_radar_path,timestamp:$timestamp,run_id:$run_id}')"
  gate_fail "P1" "evidence file is stale (mtime before run start)"
fi

P_PIPELINE=$(jq -r '.provenance.pipeline_output_sha256 // ""' "$RADAR_EV")
P_RENDER_IN=$(jq -r '.provenance.render_input_sha256 // ""' "$RADAR_EV")
P_RENDERED=$(jq -r '.provenance.rendered_text_sha256 // ""' "$RADAR_EV")

if [ -z "$P_PIPELINE" ] || [ -z "$P_RENDER_IN" ] || [ -z "$P_RENDERED" ]; then
  log_decision "$(jq -n \
    --arg gate "P1" --arg status "FAIL" --arg reason "provenance_hashes_incomplete" \
    --arg evidence_radar_path "$RADAR_EV" --arg pipeline_run_id "$PIPELINE_RUN_ID" \
    --arg timestamp "$(ts)" --arg run_id "$RUN_ID" \
    '{gate:$gate,status:$status,reason:$reason,evidence_radar_path:$evidence_radar_path,pipeline_run_id:$pipeline_run_id,timestamp:$timestamp,run_id:$run_id}')"
  gate_fail "P1" "provenance hashes incomplete"
fi

GATES_RUN+=("P1")
PIPELINE_VERIFIED=true
log_decision "$(jq -n \
  --arg gate "P1" --arg status "PASS" \
  --arg pipeline_run_id "$PIPELINE_RUN_ID" \
  --arg evidence_radar_path "$RADAR_EV" \
  --arg reason "pipeline_executed_evidence_fresh" \
  --arg timestamp "$(ts)" --arg run_id "$RUN_ID" \
  '{gate:$gate,status:$status,pipeline_run_id:$pipeline_run_id,evidence_radar_path:$evidence_radar_path,reason:$reason,timestamp:$timestamp,run_id:$run_id}')"

# ── GATE-P1b: Render manifest verification ──────────────────────────

RENDER_MANIFEST_PATH="out/evidence/radar/${PIPELINE_RUN_ID}/render_manifest.json"
if [ ! -f "$RENDER_MANIFEST_PATH" ]; then
  log_decision "$(jq -n \
    --arg gate "P1b" --arg status "FAIL" --arg reason "render_manifest_missing" \
    --arg render_manifest_path "$RENDER_MANIFEST_PATH" \
    --arg timestamp "$(ts)" --arg run_id "$RUN_ID" \
    '{gate:$gate,status:$status,reason:$reason,render_manifest_path:$render_manifest_path,timestamp:$timestamp,run_id:$run_id}')"
  gate_fail "P1b" "render_manifest.json MISSING at $RENDER_MANIFEST_PATH"
fi

RM_PIPELINE_RID=$(jq -r '.pipeline_run_id // ""' "$RENDER_MANIFEST_PATH")
RM_INPUT_SHA=$(jq -r '.render_input_sha256 // ""' "$RENDER_MANIFEST_PATH")
RM_OUTPUT_SHA=$(jq -r '.render_output_sha256 // ""' "$RENDER_MANIFEST_PATH")
RM_GIT=$(jq -r '.render_version.git_sha // .render_git_hash // ""' "$RENDER_MANIFEST_PATH")
RM_TS=$(jq -r '.timestamp // .render_timestamp // ""' "$RENDER_MANIFEST_PATH")

if [ -z "$RM_PIPELINE_RID" ] || [ -z "$RM_INPUT_SHA" ] || [ -z "$RM_OUTPUT_SHA" ] || [ -z "$RM_GIT" ] || [ -z "$RM_TS" ]; then
  log_decision "$(jq -n \
    --arg gate "P1b" --arg status "FAIL" --arg reason "render_manifest_incomplete" \
    --arg render_manifest_path "$RENDER_MANIFEST_PATH" \
    --arg timestamp "$(ts)" --arg run_id "$RUN_ID" \
    '{gate:$gate,status:$status,reason:$reason,render_manifest_path:$render_manifest_path,timestamp:$timestamp,run_id:$run_id}')"
  gate_fail "P1b" "render_manifest.json has missing fields"
fi

# render_input_sha256 must equal pipeline_output_sha256
if [ "$RM_INPUT_SHA" != "$P_PIPELINE" ]; then
  log_decision "$(jq -n \
    --arg gate "P1b" --arg status "FAIL" --arg reason "render_input_mismatch" \
    --arg render_input "$RM_INPUT_SHA" --arg pipeline_output "$P_PIPELINE" \
    --arg timestamp "$(ts)" --arg run_id "$RUN_ID" \
    '{gate:$gate,status:$status,reason:$reason,render_input:$render_input,pipeline_output:$pipeline_output,timestamp:$timestamp,run_id:$run_id}')"
  gate_fail "P1b" "render_input_sha256 != pipeline_output_sha256"
fi

# render manifest pipeline_run_id must match
if [ "$RM_PIPELINE_RID" != "$PIPELINE_RUN_ID" ]; then
  log_decision "$(jq -n \
    --arg gate "P1b" --arg status "FAIL" --arg reason "render_manifest_run_id_mismatch" \
    --arg manifest_run_id "$RM_PIPELINE_RID" --arg pipeline_run_id "$PIPELINE_RUN_ID" \
    --arg timestamp "$(ts)" --arg run_id "$RUN_ID" \
    '{gate:$gate,status:$status,reason:$reason,manifest_run_id:$manifest_run_id,pipeline_run_id:$pipeline_run_id,timestamp:$timestamp,run_id:$run_id}')"
  gate_fail "P1b" "render_manifest pipeline_run_id mismatch"
fi

GATES_RUN+=("P1b")
RENDER_MANIFEST_VERIFIED=true
log_decision "$(jq -n \
  --arg gate "P1b" --arg status "PASS" \
  --arg render_manifest_path "$RENDER_MANIFEST_PATH" \
  --arg reason "render_manifest_verified" \
  --arg timestamp "$(ts)" --arg run_id "$RUN_ID" \
  '{gate:$gate,status:$status,render_manifest_path:$render_manifest_path,reason:$reason,timestamp:$timestamp,run_id:$run_id}')"

# ── Anti-cheat: placeholder source detection (A1) ───────────────────

EV_ITEMS=$(jq -r '.counts.original_item_count // 0' "$RADAR_EV")
EV_PREVIEW=$(jq -r '.final_output.text_preview_first_500 // ""' "$RADAR_EV")

if [ "$EV_ITEMS" -le 1 ] 2>/dev/null; then
  if echo "$EV_PREVIEW" | grep -qi 'example\.com\|source: Example'; then
    log_decision "$(jq -n \
      --arg gate "A1" --arg status "FAIL" \
      --arg reason "single_item_placeholder_source" \
      --arg timestamp "$(ts)" --arg run_id "$RUN_ID" \
      '{gate:$gate,status:$status,reason:$reason,timestamp:$timestamp,run_id:$run_id}')"
    gate_fail "A1" "single item with placeholder source (example.com/Example)"
  fi
fi

# ── GATE-P2: Telegram send + readback ───────────────────────────────

# TG Readback (forwardMessage → extract text → deleteMessage)
log_cmd "curl forwardMessage msg_id=$MSG_ID" "$ROOT" "-"
FWD_RESP=$(curl -s -X POST \
  "https://api.telegram.org/bot${TELEGRAM_BOT_TOKEN}/forwardMessage" \
  -H "Content-Type: application/json" \
  -d "{\"chat_id\":\"${TELEGRAM_CHAT_ID}\",\"from_chat_id\":\"${TELEGRAM_CHAT_ID}\",\"message_id\":${MSG_ID}}" \
  2>&1) || true

FWD_OK=$(echo "$FWD_RESP" | jq -r '.ok // false' 2>/dev/null || echo "false")
if [ "$FWD_OK" != "true" ]; then
  FWD_DESC=$(echo "$FWD_RESP" | jq -r '.description // "unknown"' 2>/dev/null || echo "unknown")
  log_cmd "curl forwardMessage msg_id=$MSG_ID" "$ROOT" "FAIL"
  log_decision "$(jq -n \
    --arg gate "P2" --arg status "FAIL" --arg reason "forwardMessage_failed" \
    --argjson message_id "$MSG_ID" \
    --arg timestamp "$(ts)" --arg run_id "$RUN_ID" \
    '{gate:$gate,status:$status,reason:$reason,message_id:$message_id,timestamp:$timestamp,run_id:$run_id}')"
  gate_fail "P2" "forwardMessage failed: $FWD_DESC"
fi
log_cmd "curl forwardMessage msg_id=$MSG_ID" "$ROOT" "0"

READBACK_FWD_MSG_ID=$(echo "$FWD_RESP" | jq -r '.result.message_id // 0')
READBACK_TEXT=$(echo "$FWD_RESP" | jq -r '.result.text // ""')

mkdir -p "$EVIDENCE_DIR"
echo "$FWD_RESP" | jq '.' > "$EVIDENCE_DIR/readback_response_raw.json"
printf '%s' "$READBACK_TEXT" > "$EVIDENCE_DIR/readback_text.txt"

READBACK_SHA=$(shasum -a 256 "$EVIDENCE_DIR/readback_text.txt" | cut -d' ' -f1)

# Delete forwarded copy
curl -s -X POST \
  "https://api.telegram.org/bot${TELEGRAM_BOT_TOKEN}/deleteMessage" \
  -H "Content-Type: application/json" \
  -d "{\"chat_id\":\"${TELEGRAM_CHAT_ID}\",\"message_id\":${READBACK_FWD_MSG_ID}}" \
  > /dev/null 2>&1 || true

READBACK_TEXT_PATH="$EVIDENCE_DIR/readback_text.txt"
READBACK_RAW_PATH="$EVIDENCE_DIR/readback_response_raw.json"

GATES_RUN+=("P2")
log_decision "$(jq -n \
  --arg gate "P2" --arg status "PASS" \
  --argjson message_id "$MSG_ID" \
  --argjson readback_message_id "$READBACK_FWD_MSG_ID" \
  --arg readback_text_path "$READBACK_TEXT_PATH" \
  --arg timestamp "$(ts)" --arg run_id "$RUN_ID" \
  --argjson api_paths "[\"$READBACK_RAW_PATH\",\"$SEND_EVIDENCE\"]" \
  '{gate:$gate,status:$status,message_id:$message_id,readback_message_id:$readback_message_id,readback_text_path:$readback_text_path,api_paths:$api_paths,timestamp:$timestamp,run_id:$run_id}')"

# ── GATE-P3: Provenance binding (anti-cheat) ────────────────────────

P3_MISMATCH=""

# P3a: render_input == pipeline_output
if [ "$P_RENDER_IN" != "$P_PIPELINE" ]; then
  P3_MISMATCH="render_input_vs_pipeline_output"
fi

# P3b: sent text (minus fp= line) sha256 == rendered_text_sha256
if [ -z "$P3_MISMATCH" ]; then
  SENT_NO_FP=$(grep -v '^fp= ' "$SENT_TEXT_PATH" || true)
  SENT_NO_FP_SHA=$(printf '%s' "$SENT_NO_FP" | shasum -a 256 | cut -d' ' -f1)
  if [ "$SENT_NO_FP_SHA" != "$P_RENDERED" ]; then
    P3_MISMATCH="rendered_vs_sent"
  fi
fi

# P3c: readback must match what was sent
if [ -z "$P3_MISMATCH" ]; then
  if [ "$READBACK_SHA" != "$SEND_SHA" ]; then
    P3_MISMATCH="readback_vs_sent"
  fi
fi

MANIFEST_PATH="$EVIDENCE_DIR/evidence_manifest.json"

if [ -n "$P3_MISMATCH" ]; then
  GATES_FAILED+=("P3")
  log_decision "$(jq -n \
    --arg gate "P3" --arg status "FAIL" \
    --arg mismatch_field "$P3_MISMATCH" \
    --arg evidence_manifest_path "$MANIFEST_PATH" \
    --arg timestamp "$(ts)" --arg run_id "$RUN_ID" \
    --argjson sha "{\"pipeline\":\"$P_PIPELINE\",\"rendered\":\"$P_RENDERED\",\"sent\":\"$SEND_SHA\",\"readback\":\"$READBACK_SHA\"}" \
    '{gate:$gate,status:$status,sha:$sha,mismatch_field:$mismatch_field,evidence_manifest_path:$evidence_manifest_path,timestamp:$timestamp,run_id:$run_id}')"
  gate_fail "P3" "provenance mismatch at $P3_MISMATCH"
fi

GATES_RUN+=("P3")
PROVENANCE_VERIFIED=true
log_decision "$(jq -n \
  --arg gate "P3" --arg status "PASS" \
  --arg evidence_manifest_path "$MANIFEST_PATH" \
  --arg timestamp "$(ts)" --arg run_id "$RUN_ID" \
  --argjson sha "{\"pipeline\":\"$P_PIPELINE\",\"rendered\":\"$P_RENDERED\",\"sent\":\"$SEND_SHA\",\"readback\":\"$READBACK_SHA\"}" \
  '{gate:$gate,status:$status,sha:$sha,evidence_manifest_path:$evidence_manifest_path,timestamp:$timestamp,run_id:$run_id}')"

# ── GATE-P4: Layout contract on readback_text ONLY ──────────────────

LAYOUT_REPORT="$EVIDENCE_DIR/layout_check_report.json"

LAYOUT_JSON=$(python3 - "$EVIDENCE_DIR/readback_text.txt" "$LAYOUT_REPORT" << 'PYEOF'
import json, re, sys

readback_path = sys.argv[1]
report_path = sys.argv[2]

with open(readback_path, "r") as f:
    text = f.read()

lines = text.split("\n")
violations = []

def v(rule_id, line_no, snippet):
    violations.append({"rule_id": rule_id, "line_no": line_no, "snippet": str(snippet)[:120]})

if "\r" in text:
    v("LF_ONLY", 0, "contains \\r characters")

for i, ln in enumerate(lines, 1):
    if re.search(r"<[a-zA-Z/][^>]*>", ln):
        v("NO_HTML", i, ln)
        break

for i, ln in enumerate(lines, 1):
    pat = r"(\*\*|__|~~|\x60{1,3}|\[[^\]]*\]\([^\)]*\))"
    if re.search(pat, ln):
        v("NO_MARKDOWN", i, ln)
        break

for i, ln in enumerate(lines, 1):
    if ln != ln.strip() and ln.strip():
        v("NO_LEADING_TRAILING_SPACE", i, repr(ln))
        break

for i, ln in enumerate(lines, 1):
    if "  " in ln and ln.strip():
        v("NO_MULTI_SPACE", i, ln)
        break

is_multiline = (
    len(lines) >= 6
    and re.match(r"^.{1,4} Radar \d{4}-\d{2}-\d{2}$", lines[0])
    and re.match(r"^run_id: ", lines[1])
)

if is_multiline:
    if len(lines) < 6:
        v("HEADER_MIN_LINES", 0, f"only {len(lines)} lines")
    else:
        if not re.match(r"^.{1,4} Radar \d{4}-\d{2}-\d{2}$", lines[0]):
            v("HEADER_L1", 1, lines[0])
        if not re.match(r"^run_id: .+$", lines[1]):
            v("HEADER_L2", 2, lines[1])
        if not re.match(r"^总条数: \d+ \| 去重: \d+$", lines[2]):
            v("HEADER_L3", 3, lines[2])
        if lines[3] != "":
            v("HEADER_L4_EMPTY", 4, repr(lines[3]))
        if lines[4] != "\U0001f7e6 事实":
            v("HEADER_L5", 5, lines[4])
        if lines[5] != "":
            v("HEADER_L6_EMPTY", 6, repr(lines[5]))
else:
    full_text = text
    if not re.search(r"Radar \d{4}-\d{2}-\d{2}", full_text):
        v("HEADER_DATE", 0, "missing Radar date")
    if not re.search(r"run_id:\s*\S+", full_text):
        v("HEADER_RUN_ID", 0, "missing run_id")
    if not re.search(r"总条数:\s*\d+\s*\|\s*去重:\s*\d+", full_text):
        v("HEADER_COUNTS", 0, "missing counts")

if is_multiline:
    for i, ln in enumerate(lines, 1):
        if "(无标题)" in ln or "(no title)" in ln:
            v("ITEM_BAD_TITLE", i, ln)
            break
    for i, ln in enumerate(lines, 1):
        for bad in ["抓取失败", "超时", "403", "摘要不可用"]:
            if bad in ln:
                v("ITEM_BAD_SUMMARY", i, ln)
                break
        if violations and violations[-1]["rule_id"] == "ITEM_BAD_SUMMARY":
            break
    for i, ln in enumerate(lines, 1):
        if ln.count("https://") > 1:
            v("ITEM_MULTI_URL", i, ln)
            break

content_lines = [l for l in lines if not l.startswith("fp= ")]
if is_multiline and len(content_lines) < 8:
    v("MIN_CONTENT_LINES", 0, f"only {len(content_lines)} content lines (need items)")
if not is_multiline and len(text.strip()) < 100:
    v("MIN_CONTENT_LENGTH", 0, f"only {len(text.strip())} chars")

result = "OK" if not violations else "FAIL"
first_rule = violations[0]["rule_id"] if violations else "none"

snippet_lines = []
seen = set()
for viol in violations[:10]:
    lno = viol["line_no"]
    if 0 < lno <= len(lines):
        for j in range(max(0, lno - 2), min(len(lines), lno + 1)):
            if j not in seen:
                snippet_lines.append(f"{j+1}: {lines[j]}")
                seen.add(j)
    else:
        snippet_lines.append(f"(global) {viol['snippet']}")

report = {
    "result": result,
    "violations": violations,
    "violations_count": len(violations),
    "first_rule_id": first_rule,
    "diff_snippet": "\n".join(snippet_lines[:30]),
    "input_file": readback_path,
    "LAYOUT_INPUT_SOURCE": "TG_READBACK"
}

with open(report_path, "w") as f:
    json.dump(report, f, indent=2, ensure_ascii=False)

print(json.dumps({"result": result, "first_rule": first_rule, "violations_count": len(violations)}))
PYEOF
) || {
  log_decision "$(jq -n \
    --arg gate "P4" --arg status "FAIL" --arg reason "layout_checker_error" \
    --arg layout_report_path "$LAYOUT_REPORT" \
    --arg timestamp "$(ts)" --arg run_id "$RUN_ID" \
    '{gate:$gate,status:$status,reason:$reason,layout_report_path:$layout_report_path,timestamp:$timestamp,run_id:$run_id}')"
  gate_fail "P4" "layout checker script error"
}

LAYOUT_OK=$(echo "$LAYOUT_JSON" | jq -r '.result // "FAIL"')
FIRST_RULE=$(echo "$LAYOUT_JSON" | jq -r '.first_rule // "unknown"')
VIOLATIONS_COUNT=$(echo "$LAYOUT_JSON" | jq -r '.violations_count // 0')

# Write evidence_manifest.json
jq -n \
  --arg pipeline_run_id "$PIPELINE_RUN_ID" \
  --arg send_run_id "$SEND_RUN_ID" \
  --arg pipeline_output_sha256 "$P_PIPELINE" \
  --arg render_input_sha256 "$P_RENDER_IN" \
  --arg rendered_text_sha256 "$P_RENDERED" \
  --arg sent_sha256 "$SEND_SHA" \
  --arg readback_sha256 "$READBACK_SHA" \
  --arg message_id "$MSG_ID" \
  --arg readback_message_id "$READBACK_FWD_MSG_ID" \
  --arg ts "$(ts)" \
  --arg layout_result "$LAYOUT_OK" \
  --arg audit_run_id "$RUN_ID" \
  --arg audit_dir "$AUDIT_DIR" \
  '{
    pipeline_run_id:$pipeline_run_id,
    send_run_id:$send_run_id,
    provenance:{
      pipeline_output_sha256:$pipeline_output_sha256,
      render_input_sha256:$render_input_sha256,
      rendered_text_sha256:$rendered_text_sha256,
      tg_sent_text_sha256:$sent_sha256,
      tg_readback_text_sha256:$readback_sha256
    },
    message_id:($message_id|tonumber),
    readback_message_id:($readback_message_id|tonumber),
    timestamps:{evidence_created:$ts},
    LAYOUT_INPUT_SOURCE:"TG_READBACK",
    layout_result:$layout_result,
    audit:{run_id:$audit_run_id,audit_dir:$audit_dir}
  }' \
  > "$MANIFEST_PATH"

if [ "$LAYOUT_OK" != "OK" ]; then
  GATES_FAILED+=("P4")
  log_decision "$(jq -n \
    --arg gate "P4" --arg status "FAIL" \
    --arg layout_report_path "$LAYOUT_REPORT" \
    --argjson violations_count "$VIOLATIONS_COUNT" \
    --arg first_rule_id "$FIRST_RULE" \
    --arg timestamp "$(ts)" --arg run_id "$RUN_ID" \
    '{gate:$gate,status:$status,layout_report_path:$layout_report_path,violations_count:$violations_count,first_rule_id:$first_rule_id,timestamp:$timestamp,run_id:$run_id}')"
  gate_fail "P4" "LAYOUT_INPUT_SOURCE=TG_READBACK layout_contract=FAIL rule_id=$FIRST_RULE"
fi

GATES_RUN+=("P4")
LAYOUT_VERIFIED=true
log_decision "$(jq -n \
  --arg gate "P4" --arg status "PASS" \
  --arg layout_report_path "$LAYOUT_REPORT" \
  --argjson violations_count 0 \
  --arg first_rule_id "none" \
  --arg timestamp "$(ts)" --arg run_id "$RUN_ID" \
  '{gate:$gate,status:$status,layout_report_path:$layout_report_path,violations_count:$violations_count,first_rule_id:$first_rule_id,timestamp:$timestamp,run_id:$run_id}')"

# ── Verify audit completeness before claiming PASS ───────────────────

for af in acceptance.log commands.log decisions.jsonl; do
  if [ ! -f "$AUDIT_DIR/$af" ]; then
    gate_fail "AUDIT" "required audit file missing: $af"
  fi
done

# ── PASS: write summary + ledger ─────────────────────────────────────

GR_STR=""
if [ ${#GATES_RUN[@]} -gt 0 ]; then GR_STR=$(IFS=,; echo "${GATES_RUN[*]}"); fi
append_ledger "PASS: all gates OK (real pipeline + TG send + readback + layout)" "$GR_STR" ""

write_summary "PASS" 0

echo "PASS: run_id=$RUN_ID pipeline_run_id=$PIPELINE_RUN_ID layout_contract=OK"
exit 0
