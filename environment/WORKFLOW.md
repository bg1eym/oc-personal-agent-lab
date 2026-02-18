# Ralph Loop (Project Version)

Evidence-first, gate-enforced iteration. Gates are human-defined; Failure Memory enforces coverage and regression.

## Step 0 — Capture Evidence (REAL preferred)

```bash
bash scripts/workflow.sh capture
```

- **Real mode**: With `TELEGRAM_BOT_TOKEN`, `TELEGRAM_CHAT_ID`, and `RADAR_SEND_TG=1`, runs radar schedule test and sends to Telegram. Captures Telegram API response (message_id, result.text).
- **Dry-run**: Without token or with `ACCEPTANCE_SKIP_TG=1`, runs radar without TG send. Evidence still written to disk (radar JSON + final text).
- Output: `evidence_json=...`, `evidence_txt=...`, `mode=real|dry_run`, `message_id=...` (real only)

## Step 1 — Update Failure Memory (append with evidence)

```bash
bash scripts/workflow.sh memorize
```

- Reads latest capture evidence.
- Appends to `environment/FAILURE_MEMORY.json` (append-only).
- Each record: `id`, `symptom`, `evidence_json_path`, `evidence_txt_path`, `excerpt_first_200`, `detection_hint`.
- Output: `memorize_ok appended=N`

## Step 2 — Run Gates (human-defined) + Regression (from failure memory)

```bash
bash scripts/workflow.sh accept
```

- **Gates**: `environment/GATES.md` defines rules; `scripts/gates/check_gates.sh` executes them against latest evidence.
- **Regression**: For each failure in FAILURE_MEMORY, runs `detection_hint` as a regression check (prevent recurrence only).
- Output: `GATE <name> PASS/FAIL evidence=<...> excerpt="<...>"`, `REGRESSION <failure_id> PASS/FAIL evidence=<...>`

## Step 3 — Fix Code

- Address any GATE or REGRESSION failures.
- Do not change gate definitions to pass; fix the output.

## Step 4 — Repeat

```bash
bash scripts/workflow.sh loop
```

- Runs: capture → memorize → coverage → accept
- Any step FAIL => exit != 0
