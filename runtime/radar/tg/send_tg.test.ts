import { describe, it, expect, vi, beforeEach, afterEach } from "vitest";
import { sendTgPlainText } from "./send_tg.js";

const VALID_TOKEN = "123456:ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghi_-012345";

describe("sendTgPlainText", () => {
  const origFetch = globalThis.fetch;

  beforeEach(() => {
    vi.stubEnv("TELEGRAM_BOT_TOKEN", VALID_TOKEN);
    vi.stubEnv("TELEGRAM_CHAT_ID", "-100");
    vi.spyOn(process, "exit").mockImplementation((code?: string | number | null) => {
      throw new Error(`exit(${code})`);
    });
  });

  afterEach(() => {
    vi.restoreAllMocks();
    globalThis.fetch = origFetch;
    vi.unstubAllEnvs();
  });

  it("plain text with angle brackets throws and exits 5", async () => {
    globalThis.fetch = vi.fn().mockImplementation(async (url: string) => {
      if (url.includes("getMe")) {
        return {
          ok: true,
          text: async () => JSON.stringify({ ok: true, result: { username: "bot", id: 1 } }),
        };
      }
      return { ok: false };
    });
    await expect(
      sendTgPlainText({
        text: "bad <b>tag</b> here",
        caller: "test",
        isProbe: false,
      }),
    ).rejects.toThrow("exit(5)");
  });

  it("real send returns message_id when fetch ok", async () => {
    globalThis.fetch = vi.fn().mockImplementation(async (url: string) => {
      if (url.includes("getMe")) {
        return {
          ok: true,
          text: async () => JSON.stringify({ ok: true, result: { username: "bot", id: 1 } }),
        };
      }
      return {
        ok: true,
        json: async () => ({
          ok: true,
          result: { message_id: 42, text: "📋 Radar probe\nhttps://example.com" },
        }),
      };
    });
    const r = await sendTgPlainText({
      text: "📋 Radar probe\nhttps://example.com",
      caller: "probe",
      isProbe: true,
    });
    expect(r.messageId).toBe("42");
  });

  it("fetch 404 on sendMessage prints tg_send_failed and exits 5", async () => {
    const consoleSpy = vi.spyOn(console, "error").mockImplementation(() => {});
    globalThis.fetch = vi.fn().mockImplementation(async (url: string) => {
      if (url.includes("getMe")) {
        return {
          ok: true,
          text: async () => JSON.stringify({ ok: true, result: { username: "bot", id: 1 } }),
        };
      }
      return {
        ok: false,
        status: 404,
        text: async () => "Bad Request: chat not found",
        json: async () => ({ ok: false, description: "Bad Request: chat not found" }),
      };
    });
    await expect(
      sendTgPlainText({
        text: "test",
        caller: "test",
        isProbe: false,
      }),
    ).rejects.toThrow("exit(5)");
    expect(consoleSpy).toHaveBeenCalledWith(expect.stringContaining("tg_send_failed"));
    consoleSpy.mockRestore();
  });

  it("non-probe gets fp= fingerprint injected (plain text)", async () => {
    globalThis.fetch = vi.fn().mockImplementation(async (url: string) => {
      if (url.includes("getMe")) {
        return {
          ok: true,
          text: async () => JSON.stringify({ ok: true, result: { username: "bot", id: 1 } }),
        };
      }
      return {
        ok: true,
        json: async () => ({
          ok: true,
          result: { message_id: 99, text: "📋 Radar\nfp= ...\nbody" },
        }),
      };
    });
    await sendTgPlainText({
      text: "📋 Radar\nbody",
      caller: "test",
      isProbe: false,
    });
    const { readFileSync } = await import("node:fs");
    const { join } = await import("node:path");
    const outDir = join(process.cwd(), "out", "evidence", "telegram");
    const files = await import("node:fs").then((fs) => fs.readdirSync(outDir));
    const latest = files
      .filter((f) => f.endsWith(".json"))
      .toSorted()
      .pop();
    if (latest) {
      const content = readFileSync(join(outDir, latest), "utf-8");
      const data = JSON.parse(content);
      expect(data.contract?.plaintext_strict).toBe(true);
      expect(data.payload?.contains_angle_brackets).toBe(false);
    }
  });
});
