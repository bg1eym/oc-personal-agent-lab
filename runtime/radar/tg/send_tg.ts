/**
 * Radar Telegram send entry. Plain text only via sendTelegramPlainTextStrict.
 * Validates env, injects fingerprint, then calls send_unified.
 */

import { execSync } from "node:child_process";
import { resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { sendTelegramPlainTextStrict } from "../../../src/telegram-integration/send_unified.js";
import { TgEnvError, validateTelegramEnv } from "../../integrations/telegram/index.js";
import { recordTgSent } from "./sent_recorder.js";

const TELEGRAM_API_BASE = "https://api.telegram.org/bot";

let preflightDone = false;

function getGitSha(): string {
  try {
    return execSync("git rev-parse --short HEAD", { encoding: "utf-8" }).trim();
  } catch {
    return "?";
  }
}

async function tgPreflightGetMe(token: string): Promise<void> {
  if (preflightDone) {
    return;
  }
  preflightDone = true;
  const url = `${TELEGRAM_API_BASE}${token}/getMe`;
  const res = await fetch(url);
  const bodyText = await res.text();
  if (!res.ok) {
    const bodyPrefix = bodyText.length > 200 ? `${bodyText.slice(0, 200)}...` : bodyText;
    const errClass = classifyTgError(res.status, bodyText);
    console.error(
      `tg_getMe_failed: status=${res.status} tg_error_class=${errClass} body_prefix=${bodyPrefix}`,
    );
    process.exit(4);
  }
  try {
    const data = JSON.parse(bodyText) as {
      ok?: boolean;
      result?: { username?: string; id?: number };
    };
    if (data?.ok && data.result) {
      console.log(
        `tg_getMe_ok: username=${data.result.username ?? "?"} id=${data.result.id ?? "?"}`,
      );
    } else {
      const errClass = classifyTgError(200, bodyText);
      console.error(
        `tg_getMe_failed: status=200 tg_error_class=${errClass} body_prefix=${bodyText.slice(0, 200)}`,
      );
      process.exit(4);
    }
  } catch {
    const errClass = classifyTgError(200, bodyText);
    console.error(
      `tg_getMe_failed: status=200 tg_error_class=${errClass} body_prefix=${bodyText.slice(0, 200)}`,
    );
    process.exit(4);
  }
}

function classifyTgError(status: number, bodyText: string): string {
  if (status === 404) {
    return "token_or_endpoint";
  }
  if (status === 401) {
    return "unauthorized_token";
  }
  if (status === 403) {
    return "bot_not_allowed_or_chat_forbidden";
  }
  if (status === 400 && /chat|Chat/i.test(bodyText)) {
    return "bad_chat_id_or_not_in_chat";
  }
  return "unknown";
}

let runtimeFingerprintPrinted = false;
let configOkPrinted = false;
let runId: string | null = null;

function getRunId(): string {
  if (!runId) {
    runId = `${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 8)}`;
  }
  return runId;
}

function getSenderFile(): string {
  try {
    const __filename = fileURLToPath(import.meta.url);
    return resolve(__filename);
  } catch {
    return "send_tg.ts";
  }
}

async function loadPkgInfo(): Promise<string> {
  try {
    const { createRequire } = await import("node:module");
    const require = createRequire(import.meta.url);
    const pkg = require(resolve(process.cwd(), "package.json")) as {
      name?: string;
      version?: string;
    };
    return `${pkg.name ?? "openclaw"}@${pkg.version ?? "?"}`;
  } catch {
    return "openclaw@?";
  }
}

export type SendTgPlainTextParams = {
  text: string;
  caller: string;
  isProbe: boolean;
};

export type SendTgPlainTextResult = { messageId: string };

/** Insert fp= fingerprint at end of Radar messages to preserve strict line 1-8 structure. */
async function injectPlainTextFingerprint(text: string): Promise<string> {
  const pkg = await loadPkgInfo();
  const git = getGitSha();
  const entry = getSenderFile();
  const rid = getRunId();
  const fpLine = `fp= ${pkg} git=${git} entry=${entry} run_id=${rid}`;
  const trimmed = text.trimEnd();
  return trimmed ? `${trimmed}\n${fpLine}` : fpLine;
}

export async function sendTgPlainText(
  params: SendTgPlainTextParams,
): Promise<SendTgPlainTextResult> {
  const { text, caller, isProbe } = params;

  let cfg: { token: string; chatId: string; tokenFrom: string; chatIdFrom: string };
  try {
    cfg = validateTelegramEnv(process.env);
  } catch (err) {
    if (err instanceof TgEnvError) {
      if (err.code === "TG_ENV_BAD_TOKEN") {
        console.error(
          `tg_env_bad_token: tokenLen=${err.tokenLen ?? "?"} tokenFrom=${err.tokenFrom ?? "?"}`,
        );
      } else if (err.code === "TG_ENV_BAD_CHAT_ID") {
        console.error(`tg_env_bad_chat_id: chatId missing or invalid`);
      } else {
        console.log(
          `tg_config_missing: checked_token=[TELEGRAM_BOT_TOKEN,TG_BOT_TOKEN,RADAR_TG_TOKEN] checked_chat_id=[TELEGRAM_CHAT_ID,TG_CHAT_ID,RADAR_TG_CHAT_ID]`,
        );
      }
      process.exit(2);
    }
    throw err;
  }

  if (!runtimeFingerprintPrinted) {
    runtimeFingerprintPrinted = true;
    const pkg = await loadPkgInfo();
    const git = getGitSha();
    console.log(
      `tg_runtime: cwd=${process.cwd()} sender_file=${getSenderFile()} pkg=${pkg} git=${git}`,
    );
  }

  if (!configOkPrinted) {
    configOkPrinted = true;
    console.log(
      `tg_config_ok: tokenFrom=${cfg.tokenFrom} tokenLen=${cfg.token.length} chatIdFrom=${cfg.chatIdFrom}`,
    );
  }

  let finalText = text;
  if (!isProbe) {
    finalText = await injectPlainTextFingerprint(text);
  }

  await tgPreflightGetMe(cfg.token);

  try {
    const result = await sendTelegramPlainTextStrict({
      chat_id: cfg.chatId,
      text: finalText,
      token: cfg.token,
      caller,
      logContext: {
        tokenFrom: cfg.tokenFrom,
        tokenLen: cfg.token.length,
        chatIdFrom: cfg.chatIdFrom,
        isProbe: isProbe ? 1 : 0,
      },
    });

    const msgIdNum = Number.parseInt(result.messageId, 10);
    if (Number.isFinite(msgIdNum) && msgIdNum > 0 && process.env.RADAR_TG_VERIFY === "1") {
      recordTgSent({
        chat_id: cfg.chatId,
        message_id: msgIdNum,
        parse_mode: "NONE",
      });
    }

    return { messageId: result.messageId };
  } catch (err) {
    const msg = err instanceof Error ? err.message : String(err);
    if (msg.includes("tg_send_failed") || msg.includes("tg_plaintext_violation")) {
      console.error(`tg_send_failed: caller=${caller}`);
      process.exit(5);
    }
    throw err;
  }
}
