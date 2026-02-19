/**
 * Task Execution Audit Framework — 可观测、可复现、可自愈
 * 每次 scheduled run 生成 run artifact 目录，禁止沉默退出。
 */

import { createHash } from "node:crypto";
import {
  createWriteStream,
  existsSync,
  mkdirSync,
  readdirSync,
  renameSync,
  statSync,
  writeFileSync,
} from "node:fs";
import { join, resolve } from "node:path";

const RUNS_ROOT = "runs";

export type RunStepStatus = "success" | "failed" | "timeout";

export type RunStep = {
  name: string;
  status: RunStepStatus;
  start_ts: string;
  end_ts: string;
  duration_ms: number;
  error?: string;
  attempt?: number;
};

export type RunJson = {
  task_id: string;
  run_id: string;
  start_ts: string;
  end_ts: string;
  duration_ms: number;
  status: "success" | "failed";
  steps: RunStep[];
  exit_code: number;
  error_summary: string;
  outputs: {
    result_md_path: string;
    other_artifacts?: string[];
  };
};

export type AuditRunContext = {
  taskId: string;
  runId: string;
  runDir: string;
  startTs: string;
  runJson: RunJson;
  stdoutPath: string;
  stderrPath: string;
  resultMdPath: string;
  stdoutStream: ReturnType<typeof createWriteStream>;
  stderrStream: ReturnType<typeof createWriteStream>;
};

/** Generate short run_id (timestamp hash + random suffix). */
export function genRunId(): string {
  const ts = Date.now().toString(36);
  const rand = createHash("sha256")
    .update(`${Date.now()}-${Math.random()}`)
    .digest("hex")
    .slice(0, 8);
  return `${ts}-${rand}`;
}

/** Format YYYY-MM-DD_HHMM for run directory. */
function formatRunDirName(): string {
  const d = new Date();
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, "0");
  const day = String(d.getDate()).padStart(2, "0");
  const h = String(d.getHours()).padStart(2, "0");
  const min = String(d.getMinutes()).padStart(2, "0");
  return `${y}-${m}-${day}_${h}${min}`;
}

/** Atomic write: write to tmp then rename. */
function atomicWrite(path: string, content: string): void {
  const tmp = `${path}.tmp.${process.pid}`;
  writeFileSync(tmp, content, "utf-8");
  renameSync(tmp, path);
}

/**
 * Create run directory: runs/<task_id>/<YYYY-MM-DD_HHMM>/
 * Returns context with streams for stdout/stderr tee.
 */
export function createRunDir(taskId: string, cwd?: string): AuditRunContext {
  const root = cwd ?? process.cwd();
  const runId = genRunId();
  const dirName = formatRunDirName();
  const runDir = resolve(root, RUNS_ROOT, taskId, dirName);
  mkdirSync(runDir, { recursive: true });

  const stdoutPath = join(runDir, "stdout.log");
  const stderrPath = join(runDir, "stderr.log");
  const resultMdPath = join(runDir, "result.md");

  const startTs = new Date().toISOString();
  const runJson: RunJson = {
    task_id: taskId,
    run_id: runId,
    start_ts: startTs,
    end_ts: "",
    duration_ms: 0,
    status: "success",
    steps: [],
    exit_code: 0,
    error_summary: "",
    outputs: { result_md_path: resultMdPath },
  };

  const stdoutStream = createWriteStream(stdoutPath, { flags: "a" });
  const stderrStream = createWriteStream(stderrPath, { flags: "a" });

  // Write RUN START immediately (trigger visibility) — sync write so it's visible before spawn
  const runStart = `[${startTs}] RUN START task_id=${taskId} run_id=${runId}\n`;
  writeFileSync(stdoutPath, runStart, "utf-8");
  writeRunJson(runDir, runJson);

  return {
    taskId,
    runId,
    runDir,
    startTs,
    runJson,
    stdoutPath,
    stderrPath,
    resultMdPath,
    stdoutStream,
    stderrStream,
  };
}

/** Write run.json (atomic). */
export function writeRunJson(runDir: string, runJson: RunJson): void {
  const path = join(runDir, "run.json");
  atomicWrite(path, JSON.stringify(runJson, null, 2));
}

/** Append a step to run.json. */
export function appendStep(ctx: AuditRunContext, step: RunStep): void {
  ctx.runJson.steps.push(step);
  writeRunJson(ctx.runDir, ctx.runJson);
}

/**
 * Run a step with timeout. On timeout or error, marks step as failed and throws.
 */
