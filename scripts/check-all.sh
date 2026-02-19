#!/usr/bin/env bash
# 全绿验收：format + check + test
set -euo pipefail

ROOT="${OPENCLAW_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
cd "$ROOT"

echo "=== check-all: format ==="
pnpm format

echo ""
echo "=== check-all: check (format:check + tsgo + lint) ==="
pnpm check

echo ""
echo "=== check-all: test ==="
pnpm test:fast

echo ""
echo "All green."
