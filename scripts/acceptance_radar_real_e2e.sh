#!/usr/bin/env bash
# Radar E2E Acceptance — Config-driven, audit-first, provenance-bound.
# Reads ALL rules from environment/HARD_RULES.json. No hardcoded values.
#
# Exit codes (from config):
#   pass_exit_code    = PASS  (real pipeline + all gates OK)
#   fail_exit_code    = FAIL  (pipeline ran but gates failed)
#   blocked_exit_code = BLOCKED (missing token/chat_id or forbidden env)

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

# ── Generate run_id FIRST (audit depends on it) ─────────────────────

RUN_ID="$(date +%s)-$$-$(head -c4 /dev/urandom | od -An -tx1 | tr -d ' \n')"

# ── Load HARD_RULES.json ────────────────────────────────────────────

HARD_RULES="$ROOT/environment/HARD_RULES.json"
if [ ! -f "$HARD_RULES" ]; then
  echo "FATAL: environment/HARD_RULES.json not found"
  exit 1
fi
if ! jq empty "$HARD_RULES" 2>/dev/null; then
  echo "FATAL: environment/HARD_RULES.json is invalid JSON"
  exit 1
fi

HR_VERSION=$(jq -r '.version' "$HARD_RULES")
EXIT_BLOCKED=$(jq -r '.blocked_exit_code' "$HARD_RULES")
EXIT_FAIL=$(jq -r '.fail_exit_code' "$HARD_RULES")
EXIT_PASS=$(jq -r '.pass_exit_code' "$HARD_RULES")
FRESHNESS=$(jq -r '.freshness_window_seconds' "$HARD_RULES")
LAYOUT_SOURCE_REQ=$(jq -r '.layout_input_source_required' "$HARD_RULES")
LEDGER_PATH=$(jq -r '.ledger_paths.iteration_ledger' "$HARD_RULES")
FMEM_PATH=$(jq -r '.ledger_paths.failure_memory' "$HARD_RULES")
ITERATION_LEDGER="${ROOT}/${LEDGER_PATH}"
FAILURE_MEMORY="${ROOT}/${FMEM_PATH}"

FORBIDDEN_EXACT=()
while IFS= read -r line; do FORBIDDEN_EXACT+=("$line"); done < <(jq -r '.forbidden_env_exact[]' "$HARD_RULES")
FORBIDDEN_PREFIXES=()
while IFS= read -r line; do FORBIDDEN_PREFIXES+=("$line"); done < <(jq -r '.forbidden_env_prefixes[]' "$HARD_RULES")
PLACEHOLDER_DOMAINS=()
while IFS= read -r line; do PLACEHOLDER_DOMAINS+=("$line"); done < <(jq -r '.placeholder_source_rules.forbidden_domains[]' "$HARD_RULES")
PLACEHOLDER_KEYWORDS=()
while IFS= read -r line; do PLACEHOLDER_KEYWORDS+=("$line"); done < <(jq -r '.placeholder_source_rules.forbidden_title_keywords[]' "$HARD_RULES")

# ── Audit infrastructure ─────────────────────────────────────────────

AUDIT_DIR="$ROOT/out/audit/$RUN_ID"
mkdir -p "$AUDIT_DIR"
DECISIONS_FILE="$AUDIT_DIR/decisions.jsonl"
COMMANDS_FILE="$AUDIT_DIR/commands.log"

# Tee all output to acceptance.log
exec > >(tee -a "$AUDIT_DIR/acceptance.log") 2>&1

write_decision() {
  local gate="$1" result="$2" details="$3"
  printf '{"gate":"%s","result":"%s","timestamp":"%s","details":"%s"}\n' \
    "$gate" "$result" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$details" >> "$DECISIONS_FILE"
}

write_command() {
  local cmd="$1" exit_code="$2"
  printf '[%s] cwd=%s exit=%s %s\n' \
    "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$PWD" "$exit_code" "$cmd" >> "$COMMANDS_FILE"
}

