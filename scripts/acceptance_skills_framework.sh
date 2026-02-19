#!/usr/bin/env bash
# Skills Framework v1.2 验收脚本
# 场景 A~C: v1.1 保持 PASS
# 场景 D~H: v1.2 不变量
#   D) shell_exec + review_level=L0 => BLOCKED(42)
#   E) external_network + network_domains missing/unknown => BLOCKED(42)
#   F) requires_env 未设置 => BLOCKED(42)
#   G) capability 非 taxonomy => FAIL(1)
#   H) audit steps <6 => FAIL(1)

set -euo pipefail

ROOT="${OPENCLAW_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
SKILLS_SCRIPTS="${ROOT}/scripts/skills"
BLOCKED_EXIT=42
FAIL_EXIT=1

cd "$ROOT"

# 强校验：verdict 非 PENDING/null，steps>=6，exit_code 合法
validate_audit_summary() {
  local summary="$1"
  [ -f "$summary" ] || { echo "FAIL: audit summary not found: $summary"; return 1; }
  jq -e '.verdict != "PENDING" and .verdict != null' "$summary" >/dev/null 2>&1 || { echo "FAIL: verdict PENDING or null"; return 1; }
  jq -e '(.steps | length) >= 6' "$summary" >/dev/null 2>&1 || { echo "FAIL: steps.length < 6"; return 1; }
  jq -e '.exit_code == 0 or .exit_code == 1 or .exit_code == 42' "$summary" >/dev/null 2>&1 || { echo "FAIL: exit_code not in {0,1,42}"; return 1; }
  return 0
}

# v1.3: REQUIRED_STEPS contract - 6 required step names 各恰好一次
validate_required_steps_contract() {
  local summary="$1"
  local required="$ROOT/environment/skills/REQUIRED_STEPS.json"
  [ -f "$summary" ] || { echo "FAIL: audit summary not found"; return 1; }
  [ -f "$required" ] || { echo "FAIL: REQUIRED_STEPS.json not found"; return 1; }
  local step_names
  step_names=$(jq -r '[.steps[].name] | sort' "$summary" 2>/dev/null)
  local required_names
  required_names=$(jq -r 'sort' "$required" 2>/dev/null)
  for name in $(jq -r '.[]' "$required" 2>/dev/null); do
    local count
    count=$(jq -r --arg n "$name" '[.steps[].name] | map(select(. == $n)) | length' "$summary" 2>/dev/null || echo 0)
    if [ "${count:-0}" -ne 1 ]; then
      echo "FAIL: required step '$name' must exist exactly once, got $count"; return 1
    fi
  done
  return 0
}

run_scenario_a() {
  echo "=== Scenario A: No credentials ==="
  unset TELEGRAM_BOT_TOKEN TELEGRAM_CHAT_ID 2>/dev/null || true
  export SKILLS_RUN_ID="accept-a-$$"
  export SKILLS_OUT_BASE="${ROOT}/out/skills/${SKILLS_RUN_ID}"

  # Guard init
  bash "$SKILLS_SCRIPTS/00_guard.sh"

  # 使用本地 skill healthcheck（无需 token）
  local sid="healthcheck"
  if [ -d "$ROOT/skills/$sid" ]; then
    bash "$SKILLS_SCRIPTS/05_security_review.sh" "openclaw/openclaw" "HEAD" "$sid" || true
    bash "$SKILLS_SCRIPTS/08_capability_extract.sh" "$sid"
  fi

  # request + plan
  mkdir -p "$(dirname "$SKILLS_OUT_BASE/plan/plan.json")"
  echo '{"required_capabilities":["shell.exec"]}' > "$SKILLS_OUT_BASE/request.json"
  bash "$SKILLS_SCRIPTS/10_plan_from_request.sh" "$SKILLS_OUT_BASE/request.json" 2>/dev/null || true

  # install/verify 若需 token 应 BLOCKED
  bash "$SKILLS_SCRIPTS/20_install.sh" 2>/dev/null || true
  local verify_exit=0
  bash "$SKILLS_SCRIPTS/30_verify.sh" 2>/dev/null || verify_exit=$?
  if [ $verify_exit -eq $BLOCKED_EXIT ]; then
    echo "Expected BLOCKED when credentials missing: exit $verify_exit"
  else
    # verify PASS 时需 finalize（scenario A 不跑 40）
    bash "$SKILLS_SCRIPTS/99_audit_finalize.sh" "PASS" 0 "" 2>/dev/null || true
  fi

  # 证据
  echo "Evidence:"
  ls -la "$SKILLS_OUT_BASE/security/" 2>/dev/null || true
  ls -la "$SKILLS_OUT_BASE/capabilities/" 2>/dev/null || true
  [ -f "$SKILLS_OUT_BASE/plan/plan.json" ] && jq . "$SKILLS_OUT_BASE/plan/plan.json" 2>/dev/null || true
  [ -f "$SKILLS_OUT_BASE/audit/summary.json" ] && jq . "$SKILLS_OUT_BASE/audit/summary.json" 2>/dev/null || true

  validate_audit_summary "$SKILLS_OUT_BASE/audit/summary.json" || exit 1
  validate_required_steps_contract "$SKILLS_OUT_BASE/audit/summary.json" || exit 1
  echo "Scenario A done."
}