export async function runStep<T>(
  ctx: AuditRunContext,
  name: string,
  fn: () => Promise<T>,
  timeoutMs: number,
  attempt = 1,
): Promise<T> {
  const startTs = new Date().toISOString();
  const startMs = Date.now();

  const timeoutPromise = new Promise<never>((_, reject) => {
    const t = setTimeout(() => {
      clearTimeout(t);
      reject(new Error(`step '${name}' timed out after ${timeoutMs}ms`));
    }, timeoutMs);
  });

  try {
    const result = await Promise.race([fn(), timeoutPromise]);
    const endTs = new Date().toISOString();
    const durationMs = Date.now() - startMs;
    appendStep(ctx, {
      name,
      status: "success",
      start_ts: startTs,
      end_ts: endTs,
      duration_ms: durationMs,
      attempt,
    });
    return result;
  } catch (err) {
    const endTs = new Date().toISOString();
    const durationMs = Date.now() - startMs;
    const errorMsg = err instanceof Error ? err.message : String(err);
    const isTimeout = errorMsg.includes("timed out");
    appendStep(ctx, {
      name,
      status: isTimeout ? "timeout" : "failed",
      start_ts: startTs,
      end_ts: endTs,
      duration_ms: durationMs,
      error: errorMsg,
      attempt,
    });
    throw err;
  }
}

/**
 * Finalize run: set end_ts, duration_ms, status, exit_code, error_summary.
 */
export function finalize(
  ctx: AuditRunContext,
  status: "success" | "failed",
  exitCode: number,
  errorSummary: string,
): void {
  const endTs = new Date().toISOString();
  const startMs = new Date(ctx.startTs).getTime();
  ctx.runJson.end_ts = endTs;
  ctx.runJson.duration_ms = Date.now() - startMs;
  ctx.runJson.status = status;
  ctx.runJson.exit_code = exitCode;
  ctx.runJson.error_summary = errorSummary;
  writeRunJson(ctx.runDir, ctx.runJson);
}

/**
 * Write result.md. Success = report body; failure = failure description + suggestions.
 */
export function writeResultMd(ctx: AuditRunContext, content: string): void {
  atomicWrite(ctx.resultMdPath, content);
  if (!ctx.runJson.outputs.other_artifacts) {
    ctx.runJson.outputs.other_artifacts = [];
  }
  if (!ctx.runJson.outputs.other_artifacts.includes(ctx.resultMdPath)) {
    ctx.runJson.outputs.other_artifacts.push(ctx.resultMdPath);
  }
}

/** Generate failure result.md template. */
export function failureResultMdTemplate(
  failedStep: string,
  errorSummary: string,
  steps: RunStep[],
): string {
  const failedSteps = steps.filter((s) => s.status !== "success");
  let suggest = "";
  if (failedStep.includes("fetch") || failedStep.includes("抓取")) {
    suggest = "- 检查网络连接、代理设置\n- 检查目标站点是否可访问";
  } else if (failedStep.includes("LLM") || failedStep.includes("llm")) {
    suggest = "- 检查 LLM API key 与配额\n- 检查模型可用性";
  } else if (failedStep.includes("write") || failedStep.includes("写入")) {
    suggest = "- 检查磁盘空间与目录权限\n- 检查 Notes/Reminders 账号权限";
  } else {
    suggest = "- 查看 stdout.log / stderr.log 获取详细错误\n- 检查环境变量与依赖";
  }
  return `# Radar Run 失败报告

## 失败点
\`${failedStep}\`

## 错误摘要
\`\`\`
${errorSummary}
\`\`\`

## 步骤记录
| 步骤 | 状态 | 耗时(ms) | 错误 |
|------|------|----------|------|
${failedSteps.map((s) => `| ${s.name} | ${s.status} | ${s.duration_ms} | ${s.error ?? "-"} |`).join("\n")}

## 建议排查下一步
${suggest}
`;
}

/** Close stdout/stderr streams. */
export function closeStreams(ctx: AuditRunContext): void {
  ctx.stdoutStream.end();
  ctx.stderrStream.end();
}

/** Find latest run directory for task. */
export function findLatestRunDir(taskId: string, cwd?: string): string | null {
  const root = cwd ?? process.cwd();
  const taskDir = resolve(root, RUNS_ROOT, taskId);
  if (!existsSync(taskDir)) {
    return null;
  }
  const dirs = readdirSync(taskDir).filter((d: string) => {
    const p = join(taskDir, d);
    return statSync(p).isDirectory();
  });
  if (dirs.length === 0) {
    return null;
  }
  const sorted = dirs.toSorted().toReversed();
  return join(taskDir, sorted[0]);
}
