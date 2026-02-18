# Gates (Human-Defined, Executable Contract)

Gates are defined here. `scripts/gates/check_gates.sh` implements them against evidence.

## A) Layout / Newline Rules

- Each item must have 4 lines:
  - Title
  - Source: ...
  - Summary: ... (may be empty but must have placeholder: `Summary: —`)
  - URL: https://...
- Section rules:
  - One blank line before each section
  - Section header on its own line
- Blank line rules:
  - At most 1 consecutive blank line (`max_consecutive_blank_lines <= 1`)
  - Forbidden: global collapse to single line (total lines >= threshold, must contain blank lines)

**Detection**: `line_metrics.max_consecutive_blank_lines`, `line_metrics.total_lines`, item 4-line structure.

## B) Content Consistency

- Forbidden: `(无标题)` in final output. Must replace with "标题缺失" or drop.
- Forbidden: 2 URLs in same item (e.g. short + long link). Keep one.
- For paywall/403/timeout: must show `Reason: paywall|403|timeout` and `Summary: —` (no confusion).

**Detection**: `(无标题)`, `url_count >= 2` per item, `Reason:` + `Summary: —` pattern.

## C) AI Relevance

- Mainstream Media: only AI/LLM/robots/chips/compute/policy topics.
- Non-AI topics (Middle East conflict, Palestine, real estate, etc.): must go to "Dropped (non-ai)" count, not in final output.
- Detection: allowlist/denylist keywords + source classification. No empty checks.

**Detection**: denylist `Gaza|Palestinians|hostage|real estate` in output => FAIL.

## D) Evidence Requirements (First-Hand)

- Capture evidence must include:
  - `telegram_response_text` (when real)
  - `final_output_text` (full path)
  - `line_metrics` (line count, blank lines, single-line collapse)
  - `item_metrics` (per item: title_missing, url_count, topic_score)

**Detection**: evidence schema validation.

---

## Contracted Error Types (for coverage check)

Each failure in FAILURE_MEMORY must match one of these (by symptom or detection_hint):

- `(无标题)` / no_title
- double_url_in_item
- non_ai_topic
- excess_blank_lines
- output_collapsed_single_line
- output_issues_detected
- evidence_captured
- evidence_fingerprint / Multiple execution bodies / wrong repo
- Toolchain / tsx
- output_contract / HTML / formatting
- evidence_schema
- 08:30 / evidence

## EXEMPTIONS

(Add here when a failure type is intentionally not covered by gates. Must state reason.)

- (none)
