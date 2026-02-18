/**
 * APF v2 Cross-Agent Provenance Hash Chain — unforgeable.
 * Chain: fetch_sha -> filter_sha -> render_sha -> send_sha -> readback_sha
 */

import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";

export function sha256Text(s: string): string {
  return createHash("sha256").update(s, "utf-8").digest("hex");
}

export function sha256File(path: string): string {
  const content = readFileSync(path, "utf-8");
  return sha256Text(content);
}

export type ProvenanceChain = {
  fetch_sha?: string;
  filter_sha?: string;
  render_sha?: string;
  send_sha?: string;
  readback_sha?: string;
  paths?: {
    sources_raw?: string;
    filtered_items?: string;
    rendered_text?: string;
    sent_text?: string;
    readback_text?: string;
  };
};
