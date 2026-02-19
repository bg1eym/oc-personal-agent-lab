/**
 * Single Telegram sending exit. All TG sends (radar, grammy, cron) MUST use this.
 * Enforces parse_mode invariants, writes preview, logs metrics.
 * Contract: no raw HTML tags in delivered text; evidence ledger for real sends.
 */

import { execSync } from "node:child_process";
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { assertPlainTextSafe, containsAngleBrackets } from "./plaintext_safe.js";
import type { StructuredRadarMessage } from "./renderer.js";
import { renderTelegramMessage, escapeTelegramHtmlText } from "./renderer.js";
// guard.ts is outside rootDir — load at runtime only to avoid TS6059
type GuardOrExitFn = (opts?: { needToken?: boolean; forbidMock?: boolean }) => unknown;
let _guardOrExit: GuardOrExitFn | null = null;
async function getGuardOrExit(): Promise<GuardOrExitFn | null> {
  if (_guardOrExit) {
    return _guardOrExit;
  }
  try {
    const guardPath = join(process.cwd(), "environment", "guard.js");
    const mod = (await import(/* webpackIgnore: true */ guardPath)) as {
      guardOrExit?: GuardOrExitFn;
    };
    _guardOrExit = mod.guardOrExit ?? null;
    return _guardOrExit;
  } catch {
    return null;
  }
}

const HTML_TAG_RE = /<(b|i|a\s|code|pre)[\s>]/i;
const PARSE_ERR_RE = /can't parse entities|parse entities|find end of the entity/i;
const RAW_TAG_IN_RETURNED = /<(b|i|a\s|br)[\s>]/i;

export type TgContractStatus = "OK" | "FALLBACK" | "VIOLATION_FIXED" | "VIOLATION_UNFIXABLE";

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
  /** Extra params merged into sendMessage body (reply_to_message_id, reply_markup, etc.). */
  extraParams?: Record<string, unknown>;
};