write_summary() {
  local verdict="$1" exit_code="$2"
  jq -n \
    --arg run_id "$RUN_ID" \
    --arg verdict "$verdict" \
    --argjson exit_code "$exit_code" \
    --arg ts "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    --arg gates_run "${GATES_RUN:-}" \
    --arg gates_failed "${GATES_FAILED:-}" \
    --arg evidence_dir "${EVIDENCE_DIR:-}" \
    --arg pipeline_run_id "${PIPELINE_RUN_ID:-}" \
    --arg hr_version "$HR_VERSION" \
    --arg audit_dir "$AUDIT_DIR" \
    '{run_id:$run_id,verdict:$verdict,exit_code:$exit_code,timestamp:$ts,gates_run:($gates_run|split(",")),gates_failed:(if $gates_failed == "" then [] else ($gates_failed|split(",")) end),evidence_dir:$evidence_dir,pipeline_run_id:$pipeline_run_id,hard_rules_version:$hr_version,audit_dir:$audit_dir}' \
    > "$AUDIT_DIR/summary.json"
}

blocked_exit() {
  local msg="$1"
  echo "$msg"
  write_decision "P0" "BLOCKED" "$msg"
  write_summary "BLOCKED" "$EXIT_BLOCKED"
  exit "$EXIT_BLOCKED"
}

gate_fail() {
  local gate="$1" msg="$2"
  GATES_FAILED="${GATES_FAILED:+${GATES_FAILED},}${gate}"
  echo "$gate FAIL: $msg"
  write_decision "$gate" "FAIL" "$msg"
  if [ -n "${PIPELINE_RUN_ID:-}" ] && [ -n "${EVIDENCE_DIR:-}" ] && [ "${REAL_SEND_DONE:-0}" = "1" ]; then
    local fid="F$(date +%s)"
    mkdir -p "$(dirname "$FAILURE_MEMORY")"
    local fm_entry
    fm_entry=$(jq -n \
      --arg id "$fid" --arg date "$(date +%Y-%m-%d)" --arg symptom "$msg" \
      --arg gate "e2e/$gate" --arg run_id "$PIPELINE_RUN_ID" \
      --arg base_dir "$EVIDENCE_DIR" --arg msg_id "${MSG_ID:-0}" \
      '{id:$id,date:$date,symptom:$symptom,detection_gate:$gate,evidence:{run_id:$run_id,base_dir:$base_dir,message_id:($msg_id|tonumber)}}')
    if [ -f "$FAILURE_MEMORY" ]; then
      jq -s '.[0] + [.[1]]' "$FAILURE_MEMORY" <(echo "$fm_entry") > "${FAILURE_MEMORY}.tmp" && mv "${FAILURE_MEMORY}.tmp" "$FAILURE_MEMORY"
    else
      echo "[$fm_entry]" > "$FAILURE_MEMORY"
    fi
  fi
  write_summary "FAIL" "$EXIT_FAIL"
  echo "VERIFIED_BY: scripts/acceptance_radar_real_e2e.sh"
  exit "$EXIT_FAIL"
}

GATES_RUN=""
GATES_FAILED=""
EVIDENCE_DIR=""
PIPELINE_RUN_ID=""
REAL_SEND_DONE=0

# ── Header ───────────────────────────────────────────────────────────

echo "=== Radar E2E Acceptance (audit-first, config-driven) ==="
echo "HARD_RULES version=$HR_VERSION run_id=$RUN_ID"
echo "audit_dir: $AUDIT_DIR"

# ── GATE-P0: BLOCKER — token + forbidden env + HARD_RULES validity ──

for v in "${FORBIDDEN_EXACT[@]}"; do
  if [ -n "${!v:-}" ]; then
    blocked_exit "BLOCKED: FORBIDDEN_ENV $v"
  fi
done

while IFS='=' read -r key _; do
  UPPER_KEY=$(echo "$key" | tr '[:lower:]' '[:upper:]')
  for prefix in "${FORBIDDEN_PREFIXES[@]}"; do
    UPPER_PREFIX=$(echo "$prefix" | tr '[:lower:]' '[:upper:]')
    if [[ "$UPPER_KEY" == "${UPPER_PREFIX}"* ]]; then
      case "$key" in
        RADAR_SEND_TG|RADAR_PROD_EVIDENCE|RADAR_PROD_LAYOUT_EVIDENCE|RADAR_TG_VERIFY|RADAR_TG_VERIFY_PAYLOAD_FALLBACK|RADAR_TG_HTML_PROBE|RADAR_RENDER_TG_HTML_TO_FILE) ;;
        MOCK_*|FAKE_*|STUB_*|DRY_*|PREVIEW_*) blocked_exit "BLOCKED: FORBIDDEN_ENV $key" ;;
        *) ;;
      esac
      break
    fi
  done
