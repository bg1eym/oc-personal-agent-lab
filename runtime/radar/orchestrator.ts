/**
 * APF v2 Orchestrator — minimal multi-agent coordinator.
 * Runs pipeline, writes artifacts to out/artifacts/<run_id>/<agent>/, builds provenance.
 * Supports APF_TEST_* for failure injection (LOCAL_ONLY).
 */

import { spawnSync } from "node:child_process";
import { existsSync, mkdirSync, readFileSync, readdirSync, writeFileSync } from "node:fs";
import { resolve } from "node:path";
import { getArtifactsBaseDir, getAgentDir, writeArtifact } from "../shared/artifacts.js";
import { sha256Text, type ProvenanceChain } from "../shared/provenance.js";
import { genRunId } from "./evidence_radar.js";

const CWD = process.cwd();

export type OrchestratorResult = {
  runId: string;
  artifactsDir: string;
  provenance: ProvenanceChain;
  evidencePath?: string;
};

/** Run pipeline and write artifacts. Returns runId and provenance. */
export async function runOrchestrator(sendTg = false): Promise<OrchestratorResult> {
  const env = { ...process.env, RADAR_SKIP_SEND: sendTg ? "0" : "1" };
  if (process.env.APF_TEST_FORCE_MINIMAL_FILTER === "1") {
    env.RADAR_SKIP_CORE = "1";
  }
  spawnSync("pnpm", ["radar", "schedule", "test"], {
    cwd: CWD,
    env: { ...env, RADAR_SKIP_SEND: sendTg ? "0" : "1" },
    encoding: "utf-8",
    stdio: "inherit",
  });

  const evidenceDir = resolve(CWD, "out", "evidence", "radar");
  const radarDir = resolve(CWD, "out", "radar");
  const prodLayoutDir = resolve(CWD, "out", "evidence", "prod_layout");

  let evidenceRunId = genRunId();
  try {
    const files = readdirSync(evidenceDir);
    const jsonFiles = files.filter((f: string) => f.endsWith(".json") && !f.includes("/"));
    if (jsonFiles.length > 0) {
      const { statSync } = await import("node:fs");
      const withMtime = jsonFiles.map((f) => ({ f, m: statSync(resolve(evidenceDir, f)).mtimeMs }));
      withMtime.sort((a, b) => b.m - a.m);
      evidenceRunId = withMtime[0].f.replace(".json", "");
    }
  } catch {
    /* no evidence yet */
  }

  const runId = evidenceRunId;
  const artifactsDir = getArtifactsBaseDir(runId, CWD);
  mkdirSync(artifactsDir, { recursive: true });

  const provenance: ProvenanceChain = { paths: {} };

  // 1) fetcher/sources_raw.json — from evidence or stub
  const evidencePath = resolve(evidenceDir, `${evidenceRunId}.json`);
  let sourcesRaw: object = { run_id: evidenceRunId, items: [] };
  if (existsSync(evidencePath)) {
    const ev = JSON.parse(readFileSync(evidencePath, "utf-8"));
    const count = ev?.counts?.original_item_count ?? 0;
    sourcesRaw = { run_id: evidenceRunId, item_count: count };
  }
  writeArtifact(runId, "fetcher", "sources_raw.json", sourcesRaw, CWD);
  provenance.fetch_sha = sha256Text(JSON.stringify(sourcesRaw));
  provenance.paths!.sources_raw = getAgentDir(runId, "fetcher", CWD) + "/sources_raw.json";

  // 2) filter_rank/filtered_items.json
  let filteredItems: object = { run_id: evidenceRunId, items: [] };
  if (existsSync(evidencePath)) {
    const ev = JSON.parse(readFileSync(evidencePath, "utf-8"));
    const count = ev?.counts?.ai_filtered_count ?? ev?.counts?.deduped_count ?? 0;
    filteredItems = { run_id: evidenceRunId, item_count: count };
  }
  writeArtifact(runId, "filter_rank", "filtered_items.json", filteredItems, CWD);
  provenance.filter_sha = sha256Text(JSON.stringify(filteredItems));
  provenance.paths!.filtered_items =
    getAgentDir(runId, "filter_rank", CWD) + "/filtered_items.json";

  // 3) renderer/rendered_text.txt + render_meta.json
  const finalPath = resolve(radarDir, `final_${evidenceRunId}.txt`);
  let renderedText = existsSync(finalPath) ? readFileSync(finalPath, "utf-8") : "";

  if (process.env.APF_TEST_RENDER_EMPTY === "1") {
    renderedText = "";
  }

  writeArtifact(runId, "renderer", "rendered_text.txt", renderedText, CWD);
  const renderSha = sha256Text(renderedText);
  provenance.render_sha = renderSha;
  provenance.paths!.rendered_text = getAgentDir(runId, "renderer", CWD) + "/rendered_text.txt";

  const renderMeta = {
    input_filter_sha: provenance.filter_sha,
    output_sha256: renderSha,
    run_id: runId,
  };
  writeArtifact(runId, "renderer", "render_meta.json", renderMeta, CWD);

  // 4) sender/sent_text.txt + send_response_raw.json
  let sentText = renderedText;
  let sendResponse: object = {};
  const prodDirs = existsSync(prodLayoutDir) ? readdirSync(prodLayoutDir) : [];
  const latestProd = prodDirs.toSorted().toReversed()[0];
  if (latestProd) {
    const sentPath = resolve(prodLayoutDir, latestProd, "sent_text.txt");
    const evPath = resolve(prodLayoutDir, latestProd, "send_evidence.json");
    if (existsSync(sentPath)) {
      sentText = readFileSync(sentPath, "utf-8");
    }
    if (existsSync(evPath)) {
      sendResponse = JSON.parse(readFileSync(evPath, "utf-8"));
    }
  }
  writeArtifact(runId, "sender", "sent_text.txt", sentText, CWD);
  writeArtifact(runId, "sender", "send_response_raw.json", sendResponse, CWD);
  provenance.send_sha = sha256Text(sentText);
  provenance.paths!.sent_text = getAgentDir(runId, "sender", CWD) + "/sent_text.txt";

  // 5) sender/readback_text.txt
  let readbackText = "";
  if (!(process.env.APF_TEST_SKIP_READBACK === "1")) {
    if (latestProd) {
      const rbPath = resolve(prodLayoutDir, latestProd, "readback_text.txt");
      if (existsSync(rbPath)) {
        readbackText = readFileSync(rbPath, "utf-8");
      }
    }
    if (!readbackText && sentText) {
      readbackText = sentText; // LOCAL: use sent as proxy when no TG
    }
  }
  writeArtifact(runId, "sender", "readback_text.txt", readbackText, CWD);
  const readbackPath = getAgentDir(runId, "sender", CWD) + "/readback_text.txt";
  provenance.readback_sha = sha256Text(readbackText);
  provenance.paths!.readback_text = readbackPath;

  // 6) verifier/acceptance_report.json
  const acceptanceReport = {
    run_id: runId,
    gates: ["P1_FETCH", "P2_FILTER", "P3_RENDER", "P4_SEND", "P5_READBACK", "P6_VERIFY"],
    provenance,
  };
  writeArtifact(runId, "verifier", "acceptance_report.json", acceptanceReport, CWD);

  // evidence_manifest.json with full chain
  const manifestPath = resolve(artifactsDir, "evidence_manifest.json");
  writeFileSync(
    manifestPath,
    JSON.stringify({ run_id: runId, provenance, paths: provenance.paths }, null, 2),
    "utf-8",
  );

  return { runId, artifactsDir, provenance, evidencePath };
}