run_scenario_b() {
  echo "=== Scenario B: Local skill, no token needed ==="
  unset TELEGRAM_BOT_TOKEN TELEGRAM_CHAT_ID 2>/dev/null || true
  export SKILLS_RUN_ID="accept-b-$$"
  export SKILLS_OUT_BASE="${ROOT}/out/skills/${SKILLS_RUN_ID}"

  bash "$SKILLS_SCRIPTS/00_guard.sh"

  # healthcheck 无需 token
  local sid="healthcheck"
  if [ ! -d "$ROOT/skills/$sid" ]; then
    echo "SKIP: skills/healthcheck not found"
    return 0
  fi

  bash "$SKILLS_SCRIPTS/05_security_review.sh" "openclaw/openclaw" "HEAD" "$sid"
  bash "$SKILLS_SCRIPTS/08_capability_extract.sh" "$sid"

  # 使用 healthcheck 实际提供的能力
  local caps
  caps=$(jq -r '.capabilities[]?' "$SKILLS_OUT_BASE/capabilities/${sid}.json" 2>/dev/null | head -1)
  if [ -z "$caps" ]; then
    caps="shell.exec"
  fi
  echo "{\"required_capabilities\":[\"$caps\"]}" > "$SKILLS_OUT_BASE/request.json"
  mkdir -p "$SKILLS_OUT_BASE/plan"

  bash "$SKILLS_SCRIPTS/10_plan_from_request.sh" "$SKILLS_OUT_BASE/request.json"
  bash "$SKILLS_SCRIPTS/20_install.sh"
  bash "$SKILLS_SCRIPTS/30_verify.sh"
  bash "$SKILLS_SCRIPTS/40_load_runtime.sh"

  echo "skills_enabled.json:"
  jq . "$ROOT/runtime/skills/skills_enabled.json" 2>/dev/null || true

  validate_audit_summary "$SKILLS_OUT_BASE/audit/summary.json" || exit 1
  validate_required_steps_contract "$SKILLS_OUT_BASE/audit/summary.json" || exit 1
  echo "Audit: $(jq -r '.verdict,.exit_code,(.steps|length)' "$SKILLS_OUT_BASE/audit/summary.json")"
  echo "Scenario B PASS."
}

run_scenario_c() {
  echo "=== Scenario C: Forbidden env RADAR_MOCK=1 ==="
  export RADAR_MOCK=1
  export SKILLS_RUN_ID="accept-c-$$"
  export SKILLS_OUT_BASE="${ROOT}/out/skills/${SKILLS_RUN_ID}"

  local exit_code=0
  bash "$SKILLS_SCRIPTS/00_guard.sh" 2>/dev/null || exit_code=$?
  unset RADAR_MOCK

  if [ $exit_code -eq $BLOCKED_EXIT ]; then
    echo "Expected BLOCKED: exit $exit_code"
  else
    echo "FAIL: should have been BLOCKED"
    exit 1
  fi

  # audit summary
  if [ -f "$SKILLS_OUT_BASE/audit/summary.json" ]; then
    jq . "$SKILLS_OUT_BASE/audit/summary.json"
  fi

  validate_audit_summary "$SKILLS_OUT_BASE/audit/summary.json" || exit 1
  validate_required_steps_contract "$SKILLS_OUT_BASE/audit/summary.json" || exit 1
  echo "Audit: $(jq -r '.verdict,.exit_code,(.steps|length)' "$SKILLS_OUT_BASE/audit/summary.json")"
  echo "Scenario C BLOCKED as expected."
}