export type SendTelegramMessageResult = {
  messageId: string;
  parse_mode: "HTML" | "NONE";
  text: string;
  /** Returned text from Telegram API (for verification). */
  returnedText?: string;
  /** Contract status for this send. */
  contractStatus?: TgContractStatus;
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

function getRunId(): string {
  return `${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 8)}`;
}

function getEvidenceFingerprint(): Record<string, string> {
  let repo = "?";
  let git = "?";
  let pkg = "openclaw@?";
  let pnpm = "?";
  try {
    repo = process.cwd();
    git = execSync("git rev-parse --short HEAD", { encoding: "utf-8", cwd: repo }).trim();
  } catch {
    /* ignore */
  }
  try {
    const p = JSON.parse(readFileSync(join(repo, "package.json"), "utf-8")) as {
      name?: string;
      version?: string;
    };
    pkg = `${p.name ?? "?"}@${p.version ?? "?"}`;
  } catch {
    /* ignore */
  }
  try {
    pnpm = execSync("pnpm -v", { encoding: "utf-8" }).trim() || "?";
  } catch {
    /* ignore */
  }
  return { repo, git, pkg, node: process.version, pnpm };
}

function writeEvidenceLedger(
  runId: string,
  params: {
    fingerprint: Record<string, string>;
    payload: { parse_mode: string; text_preview_first_200: string; length: number };
    response: {
      ok: boolean;
      message_id: number;
      entities_present: boolean;
      returned_text_preview_first_200: string;
    };
    metrics: {
      contains_raw_tag_in_returned_text: boolean;
      max_consecutive_newlines: number;
      fallback_used: boolean;
    };
  },
): void {
  try {
    const outDir = join(process.cwd(), "out", "evidence", "telegram");
    mkdirSync(outDir, { recursive: true });
    const path = join(outDir, `${runId}.json`);
    writeFileSync(path, JSON.stringify(params, null, 2), "utf-8");
    console.log(`tg_evidence_path=${path}`);
  } catch {
    /* ignore */
  }
}

export type SendTelegramPlainTextStrictOpts = {
  chat_id: string;
  text: string;
  token: string;
  caller?: string;
  logContext?: { tokenFrom?: string; tokenLen?: number; chatIdFrom?: string; isProbe?: number };
  extraParams?: Record<string, unknown>;
  /** When sanitizing angle brackets, record count for evidence. */
  sanitized_angle_brackets?: number;
};

export type SendTelegramPlainTextStrictResult = {
  messageId: string;
  runId: string;
};

function writePlainTextEvidenceLedger(
  runId: string,
  params: {
    fingerprint: Record<string, string>;
    payload: {
      text_preview_first_200: string;
      contains_angle_brackets: boolean;
    };
    response: {
      result_text_preview_first_200: string;
      contains_angle_brackets: boolean;
      return_text_missing?: 1;
      ok: boolean;
      message_id?: number;
    };
    contract: {
      plaintext_strict: true;
      pass: boolean;
    };
    sanitized_angle_brackets?: number;
  },
): void {
  try {
    const outDir = join(process.cwd(), "out", "evidence", "telegram");
    mkdirSync(outDir, { recursive: true });
    const path = join(outDir, `${runId}.json`);
    writeFileSync(path, JSON.stringify(params, null, 2), "utf-8");
    console.log(`tg_evidence_path=${path}`);
  } catch {
    /* ignore */
  }
}

type TgApiResponse = {
  ok?: boolean;
  result?: {
    message_id?: number;
    text?: string;
    chat?: { id?: number };
    [k: string]: unknown;
  };
  description?: string;
};

async function doSendMessage(
  token: string,
  chatId: string,
  text: string,
  parseMode: "HTML" | "NONE",
  extraParams: Record<string, unknown>,
): Promise<{
  ok: boolean;
  result?: TgApiResponse["result"];
  description?: string;
  raw: TgApiResponse;
}> {
  const url = `${TELEGRAM_API_BASE}${token}/sendMessage`;
  const body: Record<string, unknown> = {
    chat_id: chatId,
    text,
    ...extraParams,
  };
  if (parseMode === "HTML") {
    body.parse_mode = "HTML";
  }
  const res = await fetch(url, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(body),
  });
  const data = (await res.json()) as TgApiResponse;
  return {
    ok: res.ok && (data?.ok ?? false),
    result: data?.result,
    description: data?.description,
    raw: data,
  };
}

/**
 * Send plain text to Telegram. parse_mode is never passed (NONE).
 * Sends only if text has no < or >; verifies result.text from API.
 */
