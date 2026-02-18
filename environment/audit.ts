/**
 * Audit writer for Radar acceptance runs.
 * Writes structured audit files to out/audit/<run_id>/.
 *
 * Every acceptance run MUST produce:
 *   - acceptance.log  (full stdout/stderr tee — handled by shell)
 *   - commands.log    (each executed command with cwd + exit)
 *   - decisions.jsonl (one JSON per gate, in order)
 *   - summary.json    (final verdict + pointers)
 */

import { appendFileSync, mkdirSync, writeFileSync } from "node:fs";
import { join, resolve } from "node:path";

export type AuditDecision = {
  gate: string;
  result: "PASS" | "FAIL" | "BLOCKED" | "SKIP";
  timestamp: string;
  details: string;
  evidence_refs?: string[];
};

export type AuditSummary = {
  run_id: string;
  verdict: "PASS" | "FAIL" | "BLOCKED";
  exit_code: number;
  timestamp: string;
  gates_run: string[];
  gates_failed: string[];
  evidence_dir?: string;
  pipeline_run_id?: string;
  hard_rules_version: string;
  audit_dir: string;
};

export type AuditCommand = {
  command: string;
  cwd: string;
  exit_code: number;
  timestamp: string;
};

function auditDir(repoRoot: string, runId: string): string {
  return resolve(repoRoot, "out", "audit", runId);
}

export function initAudit(repoRoot: string, runId: string): string {
  const dir = auditDir(repoRoot, runId);
  mkdirSync(dir, { recursive: true });
  return dir;
}

export function writeCommand(repoRoot: string, runId: string, cmd: AuditCommand): void {
  const dir = auditDir(repoRoot, runId);
  mkdirSync(dir, { recursive: true });
  const line = `[${cmd.timestamp}] cwd=${cmd.cwd} exit=${cmd.exit_code} ${cmd.command}\n`;
  appendFileSync(join(dir, "commands.log"), line, "utf-8");
}

export function writeDecision(repoRoot: string, runId: string, decision: AuditDecision): void {
  const dir = auditDir(repoRoot, runId);
  mkdirSync(dir, { recursive: true });
  appendFileSync(join(dir, "decisions.jsonl"), JSON.stringify(decision) + "\n", "utf-8");
}

export function writeSummary(repoRoot: string, runId: string, summary: AuditSummary): void {
  const dir = auditDir(repoRoot, runId);
  mkdirSync(dir, { recursive: true });
  writeFileSync(join(dir, "summary.json"), JSON.stringify(summary, null, 2) + "\n", "utf-8");
}

// CLI entry: `bun environment/audit.ts <subcmd> <run_id> <json_args>`
if (process.argv[1]?.endsWith("audit.ts") || process.argv[1]?.endsWith("audit.js")) {
  const [, , subcmd, runId, jsonArg] = process.argv;
  const repoRoot = resolve(import.meta.dirname ?? process.cwd(), "..");

  if (!subcmd || !runId) {
    console.error("Usage: audit.ts <init|command|decision|summary> <run_id> [json]");
    process.exit(1);
  }

  const data = jsonArg ? (JSON.parse(jsonArg) as Record<string, unknown>) : {};

  switch (subcmd) {
    case "init":
      initAudit(repoRoot, runId);
      break;
    case "command":
      writeCommand(repoRoot, runId, data as unknown as AuditCommand);
      break;
    case "decision":
      writeDecision(repoRoot, runId, data as unknown as AuditDecision);
      break;
    case "summary":
      writeSummary(repoRoot, runId, data as unknown as AuditSummary);
      break;
    default:
      console.error(`Unknown subcommand: ${subcmd}`);
      process.exit(1);
  }
}
