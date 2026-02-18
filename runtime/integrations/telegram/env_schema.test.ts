import { describe, it, expect, vi, beforeEach, afterEach } from "vitest";
import { validateTelegramEnv, TgEnvError } from "./env_schema.js";

describe("validateTelegramEnv", () => {
  beforeEach(() => {
    vi.stubEnv("TELEGRAM_BOT_TOKEN", "123456:ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghi_-012345");
    vi.stubEnv("TELEGRAM_CHAT_ID", "-1001234567890");
  });

  afterEach(() => {
    vi.unstubAllEnvs();
  });

  it("accepts valid token and chatId", () => {
    const r = validateTelegramEnv(process.env);
    expect(r.token).toBe("123456:ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghi_-012345");
    expect(r.chatId).toBe("-1001234567890");
    expect(r.tokenFrom).toBe("TELEGRAM_BOT_TOKEN");
    expect(r.chatIdFrom).toBe("TELEGRAM_CHAT_ID");
  });

  it("accepts numeric chatId", () => {
    vi.stubEnv("TELEGRAM_CHAT_ID", "12345");
    const r = validateTelegramEnv(process.env);
    expect(r.chatId).toBe("12345");
  });

  it("rejects PASTE_REAL_TOKEN_HERE", () => {
    vi.stubEnv("TELEGRAM_BOT_TOKEN", "PASTE_REAL_TOKEN_HERE");
    expect(() => validateTelegramEnv(process.env)).toThrow(TgEnvError);
    try {
      validateTelegramEnv(process.env);
    } catch (e) {
      expect((e as TgEnvError).code).toBe("TG_ENV_BAD_TOKEN");
    }
  });

  it("rejects token starting with bot", () => {
    vi.stubEnv("TELEGRAM_BOT_TOKEN", "bot123456:ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefgh");
    expect(() => validateTelegramEnv(process.env)).toThrow(TgEnvError);
    try {
      validateTelegramEnv(process.env);
    } catch (e) {
      expect((e as TgEnvError).code).toBe("TG_ENV_BAD_TOKEN");
    }
  });

  it("rejects token too short after colon", () => {
    vi.stubEnv("TELEGRAM_BOT_TOKEN", "123:");
    expect(() => validateTelegramEnv(process.env)).toThrow(TgEnvError);
    try {
      validateTelegramEnv(process.env);
    } catch (e) {
      expect((e as TgEnvError).code).toBe("TG_ENV_BAD_TOKEN");
    }
  });

  it("rejects empty chatId", () => {
    vi.stubEnv("TELEGRAM_CHAT_ID", "");
    expect(() => validateTelegramEnv(process.env)).toThrow(TgEnvError);
    try {
      validateTelegramEnv(process.env);
    } catch (e) {
      expect((e as TgEnvError).code).toBe("TG_ENV_BAD_CHAT_ID");
    }
  });

  it("rejects missing token", () => {
    vi.stubEnv("TELEGRAM_BOT_TOKEN", "");
    vi.stubEnv("TG_BOT_TOKEN", "");
    vi.stubEnv("RADAR_TG_TOKEN", "");
    expect(() => validateTelegramEnv(process.env)).toThrow(TgEnvError);
    try {
      validateTelegramEnv(process.env);
    } catch (e) {
      expect((e as TgEnvError).code).toBe("TG_ENV_MISSING");
    }
  });
});
