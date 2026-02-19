#!/usr/bin/env node
/**
 * 最近一次运行 — 输出最后 run_id、status、result.md 路径、错误摘要
 * 用法: pnpm radar:last -- --task radar_daily
 */

import { readFileSync } from "node:fs";
import { join } from "node:path";
import { findLatestRunDir } from "../src/lib/runAudit.js";

const DEFAULT_TASK = "radar_daily";

function parseArgs(): string {
  const args = process.argv.slice(2);
  for (const a of args) {
    if (a.startsWith("--task=")) {
      return a.slice(7);
    }
    if (a === "--task" && args[args.indexOf(a) + 1]) {
      return args[args.indexOf(a) + 1];
    }
  }
  return DEFAULT_TASK;
}

function main(): void {
  const task = parseArgs();
  const cwd = process.cwd();
  const runDir = findLatestRunDir(task, cwd);

  if (!runDir) {
    console.log(`radar_last: no runs found for task=${task}`);
    console.log(`  Check: ls runs/${task}/`);
    process.exit(1);
  }

  const runJsonPath = join(runDir, "run.json");
  const resultMdPath = join(runDir, "result.md");

  let runJson: { run_id?: string; status?: string; error_summary?: string };
  try {
    runJson = JSON.parse(readFileSync(runJsonPath, "utf-8")) as typeof runJson;
  } catch {
    console.error(`radar_last: cannot read ${runJsonPath}`);
    process.exit(1);
  }

  console.log(`run_id=${runJson.run_id ?? "?"}`);
  console.log(`status=${runJson.status ?? "?"}`);
  console.log(`result_md_path=${resultMdPath}`);
  if (runJson.error_summary) {
    console.log(`error_summary=${runJson.error_summary}`);
  }
}

main();
