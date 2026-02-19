#!/usr/bin/env -S node --import tsx

/**
 * Eval runner: parses samples, computes failure_reasons, appends to golden/failures.jsonl.
 * Failure-to-Golden: only failed samples are recorded; success path is untouched.
 */

import { createHash } from "node:crypto";
import { readFileSync, appendFileSync, existsSync, mkdirSync, writeFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { parseConversation } from "./parse_conversation.js";
import type { EvalSample, EvalResult, EvalReport, FailureRecord, ParsedIR } from "./types.js";

const GOLDEN_DIR = resolve(process.cwd(), "golden");
const FAILURES_PATH = join(GOLDEN_DIR, "failures.jsonl");
const OUT_DIR = resolve(process.cwd(), "out");
const REPORT_PATH = join(OUT_DIR, "report.md");

function loadSamples(samplesPath: string): EvalSample[] {
  if (!existsSync(samplesPath)) {
    return [];
  }
  const raw = readFileSync(samplesPath, "utf8");
  const lines = raw.split("\n").filter((l) => l.trim());
  return lines.map((line) => {
    try {
      return JSON.parse(line) as EvalSample;
    } catch {
      return { user_content: line, task_id: "unknown" } as EvalSample;
    }
  });
}

function computeFailureReasons(parsed: ParsedIR, reportContent?: string): string[] {
  const reasons: string[] = [];

  if (!parsed.ir_has_structured_fields) {
    reasons.push("ir_has_structured_fields=false");
  }
  if (!parsed.constraints_parsed) {
    reasons.push("constraints_parsed=false");
  }
  if (!parsed.acceptance_parsed) {
    reasons.push("acceptance_parsed=false");
  }
  const traceErrors = parsed.trace?.errors ?? [];
  if (traceErrors.length > 0) {
    reasons.push(`trace_errors: ${traceErrors.slice(0, 3).join("; ")}`);
  }

  if (reportContent && parsed.acceptance) {
    const sections = parsed.acceptance.must_have_sections ?? [];
    for (const sec of sections) {
      if (!reportContent.includes(`# ${sec}`) && !reportContent.includes(`## ${sec}`)) {
        reasons.push(`missing_sections: ${sec}`);
      }
    }
    const fields = parsed.acceptance.must_include_fields ?? [];
    for (const f of fields) {
      if (!reportContent.includes(f)) {
        reasons.push(`missing_fields: ${f}`);
      }
    }
  }

  return reasons;
}

function hashContent(s: string): string {
  return createHash("sha256").update(s).digest("hex").slice(0, 16);
}

function dedupKey(record: FailureRecord): string {
  if (record.source_message_id) {
    return record.source_message_id;
  }
  return hashContent(record.user_content);
}

function existingKeys(): Set<string> {
  if (!existsSync(FAILURES_PATH)) {
    return new Set();
  }
  const raw = readFileSync(FAILURES_PATH, "utf8");
  const lines = raw.split("\n").filter((l) => l.trim());
  const keys = new Set<string>();
  for (const line of lines) {
    try {
      const r = JSON.parse(line) as FailureRecord;
      keys.add(dedupKey(r));
    } catch {
      /* skip malformed */
    }
  }
  return keys;
}

function appendFailure(record: FailureRecord): void {
  const key = dedupKey(record);
  const keys = existingKeys();
  if (keys.has(key)) {
    return;
  }
  if (!existsSync(GOLDEN_DIR)) {
    mkdirSync(GOLDEN_DIR, { recursive: true });
  }
  const line = JSON.stringify(record) + "\n";
  appendFileSync(FAILURES_PATH, line);
}

const BUILTIN_FAILURE_SAMPLES: EvalSample[] = [
  {
    user_content: "/bind make plan but do not mention constraints or acceptance",
    task_id: "acceptance-1",
    message_id: "acc-1",
    ts: Date.now(),
  },
  {
    user_content: "/bind !!! ??? (no structure)",
    task_id: "acceptance-2",
    message_id: "acc-2",
    ts: Date.now(),
  },
];

function main() {
  const samplesPath = process.argv[2] ?? join(GOLDEN_DIR, "samples.jsonl");
  let samples = loadSamples(samplesPath);

  const useBuiltin = process.argv.includes("--test") || samples.length === 0;
  if (useBuiltin && samples.length === 0) {
    samples = BUILTIN_FAILURE_SAMPLES;
    console.log("eval: using built-in failure samples (--test or empty samples)");
  }

  if (samples.length === 0) {
    console.log("eval: no samples found at", samplesPath);
    process.exit(0);
  }

  let reportContent: string | undefined;
  if (existsSync(REPORT_PATH)) {
    reportContent = readFileSync(REPORT_PATH, "utf8");
  }

  const results: EvalResult[] = [];
  let failureCount = 0;

  for (let i = 0; i < samples.length; i++) {
    const sample = samples[i];
    const parsed = parseConversation(sample.user_content);
    const failureReasons = computeFailureReasons(
      parsed,
      sample.report_path
        ? existsSync(sample.report_path)
          ? readFileSync(sample.report_path, "utf8")
          : undefined
        : reportContent,
    );

    const isFailure = failureReasons.length > 0;
    if (isFailure) {
      failureCount++;
    }

    results.push({
      sample_index: i,
      message_id: sample.message_id,
      success: !isFailure,
      failure_reasons: failureReasons.length > 0 ? failureReasons : undefined,
      parsed,
    });

    if (isFailure) {
      const record: FailureRecord = {
        recorded_at_utc: new Date().toISOString(),
        task_id: sample.task_id ?? `task-${i}`,
        source_message_id: sample.message_id ?? hashContent(sample.user_content),
        source_ts: sample.ts ?? Date.now(),
        user_content: sample.user_content,
        intent_type: parsed.intent_type,
        constraints: parsed.constraints,
        acceptance: parsed.acceptance,
        failure_reasons: failureReasons,
      };
      appendFailure(record);
    }
  }

  const report: EvalReport = {
    run_at: new Date().toISOString(),
    total: samples.length,
    passed: samples.length - failureCount,
    failed: failureCount,
    failure_count: failureCount,
    results,
  };

  const outReportPath = join(OUT_DIR, "eval_report.json");
  if (!existsSync(OUT_DIR)) {
    mkdirSync(OUT_DIR, { recursive: true });
  }
  writeFileSync(outReportPath, JSON.stringify(report, null, 2));

  console.log(`eval: ${samples.length} samples, ${failureCount} failures`);
  console.log(`eval: report written to ${outReportPath}`);
}

main();
