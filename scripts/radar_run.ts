#!/usr/bin/env node
/**
 * Manual radar run — 模拟一次 scheduled run，产出完整 artifacts。
 * 用法: pnpm radar:run -- --task radar_daily
 * 可选: --fail-step=fetch 或 env MOCK_FAIL=1 模拟失败
 */

import { spawnSync } from "node:child_process";
import { appendFileSync } from "node:fs";
import { resolve } from "node:path";
import {
  closeStreams,
  createRunDir,
  failureResultMdTemplate,
  finalize,
  runStep,
  writeResultMd,
} from "../src/lib/runAudit.js";

const DEFAULT_TASK = "radar_daily";
const STEP_TIMEOUT_MS = 180_000; // 3 min for full pipeline

function parseArgs(): { task: string; failStep: string | null } {
  const args = process.argv.slice(2);
  let task = DEFAULT_TASK;
  let failStep: string | null = null;
  for (const a of args) {
    if (a.startsWith("--task=")) {
      task = a.slice(7);
    } else if (a === "--task" && args[args.indexOf(a) + 1]) {
      task = args[args.indexOf(a) + 1];
    } else if (a.startsWith("--fail-step=")) {
      failStep = a.slice(12);
    }
  }
  return { task, failStep };
}

/** Run command and tee stdout/stderr to files + console. */
function spawnWithTee(
  cmd: string,
  args: string[],
  opts: { cwd: string; env: NodeJS.ProcessEnv; stdoutPath: string; stderrPath: string },
): { status: number | null; stdout: string; stderr: string } {
  const r = spawnSync(cmd, args, {
    cwd: opts.cwd,
    env: opts.env,
    encoding: "utf-8",
    stdio: ["inherit", "pipe", "pipe"],
  });
  const stdout = r.stdout ?? "";
  const stderr = r.stderr ?? "";
  appendFileSync(opts.stdoutPath, stdout, "utf-8");
  appendFileSync(opts.stderrPath, stderr, "utf-8");
  if (stdout) {
    process.stdout.write(stdout);
  }
  if (stderr) {
    process.stderr.write(stderr);
  }
  return { status: r.status, stdout, stderr };
}

async function main(): Promise<number> {
  const { task, failStep } = parseArgs();
  const cwd = process.cwd();

  const ctx = createRunDir(task, cwd);

  let exitCode = 0;
  let errorSummary = "";
  let resultContent = "";

  try {
    // Step 1: fetch (or mock fail)
    if (failStep === "fetch" || process.env.MOCK_FAIL === "1") {
      await runStep(
        ctx,
        "fetch",
        async () => {
          throw new Error("MOCK_FAIL: simulated fetch failure");
        },
        60_000,
      );
    } else {
      await runStep(
        ctx,
        "fetch",
        async () => {
          // Radar uses oc-personal-agent-lab or fallback; we delegate to pnpm radar
          return Promise.resolve();
        },
        60_000,
      );
    }

    // Step 2: run radar schedule test (core pipeline)
    await runStep(
      ctx,
      "radar_schedule_test",
      async () => {
        const skipSend = process.env.RADAR_SEND_TG !== "1";
        const r = spawnWithTee("pnpm", ["radar", "schedule", "test"], {
          cwd,
          env: {
            ...process.env,
            RADAR_SKIP_SEND: skipSend ? "1" : "0",
            RADAR_SKIP_CORE: process.env.RADAR_SKIP_CORE ?? "1",
          },
          stdoutPath: ctx.stdoutPath,
          stderrPath: ctx.stderrPath,
        });
        if (r.status !== 0) {
          throw new Error(`pnpm radar schedule test exited ${r.status}: ${r.stderr || r.stdout}`);
        }
        return r;
      },
      STEP_TIMEOUT_MS,
    );

    // Step 3: collect result (from out/radar or evidence)
    resultContent = await runStep(
      ctx,
      "collect_result",
      async () => {
        const { readdirSync, readFileSync } = await import("node:fs");
        const { join } = await import("node:path");
        const radarOut = resolve(cwd, "out", "radar");
        const evidenceDir = resolve(cwd, "out", "evidence", "radar");
        let text = "";
        try {
          const files = readdirSync(radarOut);
          const finals = files
            .filter((f) => f.startsWith("final_") && f.endsWith(".txt"))
            .toSorted()
            .toReversed();
          if (finals.length > 0) {
            text = readFileSync(join(radarOut, finals[0]), "utf-8");
          }
        } catch {
          try {
            const jsons = readdirSync(evidenceDir)
              .filter((f) => f.endsWith(".json"))
              .toSorted()
              .toReversed();
            if (jsons.length > 0) {
              const ev = JSON.parse(readFileSync(join(evidenceDir, jsons[0]), "utf-8")) as {
                final_output?: { text_preview_first_500?: string };
              };
              text = ev?.final_output?.text_preview_first_500 ?? "";
            }
          } catch {
            text = "(no radar output collected)";
          }
        }
        return text;
      },
      30_000,
    );

    resultContent =
      resultContent || "# Radar Run 成功\n\n(无正文输出，请检查 out/radar 或 out/evidence/radar)";
    writeResultMd(ctx, resultContent);
    finalize(ctx, "success", 0, "");
  } catch (err) {
    const msg = err instanceof Error ? err.message : String(err);
    errorSummary = msg;
    exitCode = 1;
    const lastFailed = ctx.runJson.steps.filter((s) => s.status !== "success").pop();
    const failedStep = lastFailed?.name ?? "unknown";
    resultContent = failureResultMdTemplate(failedStep, errorSummary, ctx.runJson.steps);
    writeResultMd(ctx, resultContent);
    finalize(ctx, "failed", 1, errorSummary);
  } finally {
    closeStreams(ctx);
  }

  return exitCode;
}

main()
  .then((code) => process.exit(code))
  .catch((err) => {
    console.error(err);
    process.exit(1);
  });
