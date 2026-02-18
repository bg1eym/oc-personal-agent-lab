# Environment Hard Rules (Authoritative)

This document is the **authoritative** reference for environment constraints,
exit code contracts, and required audit artifacts for all acceptance and
radar-to-Telegram paths.

All acceptance scripts, radar CLI entrypoints, and TG send pipelines MUST
enforce these rules. They are also codified in `environment/HARD_RULES.json`
(machine-readable) and `environment/guard.ts` (enforcement module).

---

## Forbidden Environment Variables

If **any** of the following env vars is set to a non-empty value, the run
MUST exit with code **42** (BLOCKED) and print the triggering variable:

| Variable          | Reason                               |
| ----------------- | ------------------------------------ |
| `RADAR_SKIP_CORE` | Bypasses real pipeline core          |
| `MOCK`            | Generic mock flag                    |
| `DRY_RUN`         | Dry-run flag                         |
| `PREVIEW`         | Preview mode — no real send          |
| `TG_MOCK`         | Telegram mock flag                   |
| `RADAR_MOCK`      | Radar mock flag                      |
| `RADAR_DRYRUN`    | Radar dry-run flag                   |
| `RADAR_DRY_RUN`   | Radar dry-run flag (underscore form) |
| `RADAR_PREVIEW`   | Radar preview flag                   |
| `TG_DRYRUN`       | TG dry-run flag                      |

Additional prefix-based blocking (from `HARD_RULES.json`):

- `MOCK*`, `DRY*`, `PREVIEW*`, `FAKE*`, `STUB*` — any env var whose name
  starts with these prefixes is forbidden.

---

## Exit Code Contract

| Code | Meaning | When                                                           |
| ---- | ------- | -------------------------------------------------------------- |
| 0    | PASS    | All gates passed with real pipeline + TG send + readback proof |
| 1    | FAIL    | Pipeline ran but one or more gates failed                      |
| 42   | BLOCKED | Missing token/chat_id, forbidden env var, or config missing    |

Exit codes are defined exclusively in:

- `environment/HARD_RULES.json` (`blocked_exit_code`, `fail_exit_code`, `pass_exit_code`)
- `environment/guard.ts` (TypeScript enforcement)

No other file may hardcode these values.

---

## Required Credentials

For any acceptance run to produce a PASS verdict:

- `TELEGRAM_BOT_TOKEN` — must be set, non-empty, valid format
- `TELEGRAM_CHAT_ID` — must be set, non-empty

If either is missing, the script MUST:

1. Exit with code **42**
2. Print exactly: `BLOCKED: missing TELEGRAM_BOT_TOKEN or TELEGRAM_CHAT_ID`
3. NOT print "VERIFIED" or any claim of pass

---

## Required Audit Artifacts

Every acceptance run MUST generate a unique `run_id` and create:

```
out/audit/<run_id>/
├── acceptance.log     Full stdout/stderr capture
├── commands.log       Executed commands with cwd + exit code
├── decisions.jsonl    Gate decisions as JSON lines (P0..P4)
└── summary.json       Final run summary (verdict, exit code, gates)
```

### decisions.jsonl Schema

Each line is a JSON object with at minimum:

```json
{
  "gate": "P0",
  "status": "PASS|FAIL|BLOCKED",
  "reason": "...",
  "timestamp": "ISO-8601",
  "run_id": "..."
}
```

Gate-specific fields:

- **P0**: `forbidden_vars` (array), `reason` ("missing_token"|"forbidden_env")
- **P1**: `pipeline_run_id`, `evidence_radar_path`
- **P2**: `message_id`, `readback_message_id`, `readback_text_path`, `api_paths`
- **P3**: `sha` (object with pipeline/rendered/sent/readback), `mismatch_field`, `evidence_manifest_path`
- **P4**: `layout_report_path`, `violations_count`, `first_rule_id`

### summary.json Schema

```json
{
  "run_id": "...",
  "started_at": "ISO-8601",
  "finished_at": "ISO-8601",
  "verdict": "PASS|FAIL|BLOCKED",
  "exit_code": 0,
  "pipeline_run_id": "...",
  "gates_run": ["P0", "P1", "P2", "P3", "P4"],
  "gates_failed": [],
  "evidence_dir": "...",
  "audit_dir": "out/audit/<run_id>"
}
```

---

## Gate Specification

### GATE-P0: Environment + Token Check (BLOCKER)

- Check all forbidden env vars → exit 42 if any set
- Check `TELEGRAM_BOT_TOKEN` + `TELEGRAM_CHAT_ID` → exit 42 if missing
- Log decision to `decisions.jsonl`

### GATE-P1: Pipeline Execution + Freshness

- Run `pnpm -s radar schedule test` with `RADAR_PROD_LAYOUT_EVIDENCE=1 RADAR_SEND_TG=1`
- Extract `pipeline_run_id` from produced evidence
- Verify evidence file freshness (mtime within this run window)
- Verify provenance object exists in radar evidence

### GATE-P2: Telegram Send + Readback

