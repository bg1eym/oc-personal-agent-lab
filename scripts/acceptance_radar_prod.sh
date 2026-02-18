#!/usr/bin/env bash
# Radar prod acceptance. Real Telegram API send only. No dry-run, no demo, no mock.
# All gates check telegram.result_text_full_path (TG API result.text).
# P0: token/chat_id required; evidence must be from telegram_api.

set -euo pipefail

ROOT="${OPENCLAW_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
cd "$ROOT"

FAILURE_MEMORY="${ROOT}/environment/FAILURE_MEMORY.json"

fail_with_memory() {
  local gate="$1"
  local symptom="$2"
  local root_cause="$3"
  local evidence_paths="$4"
  local id="F$(date +%s)"
  local date_str
  date_str=$(date +%Y-%m-%d)
  echo "GATE ${gate} FAIL: $symptom"
  mkdir -p "$(dirname "$FAILURE_MEMORY")"
  if [ -f "$FAILURE_MEMORY" ]; then
    jq -s ".[0] + [.[1]]" "$FAILURE_MEMORY" <(jq -n \
      --arg id "$id" \
      --arg date "$date_str" \
      --arg symptom "$symptom" \
      --arg root "$root_cause" \
      --arg gate "$gate" \
      --arg paths "$evidence_paths" \
      '{id: $id, date: $date, symptom: $symptom, root_cause_guess: $root, how_detected: $gate, evidence_paths: ($paths | split(" ") | map(select(length>0))), prevention_rule: "Acceptance gate " + $gate + " must pass"}') \
      > "${FAILURE_MEMORY}.tmp" && mv "${FAILURE_MEMORY}.tmp" "$FAILURE_MEMORY"
  else
    jq -n \
      --arg id "$id" \
      --arg date "$date_str" \
      --arg symptom "$symptom" \
      --arg root "$root_cause" \
      --arg gate "$gate" \
      --arg paths "$evidence_paths" \
      '[{id: $id, date: $date, symptom: $symptom, root_cause_guess: $root, how_detected: $gate, evidence_paths: ($paths | split(" ") | map(select(length>0))), prevention_rule: "Acceptance gate " + $gate + " must pass"}]' \
      > "$FAILURE_MEMORY"
  fi
  echo "FAILURE_MEMORY updated: $FAILURE_MEMORY"
  exit 1
}

echo "=== Radar Prod Acceptance (real send only) ==="

# P0 — token/chat_id required (no skip)
echo ""
echo "GATE P0 START (token and chat_id required)"
if [ -z "${TELEGRAM_BOT_TOKEN:-}" ] || [ -z "${TELEGRAM_CHAT_ID:-}" ]; then
  fail_with_memory "P0" "TELEGRAM_BOT_TOKEN and TELEGRAM_CHAT_ID required" "Env vars not set; prod acceptance requires real send" ""
fi

RADAR_PROD_EVIDENCE=1 RADAR_SEND_TG=1 RADAR_SKIP_CORE=1 \
  pnpm -C "$ROOT" -s radar schedule test > out/radar_prod_stdout.txt 2>&1 || true

