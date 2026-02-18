# Agent Workflow Contract

## Definitions

- **Contract**: A machine-checkable specification of required behavior. Contracts are permanent; they define what "correct" means for this project.
- **Gate**: A single executable check that must pass. Gates read first-hand artifacts (evidence files, output files) and fail if the artifact violates the contract.
- **Evidence**: A JSON artifact produced by a run, containing fingerprint, inputs, and the actual final output. Evidence is the source of truth for acceptance.
- **Regression**: A previously fixed failure that reappears. Detected by comparing current evidence against `FAILURE_MEMORY.json`.
- **Iteration**: One cycle of: run → produce evidence → run acceptance → record outcome.

## Rules

1. **Every iteration must generate evidence artifacts.** No run that produces user-visible output may complete without writing evidence to `out/evidence/<domain>/<run_id>.json`.

2. **Acceptance must use first-hand artifacts.** Gates read files produced by the program (evidence JSON, output files). Logs, principles, or "should" statements are not sufficient.

3. **Gates are permanent.** Removing or weakening gates is forbidden. New gates may be added; existing gates may only be made stricter.

4. **Each successful iteration must add ≥1 new gate OR strengthen an existing gate.** The system must become more strict over time.

5. **Evidence must be written even on failure.** Best-effort: if the run fails, write partial evidence with whatever output was produced.

## Transport-Agnostic Messaging Rules

- **Output must be validated after rendering.** Contract checks run on the final emitted text/bytes, not on intermediate representations.
- **Final payload is the source of truth.** Whatever bytes/text the user receives is what must pass the contract.
- **No pre-render assumptions.** A "safe" intermediate format does not guarantee a safe final output.

## Radar Output Contract v1

- **纯文本**：不得包含 `<` `>` `&lt;` `&gt;` `&amp;`
- **换行**：连续空行最多 1 个（`\n\n` 允许，禁止 `\n\n\n` 及以上）
- **结构**：必须包含 📋 Radar、run_id、总条数、去重、🟦 事实、分类
- **标题**：不得出现 "(无标题)"，缺失则丢弃并计入 dropped_count

## AI Relevance Filter

- 每条 item 需有 `ai_relevance_score` 或 `ai_relevance_label`（ALLOW/DROP）
- 最终输出中所有 item 必须 ALLOW
- Gaza/Palestine/hostage/real estate 等关键词默认 DROP

## 08:30 Automation

- 脚本：`scripts/radar-0830.sh`
- `RADAR_SKIP_SEND=1 bash scripts/radar-0830.sh` 必须 exit 0 并生成当日 evidence

## How to Run Acceptance

```bash
# Full acceptance (core + output contract + evidence + regression)
bash scripts/acceptance.sh

# Radar-specific (6 gates, evidence-based)
bash scripts/acceptance_radar_contract.sh

# Individual gates
bash scripts/acceptance_core.sh
bash scripts/acceptance_output_contract.sh
bash scripts/acceptance_evidence.sh
bash scripts/acceptance_regression.sh
```

## Iteration Ledger

`environment/ITERATION_LEDGER.json` is append-only. Each successful iteration appends an entry with timestamp, gates run, and outcome. Do not remove or modify past entries.
