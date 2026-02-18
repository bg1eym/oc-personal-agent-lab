import { describe, it, expect, vi, beforeEach, afterEach } from "vitest";
import { resolveTgConfig } from "./tg_config.js";

describe("resolveTgConfig", () => {
  const origEnv = process.env;

  beforeEach(() => {
    vi.stubEnv("TELEGRAM_BOT_TOKEN", "");
    vi.stubEnv("TG_BOT_TOKEN", "");
    vi.stubEnv("RADAR_TG_TOKEN", "");
    vi.stubEnv("TELEGRAM_CHAT_ID", "");
    vi.stubEnv("TG_CHAT_ID", "");
    vi.stubEnv("RADAR_TG_CHAT_ID", "");
  });

  afterEach(() => {
    process.env = { ...origEnv };
    vi.unstubAllEnvs();
  });

  it("returns ok when token and chatId present", () => {
    vi.stubEnv("TELEGRAM_BOT_TOKEN", "tok123");
    vi.stubEnv("TELEGRAM_CHAT_ID", "-100123");
    const r = resolveTgConfig(process.env);
    expect(r.ok).toBe(true);
    if (r.ok) {
      expect(r.token).toBe("tok123");
      expect(r.chatId).toBe("-100123");
      expect(r.tokenFrom).toBe("TELEGRAM_BOT_TOKEN");
      expect(r.chatIdFrom).toBe("TELEGRAM_CHAT_ID");
    }
  });

  it("prefers first matching env alias for token", () => {
    vi.stubEnv("TELEGRAM_BOT_TOKEN", "first");
    vi.stubEnv("TG_BOT_TOKEN", "second");
    vi.stubEnv("TELEGRAM_CHAT_ID", "chat");
    const r = resolveTgConfig(process.env);
    expect(r.ok).toBe(true);
    if (r.ok) {
      expect(r.token).toBe("first");
    }
  });

  it("uses RADAR_TG_TOKEN when others empty", () => {
    vi.stubEnv("RADAR_TG_TOKEN", "radar-tok");
    vi.stubEnv("RADAR_TG_CHAT_ID", "radar-chat");
    const r = resolveTgConfig(process.env);
    expect(r.ok).toBe(true);
    if (r.ok) {
      expect(r.tokenFrom).toBe("RADAR_TG_TOKEN");
      expect(r.chatIdFrom).toBe("RADAR_TG_CHAT_ID");
    }
  });

  it("returns not ok when token missing", () => {
    vi.stubEnv("TELEGRAM_CHAT_ID", "chat");
    const r = resolveTgConfig(process.env);
    expect(r.ok).toBe(false);
    if (!r.ok) {
      expect(r.checkedToken).toContain("TELEGRAM_BOT_TOKEN");
      expect(r.checkedChatId).toContain("TELEGRAM_CHAT_ID");
    }
  });

  it("returns not ok when chatId missing", () => {
    vi.stubEnv("TELEGRAM_BOT_TOKEN", "tok");
    const r = resolveTgConfig(process.env);
    expect(r.ok).toBe(false);
    if (!r.ok) {
      expect(r.checkedToken).toBeDefined();
      expect(r.checkedChatId).toBeDefined();
    }
  });
});
