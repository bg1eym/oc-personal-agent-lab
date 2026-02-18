/**
 * Radar evidence ledger. Writes to out/evidence/radar/<run_id>.json.
 * Schema: fingerprint, counts, final_output (text_full_path, text_preview, byte_scan_metrics), ai_filter_report, provenance.
 */

import { execSync } from "node:child_process";
import { createHash } from "node:crypto";
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { resolve } from "node:path";

export function sha256(s: string): string {
  return createHash("sha256").update(s, "utf-8").digest("hex");
}

export type RadarEvidenceStats = {
  original_item_count: number;
  deduped_count: number;
  dropped_count: number;
  non_ai_filtered_count: number;
  drop_reasons?: Record<string, number>;
};

export type AiFilterExample = { title: string; source: string; reason?: string; score?: number };

export type RadarEvidence = {
  fingerprint: {
    repo_path: string;
    pkg_name: string;
    git_sha: string;
    entry: string;
    node: string;
    pnpm: string;
    cwd: string;
  };
  run_id: string;
  timestamp: string;
  counts: {
    original_item_count: number;
    deduped_count: number;
    dropped_count: number;
    non_ai_filtered_count: number;
  };
  final_output: {
    text_full_path: string;
    text_preview_first_500: string;
    byte_scan_metrics: {
      forbidden_token_counts: Record<string, number>;
      max_consecutive_blank_lines: number;
    };
  };
  ai_filter_report?: {
    dropped_examples: AiFilterExample[];
    allow_examples: AiFilterExample[];
  };
  acceptance?: { gates_run: string[]; gates_failed: string[] };
  provenance?: {
    pipeline_output_sha256: string;
    render_input_sha256: string;
    rendered_text_sha256: string;
  };
};

export function genRunId(): string {
  return `${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 8)}`;
}

function countForbidden(text: string): Record<string, number> {
  const tokens = ["<", ">", "&lt;", "&gt;", "&amp;"];
  const out: Record<string, number> = {};
  for (const t of tokens) {
    let n = 0;
    let i = 0;
    while ((i = text.indexOf(t, i)) >= 0) {
      n++;
      i += t.length;
    }
    if (n > 0) {
      out[t] = n;
    }
  }
  return out;
}

/** Max consecutive blank lines (\\n\\n = 1 blank, \\n\\n\\n = 2 blanks). Must be <= 1 for pass. */
function maxConsecutiveBlankLines(text: string): number {
  let max = 0;
  let cur = 0;
  for (const c of text) {
    if (c === "\n") {
      cur++;
    } else {
      if (cur >= 2) {
        const blanks = cur - 1;
        if (blanks > max) {
          max = blanks;
        }
      }
      cur = 0;
    }
  }
  if (cur >= 2) {
    const blanks = cur - 1;
    if (blanks > max) {
      max = blanks;
    }
  }
  return max;
}

function getFingerprint(): RadarEvidence["fingerprint"] {
  const cwd = process.cwd();
  let pkg = "unknown@0.0.0";
  let git = "?";
  let pnpm = "?";
  try {
    const p = JSON.parse(readFileSync(resolve(cwd, "package.json"), "utf-8")) as {
      name?: string;
      version?: string;
    };
    pkg = `${p.name ?? "unknown"}@${p.version ?? "0.0.0"}`;
  } catch {
    /* ignore */
  }
  try {
    git = execSync("git rev-parse --short HEAD", { encoding: "utf-8", cwd }).trim();
  } catch {
    /* ignore */
  }
  try {
    pnpm = execSync("pnpm -v", { encoding: "utf-8" }).trim() || "?";
  } catch {
    /* ignore */
  }
  return {
    repo_path: cwd,
    pkg_name: pkg,
    git_sha: git,
    entry: "runtime/radar/run_radar.ts",
    node: process.version,
    pnpm,
    cwd,
  };
}

export type ProvenanceInput = {
  pipeline_output_sha256: string;
  render_input_sha256: string;
  rendered_text_sha256: string;
};

export function writeRadarEvidence(
  plainText: string,
  stats?: Partial<RadarEvidenceStats>,
  runId?: string,
  aiFilterReport?: { dropped_examples: AiFilterExample[]; allow_examples: AiFilterExample[] },
  provenance?: ProvenanceInput,
): string {
  const rid = runId ?? genRunId();
  const cwd = process.cwd();

  const radarDir = resolve(cwd, "out", "radar");
  const evidenceDir = resolve(cwd, "out", "evidence", "radar");
  mkdirSync(radarDir, { recursive: true });
  mkdirSync(evidenceDir, { recursive: true });

  const textPath = resolve(radarDir, `final_${rid}.txt`);
  writeFileSync(textPath, plainText, "utf-8");

  const forbidden = countForbidden(plainText);
  const maxBlank = maxConsecutiveBlankLines(plainText);

  const s = stats ?? {};
  const evidence: RadarEvidence = {
    fingerprint: getFingerprint(),
    run_id: rid,
    timestamp: new Date().toISOString(),
    counts: {
      original_item_count: s.original_item_count ?? 0,
      deduped_count: s.deduped_count ?? 0,
      dropped_count: s.dropped_count ?? 0,
      non_ai_filtered_count: s.non_ai_filtered_count ?? 0,
    },
    final_output: {
      text_full_path: textPath,
      text_preview_first_500: plainText.slice(0, 500),
      byte_scan_metrics: {
        forbidden_token_counts: forbidden,
        max_consecutive_blank_lines: maxBlank,
      },
    },
    ai_filter_report: aiFilterReport,
    provenance: provenance ?? {
      pipeline_output_sha256: sha256(plainText),
      render_input_sha256: sha256(plainText),
      rendered_text_sha256: sha256(plainText),
    },
  };

  const path = resolve(evidenceDir, `${rid}.json`);
  writeFileSync(path, JSON.stringify(evidence, null, 2), "utf-8");
  return rid;
}

export type RenderManifest = {
  pipeline_run_id: string;
  render_input_path: string;
  render_input_sha256: string;
  render_output_path: string;
  render_output_sha256: string;
  render_version: {
    git_sha: string;
    entry: string;
  };
  timestamp: string;
};

/** Write render_manifest.json proving the render step happened with traceable hashes. */
export function writeRenderManifest(
  runId: string,
  renderInputPath: string,
  renderInputSha256: string,
  renderOutputPath: string,
  renderOutputSha256: string,
): void {
  const cwd = process.cwd();
  const manifestDir = resolve(cwd, "out", "evidence", "radar", runId);
  mkdirSync(manifestDir, { recursive: true });

  let gitSha = "?";
  try {
    gitSha = execSync("git rev-parse --short HEAD", { encoding: "utf-8", cwd }).trim();
  } catch {
    /* ignore */
  }

  const manifest: RenderManifest = {
    pipeline_run_id: runId,
    render_input_path: renderInputPath,
    render_input_sha256: renderInputSha256,
    render_output_path: renderOutputPath,
    render_output_sha256: renderOutputSha256,
    render_version: {
      git_sha: gitSha,
      entry: "runtime/radar/run_radar.ts",
    },
    timestamp: new Date().toISOString(),
  };

  writeFileSync(
    resolve(manifestDir, "render_manifest.json"),
    JSON.stringify(manifest, null, 2),
    "utf-8",
  );
}
