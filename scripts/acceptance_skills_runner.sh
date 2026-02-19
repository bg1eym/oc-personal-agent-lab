#!/usr/bin/env bash
# Skills-First Runner Acceptance: end-to-end request-driven pipeline
# Scenario J: no credentials => exit 0, PASS, healthcheck selected
# Scenario K: RADAR_MOCK=1 => BLOCKED(42)
# Scenario L: requires_env not set => BLOCKED(42)

set -euo pipefail

ROOT="${OPENCLAW_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
SKILLS_SCRIPTS="${ROOT}/scripts/skills"
CANDIDATES_FILE="${ROOT}/environment/skills/CANDIDATE_SKILLS.json"
BLOCKED_EXIT=42
FAIL_EXIT=1

cd "$ROOT"

validate_audit_summary() {
  local summary="$1"
  [ -f "$summary" ] || { echo "FAIL: audit summary not found: $summary"; return 1; }
  jq -e '.verdict != "PENDING" and .verdict != null' "$summary" >/dev/null 2>&1 || { echo "FAIL: verdict PENDING or null"; return 1; }
  jq -e '(.steps | length) >= 6' "$summary" >/dev/null 2>&1 || { echo "FAIL: steps.length < 6"; return 1; }
  return 0
}

validate_required_steps_contract() {
  local summary="$1"
  local required="$ROOT/environment/skills/REQUIRED_STEPS.json"
  [ -f "$summary" ] || { echo "FAIL: audit summary not found"; return 1; }
  [ -f "$required" ] || { echo "FAIL: REQUIRED_STEPS.json not found"; return 1; }
  for name in $(jq -r '.[]' "$required" 2>/dev/null); do
    local count
    count=$(jq -r --arg n "$name" '[.steps[].name] | map(select(. == $n)) | length' "$summary" 2>/dev/null || echo 0)
    if [ "${count:-0}" -ne 1 ]; then
      echo "FAIL: required step '$name' must exist exactly once, got $count"; return 1
    fi
  done
  return 0
}

# Scenario J: no credentials, healthcheck selected, PASS
run_scenario_j() {
  echo "=== Scenario J: Skills-first run (no credentials) ==="
  unset TELEGRAM_BOT_TOKEN TELEGRAM_CHAT_ID RADAR_MOCK 2>/dev/null || true

  local run_id="accept-j-$$"
  local out_base="$ROOT/out/skills/$run_id"
  mkdir -p "$out_base"
  echo "Run local healthcheck and report status" > "$ROOT/environment/skills/request.txt"

  local exit_code=0
  bash "$SKILLS_SCRIPTS/run_request.sh" "$ROOT/environment/skills/request.txt" "$run_id" || exit_code=$?

  if [ "$exit_code" -ne 0 ]; then
    echo "FAIL: expected exit 0, got $exit_code"
    exit 1
  fi

  [ -f "$out_base/request/analysis.json" ] || { echo "FAIL: analysis.json not found"; exit 1; }
  jq -e '.selected_skills | index("healthcheck")' "$out_base/plan/plan.json" >/dev/null || { echo "FAIL: plan must select healthcheck"; exit 1; }
  jq -e '.enabled | map(.skill_id) | index("healthcheck")' "$ROOT/runtime/skills/skills_enabled.json" >/dev/null || { echo "FAIL: skills_enabled must include healthcheck"; exit 1; }
  jq -e '.verdict == "PASS"' "$out_base/audit/summary.json" >/dev/null || { echo "FAIL: audit verdict must be PASS"; exit 1; }
  validate_required_steps_contract "$out_base/audit/summary.json" || exit 1
  [ -f "$out_base/manifest.json" ] || { echo "FAIL: manifest.json not found"; exit 1; }
  jq -e '.audit_summary_path' "$out_base/manifest.json" >/dev/null || { echo "FAIL: manifest must reference audit_summary_path"; exit 1; }

  echo "Scenario J PASS."
}