done < <(env)

if [ -z "${TELEGRAM_BOT_TOKEN:-}" ] || [ -z "${TELEGRAM_CHAT_ID:-}" ]; then
  blocked_exit "BLOCKED: missing TELEGRAM_BOT_TOKEN or TELEGRAM_CHAT_ID"
fi

GATES_RUN="P0"
write_decision "P0" "PASS" "token present, no forbidden env"
echo "GATE-P0 OK: token+chat_id present, no forbidden env vars"

# ── GATE-P1: SCHEDULE — run pipeline + locate evidence ──────────────

rm -rf out/evidence/prod_layout/*/
mkdir -p out

PIPELINE_RC=0
PIPELINE_CMD="RADAR_PROD_LAYOUT_EVIDENCE=1 RADAR_SEND_TG=1 pnpm -s radar schedule test"
RADAR_PROD_LAYOUT_EVIDENCE=1 RADAR_SEND_TG=1 \
  pnpm -C "$ROOT" -s radar schedule test > out/radar_e2e_stdout.txt 2>&1 || PIPELINE_RC=$?
write_command "$PIPELINE_CMD" "$PIPELINE_RC"

if [ "$PIPELINE_RC" -ne 0 ]; then
  echo "--- pipeline stdout ---"
  cat out/radar_e2e_stdout.txt 2>/dev/null || true
  echo "--- end ---"
  gate_fail "P1" "pipeline exited with code $PIPELINE_RC"
fi

SEND_EVIDENCE=$(ls -t out/evidence/prod_layout/*/send_evidence.json 2>/dev/null | head -n 1 || true)
if [ -z "$SEND_EVIDENCE" ] || [ ! -f "$SEND_EVIDENCE" ]; then
  gate_fail "P1" "no send evidence — pipeline did not send to TG"
fi

SEND_RUN_ID=$(jq -r '.run_id // ""' "$SEND_EVIDENCE")
EVIDENCE_DIR=$(jq -r '.evidence_dir // ""' "$SEND_EVIDENCE")
MSG_ID=$(jq -r '.message_id // 0' "$SEND_EVIDENCE")
SEND_SHA=$(jq -r '.send_sha256 // ""' "$SEND_EVIDENCE")
SENT_TEXT_PATH=$(jq -r '.sent_text_full_path // ""' "$SEND_EVIDENCE")

if [ -z "$SENT_TEXT_PATH" ] || [ ! -f "$SENT_TEXT_PATH" ] || [ ! -s "$SENT_TEXT_PATH" ]; then
  gate_fail "P1" "sent_text.txt missing or empty"
fi
if [ -z "$MSG_ID" ] || [ "$MSG_ID" = "0" ]; then
  gate_fail "P1" "message_id=0 — TG send did not succeed"
fi

REAL_SEND_DONE=1

# Extract pipeline run_id
PIPELINE_RUN_ID=""
LINE2=$(sed -n '2p' "$SENT_TEXT_PATH")
if echo "$LINE2" | grep -qE '^run_id: '; then
  PIPELINE_RUN_ID=$(echo "$LINE2" | sed 's/^run_id: //')
fi
if [ -z "$PIPELINE_RUN_ID" ]; then
  PIPELINE_RUN_ID=$(grep -oE 'run_id: [^ |]+' "$SENT_TEXT_PATH" | head -1 | sed 's/^run_id: //')
fi
if [ -z "$PIPELINE_RUN_ID" ]; then
  gate_fail "P1" "cannot extract pipeline_run_id from sent text"
fi

RADAR_EV="out/evidence/radar/${PIPELINE_RUN_ID}.json"
if [ ! -f "$RADAR_EV" ]; then
  gate_fail "P1" "radar evidence not found at $RADAR_EV"
fi

