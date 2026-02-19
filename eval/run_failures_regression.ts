#!/usr/bin/env -S node --import tsx

/**
 * Failures regression: re-parse golden/failures.jsonl, assert no crash,
 * compare failure rates with baseline. Fails if rate increases > 5%.
 */

import { readFileSync, existsSync, writeFileSync, mkdirSync } from "node:fs";
import { join, resolve } from "node:path";
import { parseConversation } from "./parse_conversation.js";
import type { FailureRecord, FailuresBaseline } from "./types.js";

const GOLDEN_DIR = resolve(process.cwd(), "golden");
const FAILURES_PATH = join(GOLDEN_DIR, "failures.jsonl");
const BASELINE_PATH = join(GOLDEN_DIR, "failures_baseline.json");
const MAX_SAMPLES = 50;
const RATE_INCREASE_THRESHOLD = 0.05;

function loadFailures(): FailureRecord[] {
  if (!existsSync(FAILURES_PATH)) {
    return [];
  }
  const raw = readFileSync(FAILURES_PATH, "utf8");
  const lines = raw.split("\n").filter((l) => l.trim());
  const records: FailureRecord[] = [];
  for (const line of lines) {
    try {
      records.push(JSON.parse(line) as FailureRecord);
    } catch {
      /* skip malformed */
    }
  }
  return records.slice(-MAX_SAMPLES);
}

function main() {
  const failures = loadFailures();

  if (failures.length === 0) {
    console.log("test:failures: no failure records; skipping regression");
    process.exit(0);
  }

  let constraintsStillFail = 0;
  let acceptanceStillFail = 0;
  let total = 0;

  for (const rec of failures) {
    try {
      const parsed = parseConversation(rec.user_content);
      total++;
      if (!parsed.constraints_parsed) {
        constraintsStillFail++;
      }
      if (!parsed.acceptance_parsed) {
        acceptanceStillFail++;
      }
    } catch (err) {
      console.error("test:failures: crash on", rec.source_message_id, err);
      process.exit(1);
    }
  }

  const constraintsFailRate = total > 0 ? constraintsStillFail / total : 0;
  const acceptanceFailRate = total > 0 ? acceptanceStillFail / total : 0;
  const failureCount = failures.length;

  const current: FailuresBaseline = {
    failure_count: failureCount,
    constraints_fail_rate: constraintsFailRate,
    acceptance_fail_rate: acceptanceFailRate,
    recorded_at: new Date().toISOString(),
  };

  console.log("test:failures: regression stats");
  console.log(`  samples: ${total}`);
  console.log(
    `  constraints still fail: ${constraintsStillFail} (${(constraintsFailRate * 100).toFixed(1)}%)`,
  );
  console.log(
    `  acceptance still fail: ${acceptanceStillFail} (${(acceptanceFailRate * 100).toFixed(1)}%)`,
  );

  let baseline: FailuresBaseline | null = null;
  if (existsSync(BASELINE_PATH)) {
    try {
      baseline = JSON.parse(readFileSync(BASELINE_PATH, "utf8")) as FailuresBaseline;
    } catch {
      baseline = null;
    }
  }

  if (!baseline) {
    if (!existsSync(GOLDEN_DIR)) {
      mkdirSync(GOLDEN_DIR, { recursive: true });
    }
    writeFileSync(BASELINE_PATH, JSON.stringify(current, null, 2));
    console.log("test:failures: baseline created at", BASELINE_PATH);
    process.exit(0);
  }

  const constraintsDelta = current.constraints_fail_rate - baseline.constraints_fail_rate;
  const acceptanceDelta = current.acceptance_fail_rate - baseline.acceptance_fail_rate;

  if (constraintsDelta > RATE_INCREASE_THRESHOLD) {
    console.error(
      `test:failures: FAIL - constraints fail rate increased ${(constraintsDelta * 100).toFixed(1)}% (threshold ${RATE_INCREASE_THRESHOLD * 100}%)`,
    );
    process.exit(1);
  }
  if (acceptanceDelta > RATE_INCREASE_THRESHOLD) {
    console.error(
      `test:failures: FAIL - acceptance fail rate increased ${(acceptanceDelta * 100).toFixed(1)}% (threshold ${RATE_INCREASE_THRESHOLD * 100}%)`,
    );
    process.exit(1);
  }

  console.log("test:failures: PASS - failure rates within baseline");
}

main();
