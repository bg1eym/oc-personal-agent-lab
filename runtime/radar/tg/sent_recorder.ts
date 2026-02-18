/**
 * Records sent TG messages for round-trip verification.
 * Writes out/tg_sent.json when RADAR_TG_VERIFY=1.
 */

import { execSync } from "node:child_process";
import { mkdirSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { findRepoRoot, loadPkg } from "../fingerprint.js";

export type TgSentRecord = {
  chat_id: string;
  msg_ids: number[];
  entries?: Array<{ message_id: number; parse_mode?: "HTML" | "NONE" }>;
  fingerprint: {
    repo?: string;
    pkg?: string;
    git?: string;
    entry?: string;
    cwd?: string;
    node?: string;
    pnpm?: string;
  };
  sent_at_iso: string;
};

type SentEntry = { message_id: number; parse_mode?: "HTML" | "NONE" };
const entries: SentEntry[] = [];
let chatId: string | null = null;

export function recordTgSent(params: {
  chat_id: string;
  message_id: number;
  parse_mode?: "HTML" | "NONE";
}): void {
  chatId = params.chat_id;
  entries.push({
    message_id: params.message_id,
    parse_mode: params.parse_mode,
  });
}

function getMsgIds(): number[] {
  return entries.map((e) => e.message_id);
}

export function getTgSentRecord(): TgSentRecord | null {
  if (!chatId || entries.length === 0) {
    return null;
  }
  const root = findRepoRoot(process.cwd()) ?? process.cwd();
  let pkg = "openclaw@?";
  let git = "?";
  let pnpm = "?";
  try {
    const p = loadPkg(root);
    pkg = `${p.name ?? "?"}@${p.version ?? "?"}`;
  } catch {
    /* ignore */
  }
  try {
    git = execSync("git rev-parse --short HEAD", { encoding: "utf-8", cwd: root }).trim();
  } catch {
    /* ignore */
  }
  try {
    pnpm = execSync("pnpm -v", { encoding: "utf-8" }).trim() || "?";
  } catch {
    /* ignore */
  }
  return {
    chat_id: chatId,
    msg_ids: getMsgIds(),
    entries: [...entries],
    fingerprint: {
      pkg,
      git,
      cwd: root,
      node: process.version,
      pnpm,
    },
    sent_at_iso: new Date().toISOString(),
  };
}

export function writeTgSentJson(outDir?: string): string | null {
  const record = getTgSentRecord();
  if (!record) {
    return null;
  }
  const dir = outDir ?? join(process.cwd(), "out");
  try {
    mkdirSync(dir, { recursive: true });
    const path = join(dir, "tg_sent.json");
    writeFileSync(path, JSON.stringify(record, null, 2), "utf-8");
    console.log(`tg_sent_written: path=${path} msg_count=${record.msg_ids.length}`);
    return path;
  } catch (err) {
    console.error(`tg_sent_write_failed: ${String(err)}`);
    return null;
  }
}

export function clearTgSent(): void {
  entries.length = 0;
  chatId = null;
}

export function getLastParseMode(): "HTML" | "NONE" | undefined {
  const last = entries[entries.length - 1];
  return last?.parse_mode;
}
