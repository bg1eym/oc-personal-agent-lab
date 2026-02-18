/**
 * Send a demo "bad" message to Telegram for FAIL testing.
 * CAPTURE_DEMO_BAD=no_title | double_link | non_ai
 * Writes raw response to out/evidence/telegram/raw/
 */

import { mkdirSync, writeFileSync } from "node:fs";
import { join } from "node:path";

const TELEGRAM_API = "https://api.telegram.org/bot";

const BAD_MESSAGES: Record<string, string> = {
  no_title: "📋 Radar 2026-02-18\n(无标题)\nSource: Example\nSummary: 测试\nhttps://example.com/1",
  double_link:
    "📋 Radar 2026-02-18\nTitle\nSource: X\nSummary: 测试\nhttps://example.com/a\nhttps://example.com/a",
  non_ai:
    "📋 Radar 2026-02-18\nGaza conflict: hostages released\nSource: Reuters\nSummary: 人质\nhttps://example.com/gaza",
};

async function main(): Promise<void> {
  const token = process.env.TELEGRAM_BOT_TOKEN?.trim();
  const chatId = process.env.TELEGRAM_CHAT_ID?.trim();
  const mode = process.env.CAPTURE_DEMO_BAD || "no_title";

  if (!token || !chatId) {
    console.error("capture_fail: TELEGRAM_BOT_TOKEN and TELEGRAM_CHAT_ID required");
    process.exit(1);
  }

  const text = BAD_MESSAGES[mode] ?? BAD_MESSAGES.no_title;

  const url = `${TELEGRAM_API}${token}/sendMessage`;
  const res = await fetch(url, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ chat_id: chatId, text }),
  });
  const data = (await res.json()) as {
    ok?: boolean;
    result?: { message_id?: number; text?: string };
    description?: string;
  };

  const runId = `${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 8)}`;
  const ts = new Date().toISOString().replace(/[:.]/g, "-").slice(0, 19);
  const rawDir = join(process.cwd(), "out", "evidence", "telegram", "raw");
  mkdirSync(rawDir, { recursive: true });
  const fname = `${ts}_${runId}.json`;
  const rawPath = join(rawDir, fname);
  writeFileSync(rawPath, JSON.stringify(data, null, 2), "utf-8");
  console.log(`capture_tg_raw_json=${rawPath}`);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
