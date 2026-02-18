/**
 * APF v2 Artifacts Protocol — cross-project reusable.
 * Directory structure: out/artifacts/<run_id>/<agent_name>/
 */

import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { join, resolve } from "node:path";

const ARTIFACTS_ROOT = "out/artifacts";

/** Get base directory for run artifacts: out/artifacts/<run_id>/ */
export function getArtifactsBaseDir(runId: string, cwd?: string): string {
  const root = cwd ?? process.cwd();
  return resolve(root, ARTIFACTS_ROOT, runId);
}

/** Get agent subdirectory: out/artifacts/<run_id>/<agent_name>/ */
export function getAgentDir(runId: string, agentName: string, cwd?: string): string {
  return join(getArtifactsBaseDir(runId, cwd), agentName);
}

/** Write artifact file. Creates parent dirs. */
export function writeArtifact(
  runId: string,
  agentName: string,
  filename: string,
  content: string | object,
  cwd?: string,
): string {
  const agentDir = getAgentDir(runId, agentName, cwd);
  mkdirSync(agentDir, { recursive: true });
  const path = join(agentDir, filename);
  const data = typeof content === "string" ? content : JSON.stringify(content, null, 2);
  writeFileSync(path, data, "utf-8");
  return path;
}

/** Read artifact file. Returns string or parsed JSON if .json. */
export function readArtifact(
  runId: string,
  agentName: string,
  filename: string,
  cwd?: string,
): string | object {
  const path = join(getAgentDir(runId, agentName, cwd), filename);
  const raw = readFileSync(path, "utf-8");
  if (filename.endsWith(".json")) {
    return JSON.parse(raw) as object;
  }
  return raw;
}