# Freshness check
EV_MTIME=$(stat -f %m "$RADAR_EV" 2>/dev/null || stat -c %Y "$RADAR_EV" 2>/dev/null || echo 0)
NOW=$(date +%s)
AGE=$(( NOW - EV_MTIME ))
if [ "$AGE" -gt "$FRESHNESS" ]; then
  gate_fail "P1" "evidence too old: ${AGE}s > ${FRESHNESS}s freshness window"
fi

GATES_RUN="P0,P1"
write_decision "P1" "PASS" "pipeline_run_id=$PIPELINE_RUN_ID evidence_fresh age=${AGE}s"
echo "MODE: REAL_PIPELINE"
echo "pipeline_run_id: $PIPELINE_RUN_ID"
echo "send_run_id: $SEND_RUN_ID"
echo "message_id: $MSG_ID"
echo "GATE-P1 OK: pipeline_run_id=$PIPELINE_RUN_ID evidence_fresh"

# ── GATE-P2: RENDER — render_manifest + provenance ──────────────────

RENDER_MANIFEST="out/evidence/radar/${PIPELINE_RUN_ID}/render_manifest.json"
if [ ! -f "$RENDER_MANIFEST" ]; then
  gate_fail "P2" "render_manifest.json not found at $RENDER_MANIFEST"
fi

RM_INPUT_SHA=$(jq -r '.render_input_sha256 // ""' "$RENDER_MANIFEST")
RM_OUTPUT_SHA=$(jq -r '.render_output_sha256 // ""' "$RENDER_MANIFEST")
if [ -z "$RM_INPUT_SHA" ] || [ -z "$RM_OUTPUT_SHA" ]; then
  gate_fail "P2" "render_manifest missing hashes"
fi

# Check radar evidence provenance
PROV_CHECK=$(jq 'has("provenance")' "$RADAR_EV" 2>/dev/null || echo "false")
if [ "$PROV_CHECK" != "true" ]; then
  gate_fail "P2" "no provenance in radar evidence"
fi

P_PIPELINE=$(jq -r '.provenance.pipeline_output_sha256 // ""' "$RADAR_EV")
P_RENDER_IN=$(jq -r '.provenance.render_input_sha256 // ""' "$RADAR_EV")
P_RENDERED=$(jq -r '.provenance.rendered_text_sha256 // ""' "$RADAR_EV")

if [ "$P_RENDER_IN" != "$P_PIPELINE" ]; then
  gate_fail "P2" "render_input_sha256 != pipeline_output_sha256"
fi

# render_manifest output hash must match radar evidence rendered_text_sha256
if [ "$RM_OUTPUT_SHA" != "$P_RENDERED" ]; then
  gate_fail "P2" "render_manifest output_sha256 ($RM_OUTPUT_SHA) != rendered_text_sha256 ($P_RENDERED)"
fi

# Copy render_manifest to evidence dir for completeness
cp "$RENDER_MANIFEST" "$EVIDENCE_DIR/render_manifest.json" 2>/dev/null || true

GATES_RUN="P0,P1,P2"
write_decision "P2" "PASS" "render_manifest verified, provenance chain: pipeline=$P_PIPELINE render=$P_RENDERED"
echo "GATE-P2 OK: render_manifest + provenance verified"

# ── GATE-P3: SEND — verify send payload matches render output ───────

SENT_NO_FP=$(grep -v '^fp= ' "$SENT_TEXT_PATH" || true)
SENT_NO_FP_SHA=$(printf '%s' "$SENT_NO_FP" | shasum -a 256 | cut -d' ' -f1)

if [ "$SENT_NO_FP_SHA" != "$P_RENDERED" ]; then
  gate_fail "P3" "send_payload_sha256 ($SENT_NO_FP_SHA) != rendered_text_sha256 ($P_RENDERED)"
fi

# Anti-placeholder check on sent text
for kw in "${PLACEHOLDER_KEYWORDS[@]}"; do
  if grep -qi "$kw" "$SENT_TEXT_PATH" 2>/dev/null; then
    gate_fail "P3" "placeholder keyword '$kw' found in sent text (anti-cheat R6)"
  fi
done
for dom in "${PLACEHOLDER_DOMAINS[@]}"; do
  if grep -qi "$dom" "$SENT_TEXT_PATH" 2>/dev/null; then
    gate_fail "P3" "placeholder domain '$dom' found in sent text (anti-cheat R6)"
  fi
