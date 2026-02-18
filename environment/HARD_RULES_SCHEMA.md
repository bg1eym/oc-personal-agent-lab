# HARD_RULES.json Schema (v2.0.0)

This document defines the schema for `environment/HARD_RULES.json`, the
immutable E2E contract that governs all Radar/Telegram acceptance paths.

---

## Top-level Fields

| Field                        | Type    | Required | Description                                          |
| ---------------------------- | ------- | -------- | ---------------------------------------------------- |
| `version`                    | string  | yes      | Schema version (currently `"2.0.0"`)                 |
| `mode`                       | string  | yes      | `"STRICT"` or `"PERMISSIVE"`                         |
| `immutable`                  | boolean | yes      | If true, no runtime override may disable enforcement |
| `require_full_pipeline`      | boolean | yes      | Require schedule+render+send+readback                |
| `require_provenance_chain`   | boolean | yes      | Require sha256 hash chain validation                 |
| `require_tg_readback_layout` | boolean | yes      | Layout must use TG readback text only                |
| `require_audit_logs`         | boolean | yes      | Audit directory must be created for every run        |
| `require_render_manifest`    | boolean | yes      | render_manifest.json is required evidence            |
| `enforcement_mode`           | string  | yes      | Same as `mode` (backward compat)                     |

## Environment Constraints

| Field                    | Type     | Description                                |
| ------------------------ | -------- | ------------------------------------------ |
| `forbidden_env_prefixes` | string[] | Env var name prefixes that trigger BLOCKED |
| `forbidden_env_exact`    | string[] | Exact env var names that trigger BLOCKED   |

## Pipeline Requirements

| Field                          | Type    | Description                            |
| ------------------------------ | ------- | -------------------------------------- |
| `require_real_tg_for_pass`     | boolean | Token+chatId required for PASS         |
| `require_schedule_in_same_run` | boolean | Schedule must run (no regression-only) |
| `require_render_called`        | boolean | Render step must execute               |
| `require_send_called`          | boolean | TG send must happen                    |
| `require_readback_called`      | boolean | TG readback must happen                |
| `layout_input_source_required` | string  | Always `"TG_READBACK"`                 |

## Exit Codes

```json
"exit_codes": {
  "BLOCKED": 42,
  "FAIL": 1,
  "PASS": 0
}
```

These are the ONLY exit codes permitted. No other module may define exit codes.

## Evidence Configuration

| Field                      | Type   | Description                                    |
| -------------------------- | ------ | ---------------------------------------------- |
| `evidence_root_dir`        | string | Root directory for evidence (`"out/evidence"`) |
| `evidence_kind`            | string | Subdirectory for evidence kind                 |
| `freshness_window_seconds` | number | Max age of evidence files in seconds           |

## Anti-Cheat Rules

```json
"anti_cheat": {
  "max_single_item_placeholder": true,
  "forbidden_domains": ["example.com"],
  "forbidden_title_keywords": ["Example"],
  "require_item_count_consistency": true,
  "require_pipeline_run_id_match": true,
  "require_evidence_freshness": true
}
```

| Rule                    | ID  | Description                                                |
| ----------------------- | --- | ---------------------------------------------------------- |
| Single-item placeholder | A1  | 1 item with example.com domain or "Example" title → FAIL   |
| Item count consistency  | A2  | Pipeline produces >10 items but render outputs 1 → FAIL    |
| Pipeline run_id match   | A3  | render_manifest pipeline_run_id must match evidence → FAIL |
| Evidence freshness      | A4  | Evidence older than `freshness_window_seconds` → FAIL      |

## Render Manifest

```json
"require_render_manifest": true,
"render_manifest_required_fields": [
  "pipeline_run_id",
  "render_input_sha256",
  "render_output_sha256",
  "render_git_hash",
  "render_timestamp"
]
```

The manifest proves the render step happened with traceable hashes.
`render_git_hash` may be resolved from nested `render_version.git_sha`.
`render_timestamp` may be resolved from top-level `timestamp`.

Acceptance verifies: `render_input_sha256 == pipeline_output_sha256`.

## Audit Files

```json
"required_audit_files": [
  "acceptance.log",
  "commands.log",
  "decisions.jsonl",
  "summary.json"
]
```

Every acceptance run creates `out/audit/<run_id>/` with these files.
BLOCKED runs still create the directory with `summary.json`.
Missing any file before claiming PASS → FAIL.

## Ledger Paths

```json
"ledger_paths": {
  "iteration_ledger": "environment/ITERATION_LEDGER.json",
  "failure_memory": "environment/FAILURE_MEMORY.json"
}
```

## Immutability Contract

When `immutable: true`:

- `guardOrExit()` ignores any `opts.mode` override — always uses config `mode`
- `opts.needToken` is ignored — always uses `require_real_tg_for_pass`
- `opts.forbidMock` is ignored — always `true`
- No CLI flag or environment variable can weaken enforcement
- The only way to change behavior is to edit `HARD_RULES.json` directly

## Enforcement Points

| Module                                       | When            | What                                |
| -------------------------------------------- | --------------- | ----------------------------------- |
| `environment/guard.ts`                       | import time     | Loads and validates HARD_RULES.json |
| `runtime/radar/cli.ts`                       | RADAR_SEND_TG=1 | Calls guardOrExit()                 |
| `src/telegram-integration/send_unified.ts`   | Real send       | Calls guardOrExit()                 |
| `scripts/acceptance_radar_real_tg_layout.sh` | Every run       | Shell-level P0 check + reads config |
| `scripts/acceptance_core.sh`                 | Every run       | Validates HARD_RULES.json exists    |