run_blocked_source_demo() {
  echo "=== Demo: Source not in TRUSTED_SOURCES ==="
  export SKILLS_RUN_ID="accept-blocked-$$"
  export SKILLS_OUT_BASE="${ROOT}/out/skills/${SKILLS_RUN_ID}"
  mkdir -p "$SKILLS_OUT_BASE/security"

  local exit_code=0
  bash "$SKILLS_SCRIPTS/05_security_review.sh" "random/unknown-repo" "a1b2c3d4e5f6789012345678901234567890abcd" "fake-skill" 2>/dev/null || exit_code=$?

  if [ "$exit_code" -eq "$BLOCKED_EXIT" ]; then
    echo "BLOCKED as expected: source not in TRUSTED_SOURCES"
  else
    echo "FAIL: should have been BLOCKED for untrusted source"
    exit 1
  fi
  validate_audit_summary "$SKILLS_OUT_BASE/audit/summary.json" || exit 1
  validate_required_steps_contract "$SKILLS_OUT_BASE/audit/summary.json" || exit 1
}

# Scenario D: shell_exec + review_level=L0 => BLOCKED(42)
run_scenario_d() {
  echo "=== Scenario D: shell_exec + review_level=L0 => BLOCKED(42) ==="
  export SKILLS_RUN_ID="accept-d-$$"
  export SKILLS_OUT_BASE="${ROOT}/out/skills/${SKILLS_RUN_ID}"
  mkdir -p "$SKILLS_OUT_BASE"/{security,capabilities,audit}

  # 创建临时 skill：含 shell_exec 但 review_level=L0（或无声明默认 L0）
  local fake_skill="$ROOT/skills/accept-d-fake"
  mkdir -p "$fake_skill"
  { echo '---'; echo 'name: accept-d-fake'; echo '---'; echo ''; echo 'Shell exec command run.'; } > "$fake_skill/SKILL.md"

  bash "$SKILLS_SCRIPTS/00_guard.sh"
  local exit_code=0
  bash "$SKILLS_SCRIPTS/05_security_review.sh" "openclaw/openclaw" "HEAD" "accept-d-fake" 2>&1 || exit_code=$?

  rm -rf "$fake_skill" 2>/dev/null || true

  if [ "$exit_code" -eq "$BLOCKED_EXIT" ]; then
    echo "Scenario D OK: BLOCKED(42) as expected"
  else
    echo "Scenario D FAIL: expected exit 42, got $exit_code"
    exit 1
  fi
  validate_audit_summary "$SKILLS_OUT_BASE/audit/summary.json" || exit 1
  validate_required_steps_contract "$SKILLS_OUT_BASE/audit/summary.json" || exit 1
  echo "Audit: $(jq -r '.verdict,.exit_code,(.steps|length)' "$SKILLS_OUT_BASE/audit/summary.json")"
}

# Scenario E: external_network + network_domains missing/unknown => BLOCKED(42)
run_scenario_e() {
  echo "=== Scenario E: external_network + network_domains unknown => BLOCKED(42) ==="
  export SKILLS_RUN_ID="accept-e-$$"
  export SKILLS_OUT_BASE="${ROOT}/out/skills/${SKILLS_RUN_ID}"
  mkdir -p "$SKILLS_OUT_BASE"/{security,capabilities,audit}

  # 创建 skill：含 external_network 但无显式域名；review_level L2 使 05 通过，08 触发 INV-S2
  local fake_skill="$ROOT/skills/accept-e-fake"
  mkdir -p "$fake_skill"
  { echo '---'; echo 'name: accept-e-fake'; echo 'review_level: L2'; echo '---'; echo ''; echo 'Uses external_network for API calls.'; } > "$fake_skill/SKILL.md"

  bash "$SKILLS_SCRIPTS/00_guard.sh"
  bash "$SKILLS_SCRIPTS/05_security_review.sh" "openclaw/openclaw" "HEAD" "accept-e-fake" 2>/dev/null || true
  local exit_code=0
  bash "$SKILLS_SCRIPTS/08_capability_extract.sh" "accept-e-fake" 2>&1 || exit_code=$?

  rm -rf "$fake_skill" 2>/dev/null || true

  if [ "$exit_code" -eq "$BLOCKED_EXIT" ]; then
    echo "Scenario E OK: BLOCKED(42) as expected (INV-S2)"
  else
    echo "Scenario E FAIL: expected exit 42, got $exit_code"
    exit 1
  fi
  validate_audit_summary "$SKILLS_OUT_BASE/audit/summary.json" || exit 1
  validate_required_steps_contract "$SKILLS_OUT_BASE/audit/summary.json" || exit 1
  echo "Audit: $(jq -r '.verdict,.exit_code,(.steps|length)' "$SKILLS_OUT_BASE/audit/summary.json")"
}

