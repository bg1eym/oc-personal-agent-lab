/**
 * Single Telegram config loader for radar runtime.
 * Backward-compatible with multiple env aliases.
 */

const TOKEN_KEYS = ["TELEGRAM_BOT_TOKEN", "TG_BOT_TOKEN", "RADAR_TG_TOKEN"] as const;

const CHAT_ID_KEYS = ["TELEGRAM_CHAT_ID", "TG_CHAT_ID", "RADAR_TG_CHAT_ID"] as const;

export type TgConfigResult =
  | {
      ok: true;
      token: string;
      chatId: string;
      tokenFrom: string;
      chatIdFrom: string;
      parseModeDefault: "HTML";
    }
  | { ok: false; checkedToken: readonly string[]; checkedChatId: readonly string[] };

export function resolveTgConfig(env: NodeJS.ProcessEnv = process.env): TgConfigResult {
  let token = "";
  let tokenFrom = "";
  for (const key of TOKEN_KEYS) {
    const v = env[key]?.trim();
    if (v) {
      token = v;
      tokenFrom = key;
      break;
    }
  }

  let chatId = "";
  let chatIdFrom = "";
  for (const key of CHAT_ID_KEYS) {
    const v = env[key]?.trim();
    if (v) {
      chatId = v;
      chatIdFrom = key;
      break;
    }
  }

  if (!token || !chatId) {
    return {
      ok: false,
      checkedToken: TOKEN_KEYS,
      checkedChatId: CHAT_ID_KEYS,
    };
  }

  return {
    ok: true,
    token,
    chatId,
    tokenFrom,
    chatIdFrom,
    parseModeDefault: "HTML",
  };
}
