#!/usr/bin/env bash
# Evidence gate: fails if no evidence; validates schema and fingerprint.

set -euo pipefail

ROOT="${OPENCLAW_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
cd "$ROOT"

EVIDENCE_DOMAIN="${ACCEPTANCE_EVIDENCE_DOMAIN:-demo}"

echo "GATE EVIDENCE START"

EVIDENCE=$(ls -t out/evidence/"$EVIDENCE_DOMAIN"/*.json 2>/dev/null | head -n 1)
if [ -z "$EVIDENCE" ]; then
  echo "GATE EVIDENCE FAIL: no evidence file in out/evidence/$EVIDENCE_DOMAIN/"
  exit 1
fi

# Required keys
for key in run_id timestamp fingerprint final_output; do
  if ! jq -e ".$key" "$EVIDENCE" >/dev/null 2>&1; then
    echo "GATE EVIDENCE FAIL: evidence missing required key: $key"
    exit 1
  fi
done

# Fingerprint fields non-empty
for fp in repo_path pkg_name git_sha entry node pnpm cwd; do
  VAL=$(jq -r ".fingerprint.$fp // \"\"" "$EVIDENCE")
  if [ -z "$VAL" ] || [ "$VAL" = "null" ]; then
    echo "GATE EVIDENCE FAIL: fingerprint.$fp is empty"
    exit 1
  fi
done

# final_output.text_preview
TEXT=$(jq -r '.final_output.text_preview_first_500 // .final_output.text_preview_first_200 // ""' "$EVIDENCE")
if [ -z "$TEXT" ] || [ "$TEXT" = "null" ]; then
  echo "GATE EVIDENCE FAIL: final_output.text_preview_first_500 missing or empty"
  exit 1
fi

echo "GATE EVIDENCE OK"
echo "evidence_file=$EVIDENCE"
