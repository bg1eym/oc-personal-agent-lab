#!/usr/bin/env bash
# Resolve For Request: 读取 analysis + plan + skills_enabled，输出单行 JSON
# 用法: $0 <out_base> 或 OUT_BASE=... $0
# 输出: { run_id, required_capabilities, selected_skills, enabled_skills, verdict }

set -euo pipefail

ROOT="${OPENCLAW_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
OUT_BASE="${1:-${OUT_BASE:-$ROOT/out/skills/${SKILLS_RUN_ID:-unknown}}}"
RUN_ID=$(basename "$OUT_BASE")

ANALYSIS="$OUT_BASE/request/analysis.json"
PLAN="$OUT_BASE/plan/plan.json"
ENABLED="$ROOT/runtime/skills/skills_enabled.json"
AUDIT="$OUT_BASE/audit/summary.json"

req_caps="[]"
selected="[]"
enabled="[]"
verdict="UNKNOWN"

[ -f "$ANALYSIS" ] && req_caps=$(jq -c '.required_capabilities // []' "$ANALYSIS")
[ -f "$PLAN" ] && selected=$(jq -c '.selected_skills // []' "$PLAN")
[ -f "$ENABLED" ] && enabled=$(jq -c '.enabled // []' "$ENABLED")
[ -f "$AUDIT" ] && verdict=$(jq -r '.verdict // "UNKNOWN"' "$AUDIT")

jq -n -c \
  --arg rid "$RUN_ID" \
  --argjson rc "$req_caps" \
  --argjson sel "$selected" \
  --argjson en "$enabled" \
  --arg v "$verdict" \
  '{run_id:$rid,required_capabilities:$rc,selected_skills:$sel,enabled_skills:$en,verdict:$v}'
