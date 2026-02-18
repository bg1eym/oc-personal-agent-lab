/**
 * Telegram env validation. Token and chatId must pass schema before any network call.
 */

const TOKEN_KEYS = ["TELEGRAM_BOT_TOKEN", "TG_BOT_TOKEN", "RADAR_TG_TOKEN"] as const;
const CHAT_ID_KEYS = ["TELEGRAM_CHAT_ID", "TG_CHAT_ID", "RADAR_TG_CHAT_ID"] as const;

/** Token format: digit_id:secret (e.g. 123456:ABCDEF...). Min 30 chars after colon. */
const TOKEN_RE = /^\d+:[A-Za-z0-9_-]{30,}$/;

export type ValidateTelegramEnvResult = {
  token: string;
  chatId: string;
  tokenFrom: string;
  chatIdFrom: string;
};

export class TgEnvError extends Error {
  constructor(
    message: string,
    public readonly code: "TG_ENV_BAD_TOKEN" | "TG_ENV_BAD_CHAT_ID" | "TG_ENV_MISSING",
    public readonly tokenFrom?: string,
    public readonly tokenLen?: number,
  ) {
    super(message);
    this.name = "TgEnvError";
  }
}

export function validateTelegramEnv(
  env: NodeJS.ProcessEnv = process.env,
): ValidateTelegramEnvResult {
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

  if (!token) {
    throw new TgEnvError(`token missing; checked [${TOKEN_KEYS.join(",")}]`, "TG_ENV_MISSING");
  }

  if (!TOKEN_RE.test(token)) {
    throw new TgEnvError(
      `token invalid format; expected digit:secret (min 30 chars after colon)`,
      "TG_ENV_BAD_TOKEN",
      tokenFrom,
      token.length,
    );
  }

  if (token.toLowerCase().startsWith("bot")) {
    throw new TgEnvError(
      `token must not start with 'bot' literal`,
      "TG_ENV_BAD_TOKEN",
      tokenFrom,
      token.length,
    );
  }

  if (!chatId) {
    throw new TgEnvError(
      `chatId missing; checked [${CHAT_ID_KEYS.join(",")}]`,
      "TG_ENV_BAD_CHAT_ID",
    );
  }

  return { token, chatId, tokenFrom, chatIdFrom };
}
