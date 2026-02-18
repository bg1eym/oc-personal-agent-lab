/**
 * Telegram round-trip verification. Polls getUpdates to read back sent messages
 * and verifies invariants (no raw HTML tags, controlled newlines).
 *
 * Note: Telegram Bot API does NOT return messages sent by the bot in getUpdates.
 * Read-back will typically fail. When RADAR_TG_VERIFY_PAYLOAD_FALLBACK=1, we
 * verify the sent payload (from tg_payload_preview.txt) instead when read-back
 * finds no messages. That catches regressions in our sent content.
 */

import { createHash } from "node:crypto";
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";

const TELEGRAM_API_BASE = "https://api.telegram.org/bot";

/** I1: Disallowed substrings in delivered text (raw HTML leakage). */
const RAW_TAG_PATTERNS = [
  "<b",
  "</b",
  "<i",
  "</i",
  "<a",
  "</a",
  "<br",
  "<div",
  "<p",
  "<span",
  "<strong",
];

/** I2: Reject 3+ consecutive blank lines. */
const EXCESSIVE_NEWLINES_RE = /\n(\s*\n){2,}/;

export type VerifyResult = {
  ok: boolean;
  checked: Array<{
    msg_id: number;
    len: number;
    sha256: string;
    violations: string[];
    snippet_prefix: string;
  }>;
  failures: string[];
  update_id_range?: [number, number];
};

export type TgVerifyReport = {
  ok: boolean;
  checked: VerifyResult["checked"];
  failures: VerifyResult["failures"];
  update_id_range?: VerifyResult["update_id_range"];
};

function sha256Hex(text: string): string {
  return createHash("sha256").update(text, "utf-8").digest("hex");
}

function checkInvariants(text: string): string[] {
  const violations: string[] = [];
  const lower = text.toLowerCase();
  for (const pat of RAW_TAG_PATTERNS) {
    if (lower.includes(pat.toLowerCase())) {
      violations.push(`I1_raw_tag: found "${pat}" in delivered text`);
    }
  }
  if (EXCESSIVE_NEWLINES_RE.test(text)) {
    violations.push("I2_excessive_newlines: 3+ consecutive blank lines");
  }
  return violations;
}

type TgUpdate = {
  update_id: number;
  message?: {
    message_id: number;
    chat: { id: number };
    text?: string;
  };
};

export async function verifyTelegramDelivery(params: {
  token: string;
  chat_id: string;
  msg_ids: number[];
  pollSeconds?: number;
  outDir?: string;
  /** For payload fallback: when HTML, skip I1 (raw tags) since payload legitimately has tags. */
  lastParseMode?: "HTML" | "NONE";
}): Promise<VerifyResult> {
  const { token, chat_id, msg_ids } = params;
  const pollSeconds = params.pollSeconds ?? 30;
  const outDir = params.outDir ?? join(process.cwd(), "out");
  const chatIdNum = Number.parseInt(chat_id, 10);
  const failures: string[] = [];
  const checked: VerifyResult["checked"] = [];
  let updateIdRange: [number, number] | undefined;

  if (msg_ids.length === 0) {
    failures.push("tg_verify: no msg_ids to verify");
    return { ok: false, checked, failures };
  }

  const url = `${TELEGRAM_API_BASE}${token}/getUpdates`;
  const wantedIds = new Set(msg_ids);
  const found = new Map<number, string>();
  let offset = 0;
  const deadline = Date.now() + pollSeconds * 1000;

  while (Date.now() < deadline) {
    const res = await fetch(`${url}?offset=${offset}&timeout=5`);
    if (!res.ok) {
      failures.push(`tg_verify_getUpdates_failed: status=${res.status}`);
      break;
    }
    const data = (await res.json()) as {
      ok?: boolean;
      result?: TgUpdate[];
    };
    if (!data?.ok || !Array.isArray(data.result)) {
      failures.push("tg_verify_getUpdates_failed: invalid response");
      break;
    }
    const updates = data.result;
    for (const u of updates) {
      if (u.update_id > offset) {
        offset = u.update_id;
      }
      if (!updateIdRange) {
        updateIdRange = [u.update_id, u.update_id];
      } else {
        updateIdRange[1] = Math.max(updateIdRange[1], u.update_id);
      }
      const msg = u.message;
      if (!msg || msg.chat.id !== chatIdNum || !wantedIds.has(msg.message_id)) {
        continue;
      }
      const text = msg.text ?? "";
      found.set(msg.message_id, text);
    }
    offset += 1;
    if (found.size >= wantedIds.size) {
      break;
    }
    await new Promise((r) => setTimeout(r, 500));
  }

  const allReadbackFailed = found.size === 0;
  const payloadFallback = allReadbackFailed && process.env.RADAR_TG_VERIFY_PAYLOAD_FALLBACK === "1";

  if (payloadFallback) {
    const previewPath = join(outDir, "tg_payload_preview.txt");
    try {
      const payloadText = readFileSync(previewPath, "utf-8");
      const violations =
        params.lastParseMode === "HTML"
          ? checkInvariants(payloadText).filter((v) => !v.startsWith("I1_raw_tag"))
          : checkInvariants(payloadText);
      for (const msgId of msg_ids) {
        checked.push({
          msg_id: msgId,
          len: payloadText.length,
          sha256: sha256Hex(payloadText),
          violations,
          snippet_prefix: payloadText.slice(0, 80).replace(/\n/g, " "),
        });
        if (violations.length > 0) {
          failures.push(`tg_verify_payload_violation: msg_id=${msgId} ${violations.join("; ")}`);
        }
      }
      if (violations.length === 0) {
        failures.length = 0;
        console.log("tg_verify_payload_fallback: read-back unavailable, verified sent payload");
      }
    } catch (err) {
      failures.push(`tg_verify_payload_fallback_failed: ${String(err)}`);
    }
  } else {
    for (const msgId of msg_ids) {
      const text = found.get(msgId);
      if (text === undefined) {
        failures.push(
          `tg_verify_readback_failed: msg_id=${msgId} not found in getUpdates (Telegram Bot API does not return messages sent by the bot; set RADAR_TG_VERIFY_PAYLOAD_FALLBACK=1 to verify sent payload instead)`,
        );
        checked.push({
          msg_id: msgId,
          len: 0,
          sha256: "",
          violations: ["readback_failed"],
          snippet_prefix: "",
        });
        continue;
      }
      const violations = checkInvariants(text);
      checked.push({
        msg_id: msgId,
        len: text.length,
        sha256: sha256Hex(text),
        violations,
        snippet_prefix: text.slice(0, 80).replace(/\n/g, " "),
      });
      if (violations.length > 0) {
        failures.push(`tg_verify_violation: msg_id=${msgId} ${violations.join("; ")}`);
      }
    }
  }

  const ok = failures.length === 0;
  const report: TgVerifyReport = {
    ok,
    checked,
    failures,
    update_id_range: updateIdRange,
  };

  try {
    mkdirSync(outDir, { recursive: true });
    const reportPath = join(outDir, "tg_verify_report.json");
    writeFileSync(reportPath, JSON.stringify(report, null, 2), "utf-8");
    console.log(`tg_verify_report_path=${reportPath} ok=${ok}`);
  } catch {
    /* ignore */
  }

  return { ok, checked, failures, update_id_range: updateIdRange };
}
