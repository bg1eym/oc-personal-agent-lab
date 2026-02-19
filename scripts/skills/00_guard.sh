#!/usr/bin/env bash
# Skills Framework Guard v1.1
# 强制检查：禁止自由搜索来源、禁止误导性措辞、audit 每步 summary。
# 任何不在 TRUSTED_SOURCES 的来源 → BLOCKED exit 42

set -euo pipefail

ROOT="${OPENCLAW_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
RUN_ID="${SKILLS_RUN_ID:-$(date +%Y%m%d%H%M%S)-$$}"
OUT_BASE="${ROOT}/out/skills/${RUN_ID}"
TRUSTED="${ROOT}/environment/skills/TRUSTED_SOURCES.json"

export OPENCLAW_ROOT="$ROOT"
export SKILLS_RUN_ID="$RUN_ID"
export SKILLS_OUT_BASE="$OUT_BASE"

# 加载 audit 库（audit_init, audit_step, audit_finalize, audit_die_*）
[ -f "$(dirname "${BASH_SOURCE[0]}")/lib_audit.sh" ] && source "$(dirname "${BASH_SOURCE[0]}")/lib_audit.sh" 2>/dev/null || true

# 仅当直接执行时：audit_init + 检查（sourced 时不覆盖已有 summary）
if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
  audit_init
fi

# 检查 TRUSTED_SOURCES 存在
if [ ! -f "$TRUSTED" ]; then
  echo "BLOCKED: TRUSTED_SOURCES.json not found at $TRUSTED" >&2
  audit_die_blocked "TRUSTED_SOURCES.json not found at $TRUSTED"
fi

# 检查禁止 env（与 HARD_RULES 一致）
for v in RADAR_MOCK RADAR_DRYRUN RADAR_DRY_RUN RADAR_PREVIEW RADAR_SKIP_CORE TG_MOCK TG_DRYRUN MOCK DRY_RUN PREVIEW; do
  eval "val=\${$v:-}"
  if [ -n "${val:-}" ]; then
    echo "BLOCKED: forbidden env $v is set" >&2
    audit_die_blocked "forbidden env $v is set"
  fi
done

# source_in_trusted: 检查 locator 是否在 allowlist
source_in_trusted() {
  local locator="$1"
  if ! command -v jq >/dev/null 2>&1; then
    echo "BLOCKED: jq required for TRUSTED_SOURCES check" >&2
    audit_die_blocked "jq required for TRUSTED_SOURCES check"
  fi
  local found
  found=$(jq -r --arg loc "$locator" '
    .sources[] | select(.locator == $loc or ($loc | startswith(.locator | split("*")[0]))) | .id
  ' "$TRUSTED" 2>/dev/null | head -1)
  [ -n "$found" ]
}

export -f source_in_trusted 2>/dev/null || true

# 若直接执行本脚本，仅做 init + audit_step guard
if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
  audit_step "guard" "PASS" "[]"
  echo "Guard OK. RUN_ID=$RUN_ID OUT_BASE=$OUT_BASE"
fi
