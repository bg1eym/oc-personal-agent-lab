import { describe, it, expect } from "vitest";
import {
  assertPlainTextSafe,
  containsAngleBrackets,
  sanitizeAngleBrackets,
  htmlToPlainText,
  renderPlaceholderRadarText,
  renderProbePlainText,
} from "./render_plain_text.js";

describe("render_plain_text", () => {
  it("assertPlainTextSafe passes for clean text", () => {
    expect(() => assertPlainTextSafe("hello world")).not.toThrow();
    expect(() => assertPlainTextSafe("📋 Radar\nhttps://example.com")).not.toThrow();
  });

  it("assertPlainTextSafe throws for <", () => {
    expect(() => assertPlainTextSafe("bad <b>tag</b>")).toThrow("tg_plaintext_violation");
  });

  it("assertPlainTextSafe throws for >", () => {
    expect(() => assertPlainTextSafe("x>y")).toThrow("tg_plaintext_violation");
  });

  it("containsAngleBrackets detects < and >", () => {
    expect(containsAngleBrackets("hello")).toBe(false);
    expect(containsAngleBrackets("<b>")).toBe(true);
    expect(containsAngleBrackets(">")).toBe(true);
  });

  it("sanitizeAngleBrackets replaces angle brackets", () => {
    expect(sanitizeAngleBrackets("<b>test</b>")).toBe("＜b＞test＜/b＞");
  });

  it("htmlToPlainText strips tags and extracts links", () => {
    const out = htmlToPlainText('<b>title</b>\n<a href="https://x.com">link</a>');
    expect(out).not.toMatch(/<|>/);
    expect(out).toContain("https://x.com");
  });

  it("htmlToPlainText sanitizes angle brackets in content", () => {
    const out = htmlToPlainText("compare 5<10 and 20>15");
    expect(out).not.toMatch(/<|>/);
    expect(out).toContain("＜");
    expect(out).toContain("＞");
  });

  it("renderPlaceholderRadarText returns plain text with contract structure", () => {
    const t = renderPlaceholderRadarText("test-run-id");
    expect(t).not.toMatch(/<|>/);
    expect(t).toContain("📋 Radar");
    expect(t).toContain("run_id: test-run-id");
    expect(t).toContain("总条数:");
    expect(t).toContain("去重:");
    expect(t).toContain("🟦 事实");
    expect(t).toContain("Mainstream Media");
  });

  it("renderProbePlainText returns plain text", () => {
    const t = renderProbePlainText();
    expect(t).not.toMatch(/<|>/);
    expect(t).toContain("https://example.com");
  });
});