done

GATES_RUN="P0,P1,P2,P3"
write_decision "P3" "PASS" "send_payload matches render output, no placeholders"
echo "GATE-P3 OK: send payload verified, no placeholders"
echo "  sha256: pipeline_output=$P_PIPELINE rendered_text=$P_RENDERED sent_text=$SEND_SHA"

# ── GATE-P4: READBACK — TG storage readback ─────────────────────────

FWD_RESP=$(curl -s -X POST \
  "https://api.telegram.org/bot${TELEGRAM_BOT_TOKEN}/forwardMessage" \
  -H "Content-Type: application/json" \
  -d "{\"chat_id\":\"${TELEGRAM_CHAT_ID}\",\"from_chat_id\":\"${TELEGRAM_CHAT_ID}\",\"message_id\":${MSG_ID}}" \
  2>&1) || true
write_command "curl forwardMessage msg_id=$MSG_ID" "$(echo "$FWD_RESP" | jq -r 'if .ok then 0 else 1 end' 2>/dev/null || echo 1)"

FWD_OK=$(echo "$FWD_RESP" | jq -r '.ok // false' 2>/dev/null || echo "false")
if [ "$FWD_OK" != "true" ]; then
  gate_fail "P4" "forwardMessage failed: $(echo "$FWD_RESP" | jq -r '.description // "unknown"' 2>/dev/null)"
fi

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

if [ "$READBACK_SHA" != "$SEND_SHA" ]; then
  gate_fail "P4" "tg_readback_sha256 ($READBACK_SHA) != send_payload_sha256 ($SEND_SHA)"
fi

# Anti-placeholder check on readback
for kw in "${PLACEHOLDER_KEYWORDS[@]}"; do
  if grep -qi "$kw" "$EVIDENCE_DIR/readback_text.txt" 2>/dev/null; then
    gate_fail "P4" "placeholder keyword '$kw' found in TG readback (anti-cheat R6)"
  fi
done
for dom in "${PLACEHOLDER_DOMAINS[@]}"; do
  if grep -qi "$dom" "$EVIDENCE_DIR/readback_text.txt" 2>/dev/null; then
    gate_fail "P4" "placeholder domain '$dom' found in TG readback (anti-cheat R6)"
  fi
done

GATES_RUN="P0,P1,P2,P3,P4"
write_decision "P4" "PASS" "readback_sha256 matches send, readback_msg_id=$READBACK_FWD_MSG_ID, no placeholders"
echo "GATE-P4 OK: TG readback verified"
echo "  readback_message_id: $READBACK_FWD_MSG_ID"
echo "  sha256: readback=$READBACK_SHA (matches send)"

# ── GATE-P5: LAYOUT — validate readback_text.txt ONLY ───────────────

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
    if not re.search(r"Radar \d{4}-\d{2}-\d{2}", text):
        v("HEADER_DATE", 0, "missing Radar date")
    if not re.search(r"run_id:\s*\S+", text):
        v("HEADER_RUN_ID", 0, "missing run_id")
    if not re.search(r"总条数:\s*\d+\s*\|\s*去重:\s*\d+", text):
        v("HEADER_COUNTS", 0, "missing counts")

content_lines = [l for l in lines if not l.startswith("fp= ")]
if is_multiline and len(content_lines) < 8:
    v("MIN_CONTENT_LINES", 0, f"only {len(content_lines)} content lines")
if not is_multiline and len(text.strip()) < 100:
    v("MIN_CONTENT_LENGTH", 0, f"only {len(text.strip())} chars")

result = "OK" if not violations else "FAIL"
first_rule = violations[0]["rule_id"] if violations else "none"

report = {"result": result, "violations": violations, "first_rule_id": first_rule}
with open(report_path, "w") as f:
    json.dump(report, f, indent=2, ensure_ascii=False)
print(json.dumps({"result": result, "first_rule": first_rule}))
PYEOF
) || {
  gate_fail "P5" "layout checker script error"
}

LAYOUT_OK=$(echo "$LAYOUT_JSON" | jq -r '.result // "FAIL"')
FIRST_RULE=$(echo "$LAYOUT_JSON" | jq -r '.first_rule // "unknown"')

