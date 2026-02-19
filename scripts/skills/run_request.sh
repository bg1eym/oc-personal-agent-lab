#!/usr/bin/env bash
# Skills-First Runner v1: request.txt → analysis → plan → install → verify → load_runtime
# No free-form skill discovery. Only CANDIDATE_SKILLS from TRUSTED_SOURCES.
# All outputs evidence-backed in out/skills/<run_id>/

set -euo pipefail

ROOT="${OPENCLAW_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
SCRIPTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REQUEST_FILE="${1:-$ROOT/environment/skills/request.txt}"
RUN_ID_OVERRIDE="${2:-}"
CANDIDATES_FILE="$ROOT/environment/skills/CANDIDATE_SKILLS.json"
BLOCKED_EXIT=42
FAIL_EXIT=1

export OPENCLAW_ROOT="$ROOT"
export SKILLS_RUN_ID="${RUN_ID_OVERRIDE:-$(date +%Y%m%d%H%M%S)-$$}"
export SKILLS_OUT_BASE="$ROOT/out/skills/$SKILLS_RUN_ID"
OUT_BASE="$SKILLS_OUT_BASE"

[ -f "$REQUEST_FILE" ] || { echo "FAIL: request file not found: $REQUEST_FILE" >&2; exit $FAIL_EXIT; }
[ -f "$CANDIDATES_FILE" ] || { echo "BLOCKED: CANDIDATE_SKILLS.json not found" >&2; exit $BLOCKED_EXIT; }

write_manifest() {
  local manifest="$OUT_BASE/manifest.json"
  local req_sha="" selected="[]" enabled="[]" audit_path="" evidence="[]"
  [ -f "$OUT_BASE/request/analysis.json" ] && req_sha=$(jq -r '.request_sha256 // ""' "$OUT_BASE/request/analysis.json")
  [ -f "$OUT_BASE/plan/plan.json" ] && selected=$(jq -c '.selected_skills // []' "$OUT_BASE/plan/plan.json")
  [ -f "$ROOT/runtime/skills/skills_enabled.json" ] && enabled=$(jq -c '.enabled // []' "$ROOT/runtime/skills/skills_enabled.json")
  audit_path="$OUT_BASE/audit/summary.json"
  evidence="[]"
  for p in "$OUT_BASE/request/analysis.json" "$OUT_BASE/plan/plan.json" "$ROOT/runtime/skills/skills_enabled.json" "$audit_path"; do
    [ -f "$p" ] && evidence=$(echo "$evidence" | jq --arg p "$p" '. + [$p]')
  done
  jq -n \
    --arg sha "${req_sha:-}" \
    --argjson sel "$selected" \
    --argjson en "$enabled" \
    --arg ap "$audit_path" \
    --argjson ev "$evidence" \
    '{
      request_sha256: $sha,
      selected_skills: $sel,
      enabled_skills: $en,
      audit_summary_path: $ap,
      evidence_paths: $ev
    }' > "$manifest"
  echo "Wrote $manifest"
}

# Guard + audit init (creates out/skills/<run_id>/ structure)
bash "$SCRIPTS_DIR/00_guard.sh" || { ec=$?; write_manifest; exit "$ec"; }

# Copy request to OUT_BASE for pipeline
mkdir -p "$OUT_BASE"
cp "$REQUEST_FILE" "$OUT_BASE/request.txt" 2>/dev/null || cp "$REQUEST_FILE" "$OUT_BASE/request.json" 2>/dev/null || true
REQ_IN="$OUT_BASE/request.txt"
[ -f "$REQ_IN" ] || REQ_IN="$OUT_BASE/request.json"
[ -f "$REQ_IN" ] || { echo "FAIL: could not copy request to $OUT_BASE" >&2; exit $FAIL_EXIT; }

# Run security_review + capability_extract for each CANDIDATE only (no free discovery)
run_candidates() {
  local count
  count=$(jq -r '.candidates | length' "$CANDIDATES_FILE" 2>/dev/null || echo 0)
  [ "${count:-0}" -le 0 ] && return 0
  for i in $(seq 0 $((count - 1)) 2>/dev/null); do
    local sid src rev
    sid=$(jq -r ".candidates[$i].skill_id" "$CANDIDATES_FILE")
    src=$(jq -r ".candidates[$i].source_ref" "$CANDIDATES_FILE")
    rev=$(jq -r ".candidates[$i].pinned_revision // \"HEAD\"" "$CANDIDATES_FILE")
    [ -z "$sid" ] || [ "$sid" = "null" ] && continue
    [ -d "$ROOT/skills/$sid" ] || continue
    bash "$SCRIPTS_DIR/05_security_review.sh" "$src" "$rev" "$sid" || return $?
    bash "$SCRIPTS_DIR/08_capability_extract.sh" "$sid" || return $?
  done
  return 0
}

# Pipeline
run_candidates || { ec=$?; write_manifest; exit "$ec"; }
bash "$SCRIPTS_DIR/12_request_analyze.sh" "$REQ_IN" || { ec=$?; write_manifest; exit "$ec"; }
bash "$SCRIPTS_DIR/10_plan_from_request.sh" "$REQ_IN" || { ec=$?; write_manifest; exit "$ec"; }
bash "$SCRIPTS_DIR/20_install.sh" || { ec=$?; write_manifest; exit "$ec"; }
bash "$SCRIPTS_DIR/30_verify.sh" || { ec=$?; write_manifest; exit "$ec"; }
bash "$SCRIPTS_DIR/40_load_runtime.sh" || { ec=$?; write_manifest; exit "$ec"; }
write_manifest
exit 0
