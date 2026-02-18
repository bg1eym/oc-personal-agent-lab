#!/usr/bin/env bash
# Toolchain diagnostics: cwd, tsx path, and spawn result.
# Use when debugging "tsx not found" or exec-path issues.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

echo "diag: cwd=$(pwd)"
echo "diag: REPO_ROOT=$REPO_ROOT"
echo "diag: npm_execpath=${npm_execpath:-<unset>}"

TSX_BIN="$REPO_ROOT/node_modules/.bin/tsx"
if [ -x "$TSX_BIN" ] || [ -f "$TSX_BIN" ]; then
  echo "diag: tsx_path=$TSX_BIN (exists)"
  OUT=$("$TSX_BIN" -e "console.log('tsx_ok'); console.log('cwd=' + process.cwd())" 2>&1) || true
  echo "diag: tsx_spawn=$OUT"
else
  echo "diag: tsx_path=$TSX_BIN (NOT FOUND - run pnpm install)"
fi
