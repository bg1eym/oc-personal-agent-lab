/**
 * Radar prod_layout evidence — per-run directory.
 *
 * The TypeScript pipeline writes send-side evidence:
 *   out/evidence/prod_layout/<run_id>/send_response_raw.json
 *   out/evidence/prod_layout/<run_id>/sent_text.txt
 *   out/evidence/prod_layout/<run_id>/send_evidence.json
 *
 * The acceptance script adds readback-side evidence to the same directory.
 */

import { createHash } from "node:crypto";
import { mkdirSync, writeFileSync } from "node:fs";
import { join } from "node:path";

function sha256(s: string): string {
  return createHash("sha256").update(s, "utf-8").digest("hex");
}

export type SendEvidence = {
  run_id: string;
  evidence_dir: string;
  send_response_raw_path: string;
  sent_text_full_path: string;
  message_id: number;
  send_sha256: string;
};

export function writeSendEvidence(
  runId: string,
  sentText: string,
  sendResponseRaw: unknown,
  messageId: number,
): SendEvidence {
  const dir = join(process.cwd(), "out", "evidence", "prod_layout", runId);
  mkdirSync(dir, { recursive: true });

  const sendRawPath = join(dir, "send_response_raw.json");
  writeFileSync(sendRawPath, JSON.stringify(sendResponseRaw, null, 2), "utf-8");

  const sentPath = join(dir, "sent_text.txt");
  writeFileSync(sentPath, sentText, "utf-8");

  const evidence: SendEvidence = {
    run_id: runId,
    evidence_dir: dir,
    send_response_raw_path: sendRawPath,
    sent_text_full_path: sentPath,
    message_id: messageId,
    send_sha256: sha256(sentText),
  };

  const jsonPath = join(dir, "send_evidence.json");
  writeFileSync(jsonPath, JSON.stringify(evidence, null, 2), "utf-8");
  return evidence;
}
