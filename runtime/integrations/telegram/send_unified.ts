/**
 * Single Telegram sending exit. All TG sends (radar, grammy, cron) MUST use this.
 * Enforces parse_mode invariants, writes preview, logs metrics.
 */

import { mkdirSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import type { StructuredRadarMessage } from "./renderer.js";
import { renderTelegramMessage, escapeTelegramHtmlText } from "./renderer.js";

const HTML_TAG_RE = /<(b|i|a\s|code|pre)[\s>]/i;

function stripTagsAndEscape(html: string): string {
  const stripped = html
    .replace(/<[^>]+>/g, " ")
    .replace(/\s+/g, " ")
    .trim();
  return escapeTelegramHtmlText(stripped);
}

export type SendTelegramMessageOpts = {
  chat_id: string;
  contentModel: StructuredRadarMessage;
  token: string;
  allowHtml?: boolean;
  caller?: string;
  dryRun?: boolean;
  /** Optional: for tg_send log (tokenFrom, tokenLen, chatIdFrom, isProbe). */
  logContext?: { tokenFrom?: string; tokenLen?: number; chatIdFrom?: string; isProbe?: number };
  /** If provided, use this instead of fetch (e.g. grammy api.sendMessage). */
  sendFn?: (
    chatId: string,
    text: string,
    params: Record<string, unknown> & { parse_mode?: "HTML" },
  ) => Promise<{ message_id: number }>;
  /** Extra params merged into sendFn call (reply_to_message_id, etc.). */
  sendFnExtraParams?: Record<string, unknown>;
};

export type SendTelegramMessageResult = {
  messageId: string;
  parse_mode: "HTML" | "NONE";
  text: string;
  /** When using sendFn, the raw API result (for chat.id etc.). */
  rawResult?: { message_id: number; chat?: { id: number } };
};

/**
 * Prepare payload: render, enforce invariants, write preview, log.
 * Returns final text and parse_mode for sending.
 */
export function prepareTelegramPayload(
  contentModel: StructuredRadarMessage,
  opts: { allowHtml?: boolean; caller?: string; outDir?: string } = {},
): {
  text: string;
  parse_mode: "HTML" | "NONE";
  metrics: { max_consecutive_newlines: number; used_parse_mode: "HTML" | "NONE"; fallback: 0 | 1 };
} {
  const outDir = opts.outDir ?? join(process.cwd(), "out");

  const rendered = renderTelegramMessage(contentModel);
  let text = rendered.text;
  let parse_mode = rendered.parse_mode;

  // Invariant: if text has <b>|<i>|<a but parse_mode != HTML, force fallback
  if (parse_mode !== "HTML" && HTML_TAG_RE.test(text)) {
    console.error("tg_invariant_violation: html_tags_present_but_parse_mode_not_html");
    const raw =
      contentModel.type === "legacy_html"
        ? contentModel.html
        : contentModel.type === "plain"
          ? contentModel.text
          : contentModel.segments.map((s) => s.text).join(" ");
    text = "[HTML_FALLBACK] " + stripTagsAndEscape(raw);
    parse_mode = "NONE";
    rendered.metrics.fallback = 1;
  }

  // Regression: if parse_mode=NONE, text must not contain raw <b> <i> <a
  if (parse_mode === "NONE" && HTML_TAG_RE.test(text)) {
    console.error("tg_invariant_violation: parse_mode_NONE_but_html_tags_in_text");
    text = stripTagsAndEscape(text);
  }

  const metrics = {
    ...rendered.metrics,
    used_parse_mode: parse_mode,
    fallback: rendered.metrics.fallback,
  };

  if (metrics.fallback) {
    console.log(`tg_fallback: lint failed, using parse_mode=NONE with [HTML_FALLBACK] prefix`);
  }

  try {
    mkdirSync(outDir, { recursive: true });
    const previewPath = join(outDir, "tg_payload_preview.txt");
    writeFileSync(previewPath, text, "utf-8");
    console.log(`tg_payload_preview_path=${previewPath}`);
  } catch {
    /* ignore */
  }

  console.log(
    `tg_metrics: max_consecutive_newlines=${metrics.max_consecutive_newlines} used_parse_mode=${metrics.used_parse_mode} fallback=${metrics.fallback}`,
  );

  return { text, parse_mode, metrics };
}

const TELEGRAM_API_BASE = "https://api.telegram.org/bot";

export async function sendTelegramMessage(
  opts: SendTelegramMessageOpts,
): Promise<SendTelegramMessageResult> {
  const { chat_id, contentModel, token, caller = "unknown", dryRun = false } = opts;
  const allowHtml = opts.allowHtml ?? true;

  const { text, parse_mode } = prepareTelegramPayload(contentModel, {
    allowHtml,
    caller,
  });

  const ctx = opts.logContext ?? {};
  const logParts = [
    `tg_send: caller=${caller} parse_mode=${parse_mode} len=${text.length}`,
    ctx.tokenFrom != null && `tokenFrom=${ctx.tokenFrom}`,
    ctx.tokenLen != null && `tokenLen=${ctx.tokenLen}`,
    ctx.chatIdFrom != null && `chatIdFrom=${ctx.chatIdFrom}`,
    ctx.isProbe != null && `isProbe=${ctx.isProbe ? 1 : 0}`,
  ]
    .filter(Boolean)
    .join(" ");
  console.log(logParts);

  if (dryRun) {
    const outDir = join(process.cwd(), "out");
    try {
      mkdirSync(outDir, { recursive: true });
      writeFileSync(join(outDir, "tg_last_text.txt"), text, "utf-8");
    } catch {
      /* ignore */
    }
    return { messageId: "-1", parse_mode, text };
  }

  if (opts.sendFn) {
    const params: Record<string, unknown> = {
      ...opts.sendFnExtraParams,
      ...(parse_mode === "HTML" ? { parse_mode: "HTML" as const } : {}),
    };
    const res = await opts.sendFn(chat_id, text, params);
    const messageId = String(res.message_id);
    console.log(`tg_send_ok: caller=${caller} parse_mode=${parse_mode} msg_id=${messageId}`);
    return { messageId, parse_mode, text, rawResult: res };
  }

  const url = `${TELEGRAM_API_BASE}${token}/sendMessage`;
  const body: Record<string, unknown> = {
    chat_id,
    text,
  };
  if (parse_mode === "HTML") {
    body.parse_mode = "HTML";
  }

  const res = await fetch(url, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(body),
  });

  if (!res.ok) {
    const errText = await res.text();
    let desc = errText;
    try {
      const parsed = JSON.parse(errText) as { description?: string };
      desc = parsed.description ?? errText;
    } catch {
      /* use raw */
    }
    const descTrunc = String(desc).length > 200 ? `${String(desc).slice(0, 200)}...` : String(desc);
    console.error(
      `tg_send_failed: status=${res.status} desc=${descTrunc} parse_mode=${parse_mode} caller=${caller}`,
    );
    throw new Error(`tg_send_failed: status=${res.status}`);
  }

  const data = (await res.json()) as {
    ok?: boolean;
    result?: { message_id?: number };
  };
  if (!data?.ok || data.result?.message_id == null) {
    const desc = JSON.stringify(data);
    const descTrunc = desc.length > 200 ? `${desc.slice(0, 200)}...` : desc;
    console.error(
      `tg_send_failed: status=200 desc=${descTrunc} parse_mode=${parse_mode} caller=${caller}`,
    );
    throw new Error("tg_send_failed: status=200");
  }

  const messageId = String(data.result.message_id);
  console.log(`tg_send_ok: caller=${caller} parse_mode=${parse_mode} msg_id=${messageId}`);
  return { messageId, parse_mode, text };
}
