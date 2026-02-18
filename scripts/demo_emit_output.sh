#!/usr/bin/env bash
# Demo emitter: produces output + evidence for acceptance framework.
# PASS: default mode (no forbidden tokens; <=2 blank lines)
# FAIL: DEMO_BAD_HTML=1 (includes <b> and <br>)

set -euo pipefail

ROOT="${OPENCLAW_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
cd "$ROOT"

mkdir -p out/evidence/demo out/demo

RUN_ID="${RUN_ID:-$(date +%s)}$(printf '%05d' $((RANDOM % 100000)) 2>/dev/null || echo "$$")"
RUN_ID="${RUN_ID:0:17}"

# Fingerprint
REPO_PATH="$ROOT"
PKG_NAME="unknown@0.0.0"
[ -f package.json ] && PKG_NAME=$(jq -r '"\(.name // "unknown")@\(.version // "0.0.0")"' package.json 2>/dev/null || true)
GIT_SHA="?"
command -v git >/dev/null 2>&1 && GIT_SHA=$(git -C "$ROOT" rev-parse --short HEAD 2>/dev/null || echo "?")
NODE_VER="?"
command -v node >/dev/null 2>&1 && NODE_VER=$(node -v 2>/dev/null || echo "?")
PNPM_VER="?"
command -v pnpm >/dev/null 2>&1 && PNPM_VER=$(pnpm -v 2>/dev/null || echo "?")

if [ "${DEMO_BAD_HTML:-0}" = "1" ]; then
  OUTPUT="Demo output with bad HTML: <b>bold</b> and <br> break"
elif [ "${DEMO_BAD_NEWLINES:-0}" = "1" ]; then
  OUTPUT="Demo output (plain text)


Hello world. Too many blank lines."
else
  OUTPUT="Demo output (plain text)

Hello world. This is the final emitted text.
No forbidden tokens. Max blank lines: 1."
fi

echo "$OUTPUT"

TEXT_PATH="$ROOT/out/demo/final_${RUN_ID}.txt"
echo "$OUTPUT" > "$TEXT_PATH"
TEXT_PREVIEW="${OUTPUT:0:500}"
MAX_BLANK=0
if command -v python3 >/dev/null 2>&1; then
  MAX_BLANK=$(printf '%s' "$OUTPUT" | python3 -c "
import sys
s = sys.stdin.read()
maxb = 0
cur = 0
for c in s:
    if c == chr(10): cur += 1
    else:
        if cur >= 2: maxb = max(maxb, cur - 1)
        cur = 0
if cur >= 2: maxb = max(maxb, cur - 1)
print(maxb)
" 2>/dev/null || echo "0")
fi

FORBIDDEN_COUNTS='{}'
if command -v python3 >/dev/null 2>&1; then
  FORBIDDEN_COUNTS=$(printf '%s' "$TEXT_PREVIEW" | python3 -c "
import sys, json
s = sys.stdin.read()
tokens = ['<', '>', '&lt;', '&gt;', '<b', '<i', '<a', '<br']
counts = {}
for t in tokens:
    c = s.count(t)
    if c > 0:
        counts[t] = c
print(json.dumps(counts))
" 2>/dev/null || echo "{}")
fi

EVIDENCE_PATH="$ROOT/out/evidence/demo/${RUN_ID}.json"
jq -n \
  --arg run_id "$RUN_ID" \
  --arg timestamp "$(date -u +%Y-%m-%dT%H:%M:%S.000Z)" \
  --arg repo_path "$REPO_PATH" \
  --arg pkg_name "$PKG_NAME" \
  --arg git_sha "$GIT_SHA" \
  --arg entry "scripts/demo_emit_output.sh" \
  --arg node "$NODE_VER" \
  --arg pnpm "$PNPM_VER" \
  --arg cwd "$(pwd)" \
  --arg text_preview "$TEXT_PREVIEW" \
  --arg text_path "$TEXT_PATH" \
  --argjson max_blank "$MAX_BLANK" \
  --argjson forbidden "$FORBIDDEN_COUNTS" \
  --arg demo_bad_html "${DEMO_BAD_HTML:-0}" \
  '{
    fingerprint: {
      repo_path: $repo_path,
      pkg_name: $pkg_name,
      git_sha: $git_sha,
      entry: $entry,
      node: $node,
      pnpm: $pnpm,
      cwd: $cwd
    },
    run_id: $run_id,
    timestamp: $timestamp,
    inputs_summary: { DEMO_BAD_HTML: $demo_bad_html },
    final_output: {
      text_full_path: $text_path,
      text_preview_first_500: $text_preview,
      byte_scan_metrics: {
        forbidden_token_counts: $forbidden,
        max_consecutive_blank_lines: $max_blank
      }
    },
    acceptance: { gates_run: [], gates_failed: [] }
  }' > "$EVIDENCE_PATH"

echo "evidence_path=$EVIDENCE_PATH" >&2
