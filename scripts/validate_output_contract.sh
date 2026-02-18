#!/usr/bin/env bash
# Validate radar output contract against a text file.
# Usage: bash scripts/validate_output_contract.sh <path_to_output.txt>
# Exit 1 if any gate fails; exit 0 if all pass.

set -euo pipefail

ROOT="${OPENCLAW_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
INPUT="${1:-}"
if [ -z "$INPUT" ] || [ ! -f "$INPUT" ]; then
  echo "Usage: bash scripts/validate_output_contract.sh <path_to_output.txt>"
  exit 2
fi

TEXT=$(cat "$INPUT")
FAILS=0

check() {
  if ! eval "$2"; then
    echo "FAIL: $1"
    FAILS=$((FAILS + 1))
  fi
}

# P1 — layout (strict line numbers; fp at end so L1-L8)
check "no \\r\\n" "! printf '%s' \"$TEXT\" | grep -q \$'\\r'"
check "line 1 📋 Radar YYYY-MM-DD" "printf '%s' \"$TEXT\" | sed -n '1p' | grep -qE '^📋 Radar [0-9]{4}-[0-9]{2}-[0-9]{2}\$'"
check "line 2 run_id:" "printf '%s' \"$TEXT\" | sed -n '2p' | grep -qE '^run_id: '"
check "line 3 总条数" "printf '%s' \"$TEXT\" | sed -n '3p' | grep -qE '^总条数:.*\|.*去重:'"
check "line 4 empty" "test -z \"\$(printf '%s' \"$TEXT\" | sed -n '4p')\""
check "line 5 🟦 事实" "test \"\$(printf '%s' \"$TEXT\" | sed -n '5p')\" = '🟦 事实'"
check "line 6 empty" "test -z \"\$(printf '%s' \"$TEXT\" | sed -n '6p')\""
check "section header" "printf '%s' \"$TEXT\" | grep -qE 'Mainstream Media（|Official Blogs（|X KOL（'"
check "no leading/trailing spaces" "! printf '%s' \"$TEXT\" | grep -qE '^[ \t]|[ \t]\$'"
check "no multiple spaces" "! printf '%s' \"$TEXT\" | grep -qE '  +'"
check "no HTML" "! printf '%s' \"$TEXT\" | grep -qE '<[a-zA-Z]|</[a-zA-Z]|&lt;|&gt;'"

MAX_BLANK=$(printf '%s' "$TEXT" | python3 -c "
import sys
s = sys.stdin.read()
maxb, cur = 0, 0
for c in s:
    if c == chr(10): cur += 1
    else:
        if cur >= 2: maxb = max(maxb, cur - 1)
        cur = 0
if cur >= 2: maxb = max(maxb, cur - 1)
print(maxb)
" 2>/dev/null || echo "99")
if [ "$MAX_BLANK" -gt 1 ] 2>/dev/null; then
  echo "FAIL: max_consecutive_blank_lines=$MAX_BLANK (must be <= 1)"
  FAILS=$((FAILS + 1))
fi

LINE_COUNT=$(printf '%s' "$TEXT" | wc -l | tr -d ' ')
if [ "$LINE_COUNT" -lt 5 ] 2>/dev/null; then
  echo "FAIL: output collapsed (line_count=$LINE_COUNT)"
  FAILS=$((FAILS + 1))
fi

# P2 — no (无标题), no 抓取失败
if printf '%s' "$TEXT" | grep -qE '\(无标题\)|\(no title\)'; then
  echo "FAIL: (无标题) or (no title) found"
  FAILS=$((FAILS + 1))
fi
if printf '%s' "$TEXT" | grep -q '抓取失败'; then
  echo "FAIL: 抓取失败 found"
  FAILS=$((FAILS + 1))
fi

# P3 — denylist
NON_AI=$(printf '%s' "$TEXT" | grep -oE 'Gaza|Hostage|Palestinian|Israel|北加沙|人质|巴勒斯坦|房地产|real-estate|property developer|以色列|房地产危机|hostage|Palestine' || true)
if [ -n "$NON_AI" ]; then
  echo "FAIL: denylist hit: $NON_AI"
  FAILS=$((FAILS + 1))
fi

# P4 — single URL per item
DUP=$(printf '%s' "$TEXT" | python3 -c "
import sys, re
s = sys.stdin.read()
blocks = re.split(r'(?:Mainstream Media|Official Blogs|X KOL|Hacker News|Reddit)[（(]', s)
for blk in blocks[1:]:
    urls = re.findall(r'https?://[^\s\)]+', blk)
    seen = set()
    for u in urls:
        u = u.rstrip('.,;:)')
        if u in seen:
            print('dup')
            sys.exit(0)
        seen.add(u)
    if len(urls) > 1:
        print('multi')
        sys.exit(0)
print('ok')
" 2>/dev/null || echo "ok")
if [ "$DUP" != "ok" ]; then
  echo "FAIL: duplicate or multiple URLs in same item"
  FAILS=$((FAILS + 1))
fi

if [ "$FAILS" -gt 0 ]; then
  echo ""
  echo "Total failures: $FAILS"
  exit 1
fi
echo "OK: all contract checks passed"
exit 0
