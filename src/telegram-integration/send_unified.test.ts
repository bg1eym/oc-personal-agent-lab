/**
 * Unit tests for unified Telegram send. Ensures parse_mode invariants,
 * preview path, no <br>, max newlines, and regression for NONE + html tags.
 */

import { mkdirSync, readFileSync, rmSync } from "node:fs";
import { join } from "node:path";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { prepareTelegramPayload, sendTelegramMessage } from "./send_unified.js";

const OUT_DIR = join(process.cwd(), "out", "tg-unified-test");

function captureLogs() {
  const logs: string[] = [];
  const orig = console.log;
  const origErr = console.error;
  console.log = (...args: unknown[]) => {
    logs.push(args.map(String).join(" "));
    orig.apply(console, args);
  };
  console.error = (...args: unknown[]) => {
    logs.push(args.map(String).join(" "));
    origErr.apply(console, args);
  };
  return {
    logs,
    restore: () => {
      console.log = orig;
      console.error = origErr;
    },
  };
}

beforeEach(() => {
  try {
    mkdirSync(OUT_DIR, { recursive: true });
  } catch {
    /* ignore */
  }
});

afterEach(() => {
  try {
    rmSync(OUT_DIR, { recursive: true });
  } catch {
    /* ignore */
  }
});

describe("prepareTelegramPayload", () => {
  it("uses parse_mode=HTML when text contains trusted tags", () => {
    const { text, parse_mode } = prepareTelegramPayload(
      { type: "legacy_html", html: '<b>bold</b> <i>italic</i> <a href="https://x.com">link</a>' },
      { outDir: OUT_DIR },
    );
    expect(parse_mode).toBe("HTML");
    expect(text).toContain("<b>");
    expect(text).toContain("<i>");
    expect(text).toContain("<a ");
  });

  it("writes preview file and logs path", () => {
    const cap = captureLogs();
    prepareTelegramPayload({ type: "legacy_html", html: "<b>test</b>" }, { outDir: OUT_DIR });
    cap.restore();
    const pathLog = cap.logs.find((l) => l.includes("tg_payload_preview_path="));
    expect(pathLog).toBeDefined();
    const pathMatch = pathLog?.match(/tg_payload_preview_path=(.+)/);
    expect(pathMatch?.[1]).toBeDefined();
    const previewPath = pathMatch![1].trim();
    const content = readFileSync(previewPath, "utf-8");
    expect(content).toContain("<b>test</b>");
  });

  it("no <br> in final text (br sanitized to newline)", () => {
    const { text } = prepareTelegramPayload(
      { type: "legacy_html", html: "line1<br>line2<br/>line3" },
      { outDir: OUT_DIR },
    );
    expect(text).not.toMatch(/<br\s*\/?>/i);
    expect(text).toContain("\n");
  });

  it("max consecutive newlines <= 2", () => {
    const { text, metrics } = prepareTelegramPayload(
      { type: "legacy_html", html: "a\n\n\n\nb" },
      { outDir: OUT_DIR },
    );
    expect(metrics.max_consecutive_newlines).toBeLessThanOrEqual(2);
    expect(text).not.toMatch(/\n{3,}/);
  });

  it("regression: parse_mode=NONE then text must not contain <b> <i> <a ", () => {
    const { text, parse_mode } = prepareTelegramPayload(
      { type: "plain", text: "plain only" },
      { outDir: OUT_DIR },
    );
    expect(parse_mode).toBe("NONE");
    expect(text).not.toMatch(/<b>/i);
    expect(text).not.toMatch(/<i>/i);
    expect(text).not.toMatch(/<a\s/i);
  });

  it("invariant: html tags with parse_mode!=HTML forces fallback and strip", () => {
    const cap = captureLogs();
    const { text, parse_mode } = prepareTelegramPayload(
      { type: "plain", text: "oops <b>tag</b> here" },
      { outDir: OUT_DIR },
    );
    cap.restore();
    expect(cap.logs.some((l) => l.includes("tg_invariant_violation"))).toBe(true);
    expect(parse_mode).toBe("NONE");
    expect(text).not.toMatch(/<b>/i);
  });
});

describe("sendTelegramMessage", () => {
  it("dry-run returns messageId -1 and does not call fetch", async () => {
    const origFetch = globalThis.fetch;
    const fetchSpy = vi.fn();
    globalThis.fetch = fetchSpy;
    const result = await sendTelegramMessage({
      chat_id: "123",
      contentModel: { type: "legacy_html", html: "<b>hi</b>" },
      token: "dummy",
      caller: "test",
      dryRun: true,
    });
    expect(result.messageId).toBe("-1");
    expect(result.parse_mode).toBe("HTML");
    expect(fetchSpy).not.toHaveBeenCalled();
    globalThis.fetch = origFetch;
  });

  it("logs tg_send_ok with parse_mode and msg_id when fetch succeeds", async () => {
    const cap = captureLogs();
    const origFetch = globalThis.fetch;
    globalThis.fetch = vi.fn().mockResolvedValue({
      ok: true,
      json: async () => ({
        ok: true,
        result: { message_id: 42, text: "<b>ok</b>" },
      }),
    });
    await sendTelegramMessage({
      chat_id: "123",
      contentModel: { type: "legacy_html", html: "<b>ok</b>" },
      token: "dummy",
      caller: "test",
    });
    cap.restore();
    globalThis.fetch = origFetch;
    expect(
      cap.logs.some(
        (l) => l.includes("tg_send_ok") && l.includes("parse_mode=HTML") && l.includes("msg_id=42"),
      ),
    ).toBe(true);
  });
});