# Scenario F: requires_env=["TELEGRAM_BOT_TOKEN"] 但未设置 => BLOCKED(42)
run_scenario_f() {
  echo "=== Scenario F: requires_env 未设置 => BLOCKED(42) ==="
  export SKILLS_RUN_ID="accept-f-$$"
  export SKILLS_OUT_BASE="${ROOT}/out/skills/${SKILLS_RUN_ID}"
  unset TELEGRAM_BOT_TOKEN TELEGRAM_CHAT_ID 2>/dev/null || true

  local fake_skill="$ROOT/skills/accept-f-fake"
  mkdir -p "$fake_skill"
  { echo '---'; echo 'name: accept-f-fake'; echo 'review_level: L1'; echo '---'; echo ''; echo 'Shell exec. Requires TELEGRAM_BOT_TOKEN.'; } > "$fake_skill/SKILL.md"

  bash "$SKILLS_SCRIPTS/00_guard.sh"
  bash "$SKILLS_SCRIPTS/05_security_review.sh" "openclaw/openclaw" "HEAD" "accept-f-fake" 2>/dev/null || true
  bash "$SKILLS_SCRIPTS/08_capability_extract.sh" "accept-f-fake" 2>/dev/null || true
  echo '{"required_capabilities":["shell.exec"]}' > "$SKILLS_OUT_BASE/request.json"
  mkdir -p "$SKILLS_OUT_BASE/plan"
  bash "$SKILLS_SCRIPTS/10_plan_from_request.sh" "$SKILLS_OUT_BASE/request.json" 2>/dev/null || true
  # 强制 plan 选中 accept-f-fake（需 TELEGRAM_BOT_TOKEN）
  if [ -f "$SKILLS_OUT_BASE/plan/plan.json" ]; then
    jq '.selected_skills = ["accept-f-fake"]' "$SKILLS_OUT_BASE/plan/plan.json" > "${SKILLS_OUT_BASE}/plan/plan.json.tmp" && mv "${SKILLS_OUT_BASE}/plan/plan.json.tmp" "$SKILLS_OUT_BASE/plan/plan.json"
  fi
  bash "$SKILLS_SCRIPTS/20_install.sh" 2>/dev/null || true
  local exit_code=0
  bash "$SKILLS_SCRIPTS/30_verify.sh" 2>&1 || exit_code=$?

  rm -rf "$fake_skill" 2>/dev/null || true

  if [ "$exit_code" -eq "$BLOCKED_EXIT" ]; then
    echo "Scenario F OK: BLOCKED(42) as expected"
  else
    echo "Scenario F FAIL: expected exit 42, got $exit_code"
    exit 1
  fi
  validate_audit_summary "$SKILLS_OUT_BASE/audit/summary.json" || exit 1
  validate_required_steps_contract "$SKILLS_OUT_BASE/audit/summary.json" || exit 1
  echo "Audit: $(jq -r '.verdict,.exit_code,(.steps|length)' "$SKILLS_OUT_BASE/audit/summary.json")"
}

# Scenario G: capability 非 taxonomy => FAIL(1)
run_scenario_g() {
  echo "=== Scenario G: capability 非 taxonomy => FAIL(1) ==="
  export SKILLS_RUN_ID="accept-g-$$"
  export SKILLS_OUT_BASE="${ROOT}/out/skills/${SKILLS_RUN_ID}"
  mkdir -p "$SKILLS_OUT_BASE"/{security,capabilities,audit}

  local fake_skill="$ROOT/skills/accept-g-fake"
  mkdir -p "$fake_skill"
  { echo '---'; echo 'name: accept-g-fake'; echo '---'; echo ''; echo 'Fake skill.'; } > "$fake_skill/SKILL.md"
  echo '{"capabilities":["fake.unknown.capability"]}' > "$fake_skill/metadata.json"

  bash "$SKILLS_SCRIPTS/00_guard.sh"
  local exit_code=0
  bash "$SKILLS_SCRIPTS/08_capability_extract.sh" "accept-g-fake" 2>&1 || exit_code=$?

  rm -rf "$fake_skill" 2>/dev/null || true

  if [ "$exit_code" -eq "$FAIL_EXIT" ]; then
    echo "Scenario G OK: FAIL(1) as expected"
  else
    echo "Scenario G FAIL: expected exit 1, got $exit_code"
    exit 1
  fi
  validate_audit_summary "$SKILLS_OUT_BASE/audit/summary.json" || exit 1
  validate_required_steps_contract "$SKILLS_OUT_BASE/audit/summary.json" || exit 1
  echo "Audit: $(jq -r '.verdict,.exit_code,(.steps|length)' "$SKILLS_OUT_BASE/audit/summary.json")"
}