export async function sendTelegramPlainTextStrict(
  opts: SendTelegramPlainTextStrictOpts,
): Promise<SendTelegramPlainTextStrictResult> {
  const { chat_id, text, token, caller = "unknown" } = opts;
  const extraParams = opts.extraParams ?? {};

  // Hard-rules guard: block if forbidden env vars or missing credentials
  if (process.env.RADAR_SEND_TG === "1" || process.env.RADAR_PROD_EVIDENCE === "1") {
    const guard = await getGuardOrExit();
    if (guard) {
      guard({ needToken: true, forbidMock: true });
    }
  }

  assertPlainTextSafe(text);

  const runId = getRunId();
  const payloadContainsAngle = containsAngleBrackets(text);

  if (!token || token.trim() === "") {
    console.error("tg_send_failed: token required for plain text send");
    throw new Error("tg_send_failed: token required");
  }

  const data = await doSendMessage(token, chat_id, text, "NONE", extraParams);

  if (!data.ok) {
    const desc = data.description ?? "unknown";
    const descTrunc = String(desc).length > 200 ? `${String(desc).slice(0, 200)}...` : String(desc);
    console.error(`tg_send_failed: status=400 desc=${descTrunc} caller=${caller}`);
    writePlainTextEvidenceLedger(runId, {
      fingerprint: getEvidenceFingerprint(),
      payload: {
        text_preview_first_200: text.slice(0, 200),
        contains_angle_brackets: payloadContainsAngle,
      },
      response: {
        result_text_preview_first_200: "",
        contains_angle_brackets: false,
        ok: false,
      },
      contract: { plaintext_strict: true, pass: false },
      sanitized_angle_brackets: opts.sanitized_angle_brackets,
    });
    throw new Error("tg_send_failed: status=400");
  }

  const result = data.result;
  const returnTextMissing = result?.text == null || result.text === "";
  const resultText = result?.text ?? "";

  if (returnTextMissing) {
    writePlainTextEvidenceLedger(runId, {
      fingerprint: getEvidenceFingerprint(),
      payload: {
        text_preview_first_200: text.slice(0, 200),
        contains_angle_brackets: payloadContainsAngle,
      },
      response: {
        result_text_preview_first_200: "",
        contains_angle_brackets: false,
        return_text_missing: 1,
        ok: true,
        message_id: result?.message_id,
      },
      contract: { plaintext_strict: true, pass: false },
      sanitized_angle_brackets: opts.sanitized_angle_brackets,
    });
    console.error(`tg_plaintext_evidence: return_text_missing=1 caller=${caller}`);
    throw new Error("tg_plaintext_violation: Telegram returned no result.text");
  }

  assertPlainTextSafe(resultText);
  const responseContainsAngle = containsAngleBrackets(resultText);
  const contractPass = !payloadContainsAngle && !responseContainsAngle && data.ok;

  writePlainTextEvidenceLedger(runId, {
    fingerprint: getEvidenceFingerprint(),
    payload: {
      text_preview_first_200: text.slice(0, 200),
      contains_angle_brackets: payloadContainsAngle,
    },
    response: {
      result_text_preview_first_200: resultText.slice(0, 200),
      contains_angle_brackets: responseContainsAngle,
      ok: true,
      message_id: result?.message_id,
    },
    contract: { plaintext_strict: true, pass: contractPass },
    sanitized_angle_brackets: opts.sanitized_angle_brackets,
  });

  const messageId = result?.message_id != null ? String(result.message_id) : "-1";

  if (process.env.RADAR_PROD_EVIDENCE === "1") {
    try {
      const { writeProdEvidence } = await import("./radar_prod_evidence.js");
      writeProdEvidence(runId, resultText, messageId);
    } catch {
      /* ignore */
    }
  }

  if (process.env.RADAR_PROD_LAYOUT_EVIDENCE === "1") {
    try {
      const { writeSendEvidence } = await import("./radar_prod_layout_evidence.js");
      const msgIdNum = result?.message_id ?? 0;
      writeSendEvidence(runId, text, data.raw, msgIdNum);
    } catch {
      /* ignore */
    }
  }

  if (process.env.CAPTURE_TG_RAW === "1") {
    try {
      const rawDir = join(process.cwd(), "out", "evidence", "telegram", "raw");
      mkdirSync(rawDir, { recursive: true });
      const ts = new Date().toISOString().replace(/[:.]/g, "-").slice(0, 19);
      const fname = `${ts}_${runId}.json`;
      const rawPath = join(rawDir, fname);
      const rawPayload = { ok: data.ok, result: data.result, description: data.description };
      writeFileSync(rawPath, JSON.stringify(rawPayload, null, 2), "utf-8");
      console.log(`capture_tg_raw_json=${rawPath}`);
    } catch {
      /* ignore */
    }
  }

  console.log(
    `tg_send_ok: caller=${caller} parse_mode=NONE msg_id=${messageId} plaintext_strict=1 contract_pass=${contractPass}`,
  );
  return { messageId, runId };
}