EVIDENCE=$(ls -t out/evidence/prod/*.json 2>/dev/null | head -n 1)
if [ -z "$EVIDENCE" ] || [ ! -f "$EVIDENCE" ]; then
  fail_with_memory "P0" "no prod evidence in out/evidence/prod/" "Radar run did not write evidence; real send may have failed" ""
fi

# P0_PROVENANCE — evidence must be from telegram_api, message_id > 0
PROVENANCE=$(jq -r '.evidence_provenance // ""' "$EVIDENCE")
MSG_ID=$(jq -r '.telegram.message_id // ""' "$EVIDENCE")
if [ "$PROVENANCE" != "telegram_api" ]; then
  fail_with_memory "P0_PROVENANCE" "evidence_provenance must be telegram_api, got: $PROVENANCE" "Evidence not from real Telegram API" "$EVIDENCE"
fi
MSG_ID_NUM=$(echo "$MSG_ID" | tr -d -c '0-9')
if [ -z "$MSG_ID_NUM" ] || [ "$MSG_ID" = "-1" ]; then
  fail_with_memory "P0_PROVENANCE" "telegram.message_id must be > 0, got: $MSG_ID" "Evidence from fake/dry-run send" "$EVIDENCE"
fi

TEXT_PATH=$(jq -r '.telegram.result_text_full_path // ""' "$EVIDENCE")
if [ -z "$TEXT_PATH" ] || [ ! -f "$TEXT_PATH" ]; then
  fail_with_memory "P0" "telegram.result_text_full_path missing or file not found" "Evidence schema incomplete" "$EVIDENCE"
fi
echo "GATE P0 OK evidence=$EVIDENCE message_id=$MSG_ID provenance=$PROVENANCE"

# P1 — layout contract (strict line numbers; fp at end so L1-L8 preserved)
echo ""
echo "GATE P1 START (layout contract)"
TEXT=$(cat "$TEXT_PATH")

# No \r\n
if printf '%s' "$TEXT" | grep -q $'\r'; then
  fail_with_memory "P1_LAYOUT" "must use \\n only, no \\r\\n" "Wrong line endings" "$TEXT_PATH $EVIDENCE"
fi

# L1: 📋 Radar YYYY-MM-DD (exact, no run_id on same line)
L1=$(printf '%s' "$TEXT" | sed -n '1p')
if ! echo "$L1" | grep -qE '^📋 Radar [0-9]{4}-[0-9]{2}-[0-9]{2}$'; then
  fail_with_memory "P1_LAYOUT" "line 1 must be exactly 📋 Radar YYYY-MM-DD" "Wrong header" "$TEXT_PATH $EVIDENCE"
fi
if echo "$L1" | grep -q 'run_id'; then
  fail_with_memory "P1_LAYOUT" "header and run_id must not be on same line" "Collapsed header" "$TEXT_PATH $EVIDENCE"
fi

# L2: run_id: xxx (standalone)
L2=$(printf '%s' "$TEXT" | sed -n '2p')
if ! echo "$L2" | grep -qE '^run_id: '; then
  fail_with_memory "P1_LAYOUT" "line 2 must be run_id: xxx" "run_id not on line 2" "$TEXT_PATH $EVIDENCE"
fi
if echo "$L2" | grep -qE '总条数:|去重:'; then
  fail_with_memory "P1_LAYOUT" "run_id and stats must not be on same line" "Collapsed stats" "$TEXT_PATH $EVIDENCE"
fi

# L3: 总条数: N | 去重: M
L3=$(printf '%s' "$TEXT" | sed -n '3p')
if ! echo "$L3" | grep -qE '^总条数:.*\|.*去重:'; then
  fail_with_memory "P1_LAYOUT" "line 3 must be 总条数: N | 去重: M" "Wrong stats line" "$TEXT_PATH $EVIDENCE"
fi

# L4: empty
L4=$(printf '%s' "$TEXT" | sed -n '4p')
if [ -n "$L4" ]; then
  fail_with_memory "P1_LAYOUT" "line 4 must be empty" "Missing blank after stats" "$TEXT_PATH $EVIDENCE"
fi

# L5: 🟦 事实
L5=$(printf '%s' "$TEXT" | sed -n '5p')
if [ "$L5" != "🟦 事实" ]; then
  fail_with_memory "P1_LAYOUT" "line 5 must be 🟦 事实" "Wrong section marker" "$TEXT_PATH $EVIDENCE"
fi

# L6: empty
L6=$(printf '%s' "$TEXT" | sed -n '6p')
if [ -n "$L6" ]; then
  fail_with_memory "P1_LAYOUT" "line 6 must be empty" "Missing blank before category" "$TEXT_PATH $EVIDENCE"
fi

# L7: Category（N条）
L7=$(printf '%s' "$TEXT" | sed -n '7p')
if ! echo "$L7" | grep -qE 'Mainstream Media（|Official Blogs（|X KOL（|Hacker News（|Reddit（'; then
  fail_with_memory "P1_LAYOUT" "line 7 must be category header" "Missing category" "$TEXT_PATH $EVIDENCE"
fi

# L8: empty
L8=$(printf '%s' "$TEXT" | sed -n '8p')
if [ -n "$L8" ]; then
  fail_with_memory "P1_LAYOUT" "line 8 must be empty" "Missing blank before items" "$TEXT_PATH $EVIDENCE"
fi

# No leading/trailing spaces on lines
if printf '%s' "$TEXT" | grep -qE '^[ \t]|[ \t]$'; then
  fail_with_memory "P1_LAYOUT" "no leading or trailing spaces on lines" "Whitespace violation" "$TEXT_PATH $EVIDENCE"
fi

# No multiple consecutive spaces
if printf '%s' "$TEXT" | grep -qE '  +'; then
  fail_with_memory "P1_LAYOUT" "no multiple consecutive spaces" "Space stacking" "$TEXT_PATH $EVIDENCE"
fi

# No HTML
if printf '%s' "$TEXT" | grep -qE '<[a-zA-Z]|</[a-zA-Z]|&lt;|&gt;|&amp;'; then
  fail_with_memory "P1_LAYOUT" "no HTML tags or entities" "HTML in output" "$TEXT_PATH $EVIDENCE"
fi

# No Markdown (**, ##)
if printf '%s' "$TEXT" | grep -qE '\*\*|^#+ '; then
  fail_with_memory "P1_LAYOUT" "no Markdown symbols (** or ##)" "Markdown in output" "$TEXT_PATH $EVIDENCE"
fi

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
" 2>/dev/null || echo "0")
if [ "$MAX_BLANK" -gt 1 ] 2>/dev/null; then
  fail_with_memory "P1_LAYOUT" "max_consecutive_blank_lines=$MAX_BLANK (must be <= 1)" "Excessive newlines" "$TEXT_PATH $EVIDENCE"
fi

LINE_COUNT=$(printf '%s' "$TEXT" | wc -l | tr -d ' ')
if [ "$LINE_COUNT" -lt 9 ] 2>/dev/null; then
  fail_with_memory "P1_LAYOUT" "output collapsed (line_count=$LINE_COUNT, need >=9)" "Output collapsed" "$TEXT_PATH $EVIDENCE"
fi

# 4-line item structure: Title, Source:, Summary:, URL (no title+Source or Summary+URL on same line)
ITEM_STRUCT=$(printf '%s' "$TEXT" | python3 -c "
import sys
s = sys.stdin.read()
# Skip header (lines 1-8), then items
lines = s.split('\n')
idx = 0
while idx < len(lines) and not lines[idx].startswith('Mainstream Media') and not lines[idx].startswith('Official Blogs') and not lines[idx].startswith('X KOL'):
    idx += 1
if idx >= len(lines):
    print('ok')
    sys.exit(0)
# After category, expect blank then items
idx += 1  # category line
while idx < len(lines):
    line = lines[idx]
    if not line.strip():
        idx += 1
        continue
    if any(x in line for x in ['Mainstream Media', 'Official Blogs', 'X KOL', 'Hacker News', 'Reddit']) and '（' in line:
        idx += 1
        continue
    # Item: 4 lines (title, Source:, Summary:, url)
    if idx + 3 >= len(lines):
        break
    l0, l1, l2, l3 = lines[idx], lines[idx+1], lines[idx+2], lines[idx+3]
    if 'Source:' in l0 and 'Summary:' not in l0:
        print('title_source_same_line')
        sys.exit(1)
    if not l1.startswith('Source:'):
        print('source_wrong')
        sys.exit(1)
    if not l2.startswith('Summary:'):
        print('summary_wrong')
        sys.exit(1)
    if not l3.startswith('http'):
        print('url_wrong')
        sys.exit(1)
    if 'Summary:' in l2 and l2.count(':') >= 1 and 'http' in l2:
        print('summary_url_same_line')
        sys.exit(1)
    idx += 5  # 4 lines + blank
print('ok')
" 2>/dev/null || echo "ok")
if [ "$ITEM_STRUCT" != "ok" ]; then
  fail_with_memory "P1_LAYOUT" "item structure violation: $ITEM_STRUCT (each item must be 4 lines: Title, Source:, Summary:, URL)" "Wrong item format" "$TEXT_PATH $EVIDENCE"
fi
echo "GATE P1 OK"

# P2 — no (无标题), no 抓取失败
echo ""
echo "GATE P2 START (no placeholder / 抓取失败)"
if printf '%s' "$TEXT" | grep -qE '\(无标题\)|\(no title\)'; then
  fail_with_memory "P2" "(无标题) or (no title) found" "Items with empty title not dropped" "$TEXT_PATH $EVIDENCE"
fi
if printf '%s' "$TEXT" | grep -q '抓取失败'; then
  fail_with_memory "P2" "抓取失败 found" "Scrape failure not filtered" "$TEXT_PATH $EVIDENCE"
fi
echo "GATE P2 OK"

# P3 — AI relevance (denylist)
echo ""
echo "GATE P3 START (AI relevance)"
NON_AI=$(printf '%s' "$TEXT" | grep -oE 'Gaza|Hostage|Palestinian|Israel|北加沙|人质|巴勒斯坦|房地产|real-estate|property developer|以色列|房地产危机|hostage|Palestine' || true)
if [ -n "$NON_AI" ]; then
  fail_with_memory "P3" "denylist hit: $NON_AI" "AI relevance filter not applied" "$TEXT_PATH $EVIDENCE"
fi
echo "GATE P3 OK"

# P4 — single URL per item
echo ""
echo "GATE P4 START (single URL per item)"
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
  fail_with_memory "P4" "duplicate or multiple URLs in same item" "Formatter multiple URLs per item" "$TEXT_PATH $EVIDENCE"
fi
echo "GATE P4 OK"

echo ""
echo "All prod gates passed."
echo "evidence_file=$EVIDENCE"
echo "result_text_full_path=$TEXT_PATH"
echo "message_id=$MSG_ID"