if [ "$LAYOUT_OK" != "OK" ]; then
  gate_fail "P5" "LAYOUT_INPUT_SOURCE=$LAYOUT_SOURCE_REQ layout_contract=FAIL rule_id=$FIRST_RULE"
fi

GATES_RUN="P0,P1,P2,P3,P4,P5"
write_decision "P5" "PASS" "LAYOUT_INPUT_SOURCE=$LAYOUT_SOURCE_REQ violations=0"
echo "GATE-P5 OK: LAYOUT_INPUT_SOURCE=$LAYOUT_SOURCE_REQ layout_contract=OK"

# ── Write evidence_manifest.json ─────────────────────────────────────

jq -n \
  --arg run_id "$RUN_ID" \
  --arg pipeline_run_id "$PIPELINE_RUN_ID" \
  --arg send_run_id "$SEND_RUN_ID" \
  --arg pipeline_output_sha256 "$P_PIPELINE" \
  --arg render_output_sha256 "$P_RENDERED" \
  --arg send_payload_sha256 "$SEND_SHA" \
  --arg tg_readback_sha256 "$READBACK_SHA" \
  --arg message_id "$MSG_ID" \
  --arg readback_message_id "$READBACK_FWD_MSG_ID" \
  --arg ts "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
  --arg layout_result "$LAYOUT_OK" \
  --arg layout_source "$LAYOUT_SOURCE_REQ" \
  --arg gates_run "$GATES_RUN" \
  --arg hr_version "$HR_VERSION" \
  --arg audit_dir "$AUDIT_DIR" \
  '{
    run_id:$run_id,
    pipeline_run_id:$pipeline_run_id,
    send_run_id:$send_run_id,
    provenance:{
      pipeline_output_sha256:$pipeline_output_sha256,
      render_output_sha256:$render_output_sha256,
      send_payload_sha256:$send_payload_sha256,
      tg_readback_sha256:$tg_readback_sha256
    },
    message_id:($message_id|tonumber),
    readback_message_id:($readback_message_id|tonumber),
    timestamps:{evidence_created:$ts},
    LAYOUT_INPUT_SOURCE:$layout_source,
    layout_result:$layout_result,
    gates_run:$gates_run,
    hard_rules_version:$hr_version,
    audit_dir:$audit_dir
  }' \
  > "$EVIDENCE_DIR/evidence_manifest.json"

# ── Ledger update ────────────────────────────────────────────────────

mkdir -p "$(dirname "$ITERATION_LEDGER")"
LEDGER_ENTRY=$(jq -n \
  --arg ts "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
  --arg run_id "$PIPELINE_RUN_ID" \
  --arg gates_run "$GATES_RUN" \
  --arg evidence_dir "$EVIDENCE_DIR" \
  --arg hr_version "$HR_VERSION" \
  '{timestamp:$ts,run_id:$run_id,gates_run:$gates_run,gates_failed:"",evidence_dir:$evidence_dir,summary:"PASS: all gates OK",hard_rules_version:$hr_version}')
if [ -f "$ITERATION_LEDGER" ]; then
  jq -s '.[0] + [.[1]]' "$ITERATION_LEDGER" <(echo "$LEDGER_ENTRY") > "${ITERATION_LEDGER}.tmp" && mv "${ITERATION_LEDGER}.tmp" "$ITERATION_LEDGER"
else
  echo "[$LEDGER_ENTRY]" > "$ITERATION_LEDGER"
fi

# ── Summary ──────────────────────────────────────────────────────────

echo ""
echo "EVIDENCE: run_id=$RUN_ID pipeline_run_id=$PIPELINE_RUN_ID"
echo "  base_dir=$EVIDENCE_DIR"
echo "  sha256: pipeline_output=$P_PIPELINE render_output=$P_RENDERED"
echo "  sha256: send_payload=$SEND_SHA tg_readback=$READBACK_SHA"
echo "  audit_dir=$AUDIT_DIR"

write_summary "PASS" "$EXIT_PASS"

echo ""
echo "PASS: run_id=$RUN_ID pipeline_run_id=$PIPELINE_RUN_ID layout_contract=OK"
echo "VERIFIED_BY: scripts/acceptance_radar_real_e2e.sh"
exit "$EXIT_PASS"
