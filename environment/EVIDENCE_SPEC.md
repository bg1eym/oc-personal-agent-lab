# Evidence Specification

## Directory Standard

```
out/evidence/<domain>/<run_id>.json
```

- `<domain>`: e.g. `demo`, `radar`, `telegram`, `gateway`
- `<run_id>`: unique per run, e.g. `mlru38fk-4ysf1u` (timestamp-based)

## Minimal Schema (Stable Across Projects)

Evidence JSON must include these fields:

```json
{
  "fingerprint": {
    "repo_path": "/path/to/repo",
    "pkg_name": "openclaw@1.0.0",
    "git_sha": "abc1234",
    "entry": "scripts/demo_emit_output.sh",
    "node": "v22.0.0",
    "pnpm": "10.0.0",
    "cwd": "/path/to/repo"
  },
  "run_id": "mlru38fk-4ysf1u",
  "timestamp": "2026-02-18T10:00:00.000Z",
  "inputs_summary": {
    "DEMO_BAD_HTML": "0",
    "RADAR_SKIP_CORE": "1"
  },
  "final_output": {
    "text_full_path": "/path/to/out/radar/final_<run_id>.txt",
    "text_preview_first_500": "exact final emitted text...",
    "byte_scan_metrics": {
      "forbidden_token_counts": {},
      "max_consecutive_blank_lines": 1
    }
  },
  "acceptance": {
    "gates_run": ["core", "output_contract", "evidence", "regression"],
    "gates_failed": []
  }
}
```

### Required Fields

| Field                                 | Type   | Description                                                       |
| ------------------------------------- | ------ | ----------------------------------------------------------------- |
| `fingerprint.repo_path`               | string | Absolute path to repo root                                        |
| `fingerprint.pkg_name`                | string | Package name and version                                          |
| `fingerprint.git_sha`                 | string | Git short SHA                                                     |
| `fingerprint.entry`                   | string | Entry point (script or module)                                    |
| `fingerprint.node`                    | string | Node version                                                      |
| `fingerprint.pnpm`                    | string | pnpm version                                                      |
| `fingerprint.cwd`                     | string | Working directory at run time                                     |
| `run_id`                              | string | Unique run identifier                                             |
| `timestamp`                           | string | ISO 8601                                                          |
| `inputs_summary`                      | object | Env toggles relevant to run                                       |
| `final_output.text_full_path`         | string | Path to full text file (e.g. out/radar/final\_&lt;run_id&gt;.txt) |
| `final_output.text_preview_first_500` | string | Exact final emitted text (first 500 chars)                        |
| `final_output.byte_scan_metrics`      | object | Counts of forbidden tokens, max blank lines (≤1)                  |
| `acceptance.gates_run`                | array  | List of gates executed                                            |
| `acceptance.gates_failed`             | array  | List of gates that failed                                         |

### Rule

Evidence must be written even on failure (best-effort). If the run crashes, write partial evidence with whatever output was produced.

## Radar Evidence Schema

For `out/evidence/radar/<run_id>.json`:

- `counts`: original_item_count, deduped_count, dropped_count, non_ai_filtered_count
- `final_output.text_full_path`: path to `out/radar/final_<run_id>.txt`
- `ai_filter_report` (optional): dropped_examples, allow_examples

## Prod Layout Evidence Schema (Readback-based)

Evidence is stored per run: `out/evidence/prod_layout/<run_id>/`

A "real run" means Telegram sendMessage succeeded (message_id returned), followed by a readback via forwardMessage + deleteMessage.

### Directory contents

| File                         | Written by        | Description                                         |
| ---------------------------- | ----------------- | --------------------------------------------------- |
| `send_response_raw.json`     | TS pipeline       | Full Telegram sendMessage API response              |
| `sent_text.txt`              | TS pipeline       | Message payload before sending                      |
| `send_evidence.json`         | TS pipeline       | Send-side metadata (run_id, sha256, etc.)           |
| `readback_response_raw.json` | Acceptance script | Full Telegram forwardMessage API response           |
| `readback_text.txt`          | Acceptance script | Text from forwardMessage result (TG storage layer)  |
| `layout_check_report.json`   | Acceptance script | All layout violations + diff snippet (<=30 lines)   |
| `evidence_manifest.json`     | Acceptance script | Hashes, message_id, timestamps, LAYOUT_INPUT_SOURCE |

### send_evidence.json schema

```json
{
  "run_id": "...",
  "evidence_dir": "out/evidence/prod_layout/<run_id>",
  "send_response_raw_path": "...",
  "sent_text_full_path": "...",
  "message_id": 12345,
  "send_sha256": "<sha256 of sent_text.txt>"
}
```

### evidence_manifest.json schema

```json
{
  "run_id": "...",
  "sent_sha256": "...",
  "readback_sha256": "...",
  "message_id": 12345,
  "timestamps": { "evidence_created": "2026-02-18T12:00:00Z" },
  "LAYOUT_INPUT_SOURCE": "TG_READBACK",
  "layout_result": "OK|FAIL"
}
```

### layout_check_report.json schema

```json
{
  "result": "OK|FAIL",
  "violations": [{ "rule_id": "HEADER_L1", "line_no": 1, "snippet": "..." }],
  "first_rule_id": "HEADER_L1|none",
  "diff_snippet": "1: ...\n2: ..."
}
```

### stdout contract

Missing token/chat_id (exit 43):

```
=== Radar Real TG Layout Acceptance ===
MODE: REAL_TG
REQUEST_INPUT: TELEGRAM_BOT_TOKEN, TELEGRAM_CHAT_ID
ACTION: Ask user for token/chat_id (do not proceed)
RUN_CMD: TELEGRAM_BOT_TOKEN=<real> TELEGRAM_CHAT_ID=<real> bash scripts/acceptance_radar_real_tg_layout.sh
VERIFIED_BY: scripts/acceptance_radar_real_tg_layout.sh
```

Real run (exit 0 or 1):

```
=== Radar Real TG Layout Acceptance ===
MODE: REAL_TG
GATE-R1 OK: RENDER_CALLED=1
GATE-R2 OK: SEND_CALLED=1 message_id=<id>
GATE-R3 OK: READBACK_CALLED=1 readback_message_id=<id>
GATE-R4 <PASS|FAIL>: LAYOUT_INPUT_SOURCE=TG_READBACK layout_contract=<OK|FAIL> rule_id=<...>
EVIDENCE: run_id=<...> base_dir=out/evidence/prod_layout/<run_id>/
VERIFIED_BY: scripts/acceptance_radar_real_tg_layout.sh
```

### Layout contract rules (applied to readback_text.txt only)

| Rule ID                     | Description                                           |
| --------------------------- | ----------------------------------------------------- |
| `LF_ONLY`                   | No `\r` characters                                    |
| `NO_HTML`                   | No HTML tags                                          |
| `NO_MARKDOWN`               | No `**`, `__`, `~~`, backticks, `[]()`                |
| `NO_LEADING_TRAILING_SPACE` | No leading/trailing spaces on non-empty lines         |
| `NO_MULTI_SPACE`            | No consecutive spaces within a line                   |
| `HEADER_L1`–`HEADER_L6`     | Fixed header structure (📋 Radar, run_id, counts, 🟦) |
| `ITEM_BAD_TITLE`            | `(无标题)` or `(no title)` present                    |
| `ITEM_BAD_SUMMARY`          | `抓取失败`, `超时`, `403`, `摘要不可用` present       |
| `ITEM_MULTI_URL`            | Line with more than one `https://`                    |