export async function sendTelegramMessage(
  opts: SendTelegramMessageOpts,
): Promise<SendTelegramMessageResult> {
  const { chat_id, contentModel, token, caller = "unknown", dryRun = false } = opts;
  const allowHtml = opts.allowHtml ?? true;
  const extraParams = opts.extraParams ?? {};

  const { text, parse_mode, metrics } = prepareTelegramPayload(contentModel, {
    allowHtml,
    caller,
  });

  const contractStatus: TgContractStatus = metrics.fallback ? "FALLBACK" : "OK";
  const ctx = opts.logContext ?? {};
  const logParts = [
    `tg_send: caller=${caller} parse_mode=${parse_mode} len=${text.length} tg_contract_status=${contractStatus}`,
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
    return { messageId: "-1", parse_mode, text, contractStatus };
  }

  if (!token || token.trim() === "") {
    console.error("tg_send_failed: token required for real send (no sendFn bypass)");
    throw new Error("tg_send_failed: token required");
  }

  let lastParseMode: "HTML" | "NONE" = parse_mode;
  let lastText = text;
  let data = await doSendMessage(token, chat_id, text, parse_mode, extraParams);

  if (!data.ok && data.description && PARSE_ERR_RE.test(data.description)) {
    const raw =
      contentModel.type === "legacy_html"
        ? contentModel.html
        : contentModel.type === "plain"
          ? contentModel.text
          : contentModel.segments.map((s) => s.text).join(" ");
    const fallbackText = stripTagsAndEscape(raw);
    console.warn(`tg_parse_retry: HTML parse failed, retrying with parse_mode=NONE`);
    data = await doSendMessage(token, chat_id, fallbackText, "NONE", extraParams);
    lastParseMode = "NONE";
    lastText = fallbackText;
  }

  if (!data.ok) {
    const desc = data.description ?? "unknown";
    const descTrunc = String(desc).length > 200 ? `${String(desc).slice(0, 200)}...` : String(desc);
    console.error(
      `tg_send_failed: status=400 desc=${descTrunc} parse_mode=${lastParseMode} caller=${caller}`,
    );
    throw new Error(`tg_send_failed: status=400`);
  }

  const result = data.result;
  if (!result?.message_id) {
    console.error(`tg_send_failed: no message_id in response caller=${caller}`);
    throw new Error("tg_send_failed: no message_id");
  }

  const messageId = String(result.message_id);
  const returnedText = result.text ?? text;
  const entitiesPresent = Array.isArray(result.entities) && result.entities.length > 0;
  const maxNewlines = Math.max(...(returnedText.match(/\n+/g)?.map((m) => m.length) ?? [0]), 0);

  // When parse_mode=NONE, returned text must not contain raw tags (user would see them).
  // When parse_mode=HTML, Telegram echoes our sent text (with tags) - that's expected.
  const containsRawTag = lastParseMode === "NONE" && RAW_TAG_IN_RETURNED.test(returnedText);

  let finalStatus: TgContractStatus = contractStatus;
  if (containsRawTag) {
    finalStatus = "VIOLATION_UNFIXABLE";
    console.error(
      `tg_contract_status=VIOLATION_UNFIXABLE: parse_mode=NONE but returned text contains raw HTML excerpt=${JSON.stringify(returnedText.slice(0, 80))}`,
    );
  } else if (contractStatus === "FALLBACK") {
    finalStatus = "VIOLATION_FIXED";
  }

  const runId = getRunId();
  writeEvidenceLedger(runId, {
    fingerprint: getEvidenceFingerprint(),
    payload: {
      parse_mode: lastParseMode,
      text_preview_first_200: lastText.slice(0, 200),
      length: lastText.length,
    },
    response: {
      ok: true,
      message_id: result.message_id,
      entities_present: entitiesPresent,
      returned_text_preview_first_200: returnedText.slice(0, 200),
    },
    metrics: {
      contains_raw_tag_in_returned_text: containsRawTag,
      max_consecutive_newlines: maxNewlines,
      fallback_used: metrics.fallback === 1,
    },
  });

  console.log(
    `tg_send_ok: caller=${caller} parse_mode=${lastParseMode} msg_id=${messageId} tg_contract_status=${finalStatus}`,
  );
  return {
    messageId,
    parse_mode: lastParseMode,
    text: lastText,
    returnedText,
    contractStatus: finalStatus,
  };
}