# Scenario K: forbidden env => BLOCKED(42)
run_scenario_k() {
  echo "=== Scenario K: Forbidden env RADAR_MOCK=1 => BLOCKED(42) ==="
  unset TELEGRAM_BOT_TOKEN TELEGRAM_CHAT_ID 2>/dev/null || true
  export RADAR_MOCK=1

  local run_id="accept-k-$$"
  local out_base="$ROOT/out/skills/$run_id"

  local exit_code=0
  bash "$SKILLS_SCRIPTS/run_request.sh" "$ROOT/environment/skills/request.txt" "$run_id" 2>/dev/null || exit_code=$?

  unset RADAR_MOCK 2>/dev/null || true

  if [ "$exit_code" -ne "$BLOCKED_EXIT" ]; then
    echo "FAIL: expected BLOCKED(42), got $exit_code"
    exit 1
  fi

  [ -f "$out_base/audit/summary.json" ] || { echo "FAIL: audit summary must exist"; exit 1; }
  jq -e '.verdict == "BLOCKED"' "$out_base/audit/summary.json" >/dev/null || { echo "FAIL: audit verdict must be BLOCKED"; exit 1; }
  [ -f "$out_base/manifest.json" ] || { echo "FAIL: manifest.json not found"; exit 1; }

  echo "Scenario K PASS (BLOCKED as expected)."
}

# Scenario L: requires_env not set => BLOCKED(42)
run_scenario_l() {
  echo "=== Scenario L: requires_env not set => BLOCKED(42) ==="
  unset TELEGRAM_BOT_TOKEN TELEGRAM_CHAT_ID RADAR_MOCK 2>/dev/null || true

  local fake_skill="$ROOT/skills/accept-f-fake"
  mkdir -p "$fake_skill"
  { echo '---'; echo 'name: accept-f-fake'; echo 'review_level: L1'; echo '---'; echo ''; echo 'Shell exec. Requires TELEGRAM_BOT_TOKEN.'; } > "$fake_skill/SKILL.md"

  local candidates_backup=""
  [ -f "$CANDIDATES_FILE" ] && candidates_backup=$(cat "$CANDIDATES_FILE")
  echo '{"candidates":[{"skill_id":"accept-f-fake","source_ref":"openclaw/openclaw","pinned_revision":"HEAD","review_level":"L1"}]}' > "$CANDIDATES_FILE"
  echo "Run local healthcheck and report status" > "$ROOT/environment/skills/request.txt"

  local run_id="accept-l-$$"
  local out_base="$ROOT/out/skills/$run_id"

  local exit_code=0
  bash "$SKILLS_SCRIPTS/run_request.sh" "$ROOT/environment/skills/request.txt" "$run_id" 2>/dev/null || exit_code=$?

  [ -n "$candidates_backup" ] && echo "$candidates_backup" > "$CANDIDATES_FILE"
  rm -rf "$fake_skill" 2>/dev/null || true

  if [ "$exit_code" -ne "$BLOCKED_EXIT" ]; then
    echo "FAIL: expected BLOCKED(42), got $exit_code"
    exit 1
  fi

  [ -f "$out_base/audit/summary.json" ] || { echo "FAIL: audit summary must exist"; exit 1; }
  jq -e '.verdict == "BLOCKED"' "$out_base/audit/summary.json" >/dev/null || { echo "FAIL: audit verdict must be BLOCKED"; exit 1; }

  echo "Scenario L PASS (BLOCKED as expected)."
}

main() {
  echo "=== Skills-First Runner Acceptance ==="
  run_scenario_j
  run_scenario_k
  run_scenario_l
  echo ""
  echo "=== All runner scenarios done ==="
}

case "${1:-}" in
  -j) run_scenario_j ;;
  -k) run_scenario_k ;;
  -l) run_scenario_l ;;
  *) main ;;
esac
