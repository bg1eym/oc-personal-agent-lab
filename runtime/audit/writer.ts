/**
 * Audit trail writer. Creates tamper-evident, machine-checkable proof of
 * WHAT was run, WHERE, and WHY it passed/failed.
 *
 * Produces per-run artifacts under out/audit/<run_id>/:
 *   commands.log   — executed commands with cwd + exit code
 *   decisions.jsonl — gate decisions (JSON lines)
 *   summary.json   — final run summary
 *   acceptance.log  — full stdout/stderr capture (written by shell wrapper)
 */

import { mkdirSync, appendFileSync, writeFileSync } from "node:fs";
import { resolve } from "node:path";

export type AuditDecision = {
  gate: string;
  status: "PASS" | "FAIL" | "BLOCKED";
  timestamp: string;
  run_id: string;
  reason?: string;
  rule_id?: string;
  forbidden_vars?: string[];
  pipeline_run_id?: string;
  evidence_radar_path?: string;
  message_id?: number;
  readback_message_id?: number;
  readback_text_path?: string;
  api_paths?: string[];
  sha?: Record<string, string>;
  mismatch_field?: string;
  evidence_manifest_path?: string;
  layout_report_path?: string;
  violations_count?: number;
  first_rule_id?: string;
};

export type AuditSummary = {
  run_id: string;
  started_at: string;
  finished_at: string;
  verdict: "PASS" | "FAIL" | "BLOCKED";
  exit_code: number;
  pipeline_run_id?: string;
  gates_run: string[];
  gates_failed: string[];
  evidence_dir?: string;
  audit_dir: string;
};

export class AuditWriter {
  readonly runId: string;
  readonly auditDir: string;
  private readonly startedAt: string;
  private readonly decisionsPath: string;
  private readonly commandsPath: string;
  private readonly summaryPath: string;

  constructor(runId: string, baseDir?: string) {
    this.runId = runId;
    this.startedAt = new Date().toISOString();
    const base = baseDir ?? resolve(process.cwd(), "out", "audit");
    this.auditDir = resolve(base, runId);
    mkdirSync(this.auditDir, { recursive: true });
    this.decisionsPath = resolve(this.auditDir, "decisions.jsonl");
    this.commandsPath = resolve(this.auditDir, "commands.log");
    this.summaryPath = resolve(this.auditDir, "summary.json");

    writeFileSync(this.decisionsPath, "", "utf-8");
    writeFileSync(this.commandsPath, "", "utf-8");
  }

  logCommand(cmd: string, cwd: string, exitCode: number): void {
    const ts = new Date().toISOString();
    const line = `[${ts}] cwd=${cwd} exit=${exitCode} cmd=${cmd}\n`;
    appendFileSync(this.commandsPath, line, "utf-8");
  }

  logDecision(decision: AuditDecision): void {
    const line = JSON.stringify(decision) + "\n";
    appendFileSync(this.decisionsPath, line, "utf-8");
  }

  writeSummary(summary: Omit<AuditSummary, "run_id" | "started_at" | "audit_dir">): void {
    const full: AuditSummary = {
      run_id: this.runId,
      started_at: this.startedAt,
      audit_dir: this.auditDir,
      ...summary,
    };
    writeFileSync(this.summaryPath, JSON.stringify(full, null, 2) + "\n", "utf-8");
  }

  /** Convenience: generate a unique run_id based on timestamp + random suffix. */
  static generateRunId(): string {
    const ts = Date.now().toString(36);
    const rand = Math.random().toString(36).slice(2, 8);
    return `${ts}-${rand}`;
  }
}