- Verify message was sent (message_id > 0)
- Perform TG readback via `forwardMessage` API
- Write readback artifacts to `out/evidence/prod_layout/<run_id>/`
- Delete forwarded copy

### GATE-P3: Provenance Binding (Anti-Cheat)

Verify the sha256 hash chain:

1. `render_input_sha256` == `pipeline_output_sha256`
2. `rendered_text_sha256` == sha256(sent_text minus fp= line)
3. `send_sha256` == sha256(readback_text)

Any mismatch → FAIL with the mismatched field identified.

### GATE-P4: Layout Contract (TG Readback ONLY)

- Layout validation MUST run on `readback_text.txt` (TG storage layer)
- NOT on `sent_text.txt` or any other source
- Produces `layout_check_report.json` with machine-readable violations
- `LAYOUT_INPUT_SOURCE` is always `TG_READBACK`

---

## Failure Modes Explicitly Prevented

| ID  | Failure Mode                                         | Prevention                                  |
| --- | ---------------------------------------------------- | ------------------------------------------- |
| F1  | Claiming pass without real TG proof                  | Token check + readback gate                 |
| F2  | Using old/stale evidence                             | Freshness check on evidence mtime           |
| F3  | Layout validated on sent_text instead of TG readback | Gate-P4 input is strictly readback_text.txt |
| F4  | Claiming pass without writing audit artifacts        | Audit dir created first; summary written    |
| F5  | Bypassing via mock/dry-run env vars                  | Forbidden env check at GATE-P0              |

---

## Configuration Files

| File                            | Purpose                                                    |
| ------------------------------- | ---------------------------------------------------------- |
| `environment/HARD_RULES.json`   | Machine-readable rules (exit codes, forbidden envs, paths) |
| `environment/guard.ts`          | TypeScript enforcement module                              |
| `environment/ENV_HARD_RULES.md` | This document (authoritative reference)                    |
| `runtime/audit/writer.ts`       | TypeScript audit trail writer                              |

---

---

## APF v2 Overview (Multi-Agent)

### Roles and Artifacts

| Role         | Outputs                                                  | Must NOT do      |
| ------------ | -------------------------------------------------------- | ---------------- |
| orchestrator | Coordinates pipeline, writes evidence_manifest           | —                |
| fetcher      | sources_raw.json                                         | —                |
| filter_rank  | filtered_items.json                                      | —                |
| renderer     | rendered_text.txt, render_meta.json                      | Call send/tg API |
| sender       | sent_text.txt, send_response_raw.json, readback_text.txt | Filter, render   |
| verifier     | acceptance_report.json                                   | —                |

### Artifacts Directory

```
out/artifacts/<run_id>/
├── fetcher/sources_raw.json
├── filter_rank/filtered_items.json
├── renderer/rendered_text.txt
├── renderer/render_meta.json
├── sender/sent_text.txt
├── sender/send_response_raw.json
├── sender/readback_text.txt
├── verifier/acceptance_report.json
└── evidence_manifest.json   # Full provenance chain + paths
```

### Provenance Chain

- `fetch_sha` → `filter_sha` → `render_sha` → `send_sha` → `readback_sha`
- `render_meta.json` must contain `input_filter_sha`
- `evidence_manifest.json` must contain full chain + paths

### Matrix v2 Scenarios

| Scenario             | Env                               | Expected                                |
| -------------------- | --------------------------------- | --------------------------------------- |
| A: no token          | `env -u TELEGRAM_*`               | TG_E2E exit 42 + audit; LOCAL_ONLY pass |
| B: forbidden env     | `RADAR_MOCK=1`                    | exit 42                                 |
| C: forbidden env     | `RADAR_SKIP_CORE=1`               | exit 42                                 |
| D: failure injection | `APF_TEST_RENDER_EMPTY=1`         | FAIL (empty render)                     |
| E: failure injection | `APF_TEST_SKIP_READBACK=1`        | FAIL (no readback)                      |
| F: failure injection | `APF_TEST_FORCE_MINIMAL_FILTER=1` | FAIL (filter ≤1 with sources>5)         |

### Test-Only Env Vars

`APF_TEST_RENDER_EMPTY`, `APF_TEST_SKIP_READBACK`, `APF_TEST_FORCE_MINIMAL_FILTER` are declared in `HARD_RULES.json` `test_only_env_vars`. They MUST be BLOCKED (exit 42) when running TG_E2E. LOCAL_ONLY scripts may use them for failure injection tests.

---

## Enforcement Points

Guard module (`environment/guard.ts`) is called by:

1. `runtime/radar/cli.ts` — when `RADAR_SEND_TG=1`
2. `src/telegram-integration/send_unified.ts` — when `RADAR_SEND_TG=1` or `RADAR_PROD_EVIDENCE=1`
3. `scripts/acceptance_radar_real_tg_layout.sh` — at GATE-P0 (shell-level checks)
4. `scripts/acceptance_radar_real_e2e.sh` — reads from `HARD_RULES.json`
5. `scripts/acceptance_core.sh` — validates `HARD_RULES.json` exists and is valid
