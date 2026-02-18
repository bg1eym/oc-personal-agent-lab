/**
 * Radar prod evidence: writes Telegram API result.text to out/evidence/prod/<run_id>.json.
 * Only called after real Telegram API send. evidence_provenance is always "telegram_api".
 */

import { execSync } from "node:child_process";
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";

const DENYLIST_RE =
  /Gaza|Hostage|Palestinian|Israel|北加沙|人质|巴勒斯坦|房地产|real-estate|property developer|hostage|palestinians|以色列|巴勒斯坦|房地产危机|Palestine/i;

function computeMetrics(text: string): {
  max_consecutive_blank_lines: number;
  url_count_per_item: number[];
  has_untitled_count: number;
  denylist_hit_terms: string[];
} {
  const lines = text.split("\n");
  let maxBlank = 0;
  let cur = 0;
  for (const line of lines) {
    if (line.trim() === "") {
      cur++;
    } else {
      if (cur >= 2) {
        maxBlank = Math.max(maxBlank, cur - 1);
      }
      cur = 0;
    }
  }
  if (cur >= 2) {
    maxBlank = Math.max(maxBlank, cur - 1);
  }

  const urlCounts: number[] = [];
  const blocks = text.split(/(?:Mainstream Media|Official Blogs|X KOL|Hacker News|Reddit)[（(]/);
  for (const blk of blocks.slice(1)) {
    const urls = blk.match(/https?:\/\/[^\s)]+/g) || [];
    urlCounts.push(urls.length);
  }

  const hasUntitled = (text.match(/\(无标题\)|\(no title\)/gi) || []).length;
  const denylistHits = text.match(DENYLIST_RE) || [];

  return {
    max_consecutive_blank_lines: maxBlank,
    url_count_per_item: urlCounts,
    has_untitled_count: hasUntitled,
    denylist_hit_terms: [...new Set(denylistHits)],
  };
}

export type ProdEvidence = {
  evidence_provenance: "telegram_api";
  fingerprint: {
    repo_path: string;
    pkg_name: string;
    git_sha: string;
    entry: string;
    node: string;
    pnpm: string;
    cwd: string;
  };
  telegram: {
    result_text_full_path: string;
    result_text_preview_first_800: string;
    message_id: string;
  };
  metrics: {
    max_consecutive_blank_lines: number;
    url_count_per_item: number[];
    has_untitled_count: number;
    denylist_hit_terms: string[];
  };
};

function getFingerprint(): ProdEvidence["fingerprint"] {
  const cwd = process.cwd();
  let pkg = "unknown@0.0.0";
  let git = "?";
  let pnpm = "?";
  try {
    const p = JSON.parse(readFileSync(join(cwd, "package.json"), "utf-8")) as {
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
    entry: "src/telegram-integration/radar_prod_evidence.ts",
    node: process.version,
    pnpm,
    cwd,
  };
}

export function writeProdEvidence(runId: string, resultText: string, messageId: string): string {
  const msgIdNum = Number.parseInt(messageId, 10);
  if (!Number.isFinite(msgIdNum) || msgIdNum <= 0) {
    throw new Error(`prod_evidence: message_id must be > 0, got ${messageId}`);
  }

  const cwd = process.cwd();
  const prodDir = join(cwd, "out", "evidence", "prod");
  mkdirSync(prodDir, { recursive: true });

  const textPath = join(prodDir, `result_${runId}.txt`);
  writeFileSync(textPath, resultText, "utf-8");

  const metrics = computeMetrics(resultText);

  const evidence: ProdEvidence = {
    evidence_provenance: "telegram_api",
    fingerprint: getFingerprint(),
    telegram: {
      result_text_full_path: textPath,
      result_text_preview_first_800: resultText.slice(0, 800),
      message_id: messageId,
    },
    metrics,
  };

  const jsonPath = join(prodDir, `${runId}.json`);
  writeFileSync(jsonPath, JSON.stringify(evidence, null, 2), "utf-8");
  return jsonPath;
}