# Scenario H: audit steps <6 => FAIL(1)
run_scenario_h() {
  echo "=== Scenario H: audit steps <6 => FAIL(1) ==="
  export SKILLS_RUN_ID="accept-h-$$"
  export SKILLS_OUT_BASE="${ROOT}/out/skills/${SKILLS_RUN_ID}"

  bash "$SKILLS_SCRIPTS/00_guard.sh"
  local exit_code=0
  bash "$SKILLS_SCRIPTS/99_audit_finalize.sh" "PENDING" 0 "" 2>&1 || exit_code=$?

  if [ "$exit_code" -eq "$FAIL_EXIT" ]; then
    echo "Scenario H OK: FAIL(1) as expected (steps < 6)"
  else
    echo "Scenario H FAIL: expected exit 1, got $exit_code"
    exit 1
  fi
  validate_audit_summary "$SKILLS_OUT_BASE/audit/summary.json" || exit 1
  validate_required_steps_contract "$SKILLS_OUT_BASE/audit/summary.json" || exit 1
  echo "Audit: $(jq -r '.verdict,.exit_code,(.steps|length)' "$SKILLS_OUT_BASE/audit/summary.json")"
}

# Scenario I: request.txt -> analysis.json -> plan (INV-S7)
run_scenario_i() {
  echo "=== Scenario I: Request→Capabilities evidence (INV-S7) ==="
  export SKILLS_RUN_ID="accept-i-$$"
  export SKILLS_OUT_BASE="${ROOT}/out/skills/${SKILLS_RUN_ID}"
  unset TELEGRAM_BOT_TOKEN TELEGRAM_CHAT_ID 2>/dev/null || true

  local sid="healthcheck"
  if [ ! -d "$ROOT/skills/$sid" ]; then
    echo "SKIP: skills/healthcheck not found"
    return 0
  fi

  bash "$SKILLS_SCRIPTS/00_guard.sh"
  bash "$SKILLS_SCRIPTS/05_security_review.sh" "openclaw/openclaw" "HEAD" "$sid"
  bash "$SKILLS_SCRIPTS/08_capability_extract.sh" "$sid"

  # request.txt (plain text)
  mkdir -p "$SKILLS_OUT_BASE"
  echo "Run local healthcheck and report status" > "$SKILLS_OUT_BASE/request.txt"
  bash "$SKILLS_SCRIPTS/12_request_analyze.sh" "$SKILLS_OUT_BASE/request.txt"
  bash "$SKILLS_SCRIPTS/10_plan_from_request.sh" "$SKILLS_OUT_BASE/request.txt"
  bash "$SKILLS_SCRIPTS/20_install.sh"
  bash "$SKILLS_SCRIPTS/30_verify.sh"
  bash "$SKILLS_SCRIPTS/40_load_runtime.sh"

  # Evidence checks
  [ -f "$SKILLS_OUT_BASE/request/analysis.json" ] || { echo "FAIL: analysis.json not found"; exit 1; }
  jq -e '.required_capabilities | index("shell.exec")' "$SKILLS_OUT_BASE/request/analysis.json" >/dev/null || { echo "FAIL: required_capabilities must include shell.exec"; exit 1; }
  jq -e '.selected_skills | index("healthcheck")' "$SKILLS_OUT_BASE/plan/plan.json" >/dev/null || { echo "FAIL: plan must select healthcheck"; exit 1; }

  validate_audit_summary "$SKILLS_OUT_BASE/audit/summary.json" || exit 1
  validate_required_steps_contract "$SKILLS_OUT_BASE/audit/summary.json" || exit 1
  echo "analysis.json: $(jq -c '.required_capabilities' "$SKILLS_OUT_BASE/request/analysis.json")"
  echo "Audit: $(jq -r '.verdict,.exit_code,(.steps|length)' "$SKILLS_OUT_BASE/audit/summary.json")"
  echo "Scenario I PASS."
}

# 主入口
main() {
  echo "=== Skills Framework v1.3 Acceptance ==="

  run_scenario_a
  run_scenario_b
  run_scenario_c
  run_blocked_source_demo
  run_scenario_d
  run_scenario_e
  run_scenario_f
  run_scenario_g
  run_scenario_h
  run_scenario_i

  echo ""
  echo "=== All scenarios done ==="
}

# 支持 -a -b -c -d -e -f -g -h -i 参数单独运行
case "${1:-}" in
  -a) run_scenario_a ;;
  -b) run_scenario_b ;;
  -c) run_scenario_c ;;
  -blocked) run_blocked_source_demo ;;
  -d) run_scenario_d ;;
  -e) run_scenario_e ;;
  -f) run_scenario_f ;;
  -g) run_scenario_g ;;
  -h) run_scenario_h ;;
  -i) run_scenario_i ;;
  *) main ;;
esac
