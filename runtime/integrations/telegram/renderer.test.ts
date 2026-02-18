import { describe, it, expect } from "vitest";
import {
  escapeTelegramHtmlText,
  normalizeTelegramNewlines,
  renderTelegramMessage,
} from "./renderer.js";

describe("escapeTelegramHtmlText", () => {
  it('escapes &, <, >, "', () => {
    expect(escapeTelegramHtmlText("a & b")).toBe("a &amp; b");
    expect(escapeTelegramHtmlText("<tag>")).toBe("&lt;tag&gt;");
    expect(escapeTelegramHtmlText('"quoted"')).toBe("&quot;quoted&quot;");
  });

  it("escapes external text with hack attempt", () => {
    const hacked = "<br><b>hack</b>";
    expect(escapeTelegramHtmlText(hacked)).toBe("&lt;br&gt;&lt;b&gt;hack&lt;/b&gt;");
  });
});

describe("normalizeTelegramNewlines", () => {
  it("converts \\r\\n to \\n", () => {
    expect(normalizeTelegramNewlines("a\r\nb")).toBe("a\nb");
  });

  it("trims trailing spaces per line", () => {
    expect(normalizeTelegramNewlines("a  \nb  ")).toBe("a\nb");
  });

  it("caps 3+ consecutive newlines to 2", () => {
    expect(normalizeTelegramNewlines("a\n\n\nb")).toBe("a\n\nb");
    expect(normalizeTelegramNewlines("x\n\n\n\n\ny")).toBe("x\n\ny");
  });
});

describe("renderTelegramMessage", () => {
  it("structured: renders and escapes segments", () => {
    const r = renderTelegramMessage({
      type: "structured",
      segments: [
        { type: "bold", text: "Title" },
        { type: "plain", text: "Body with <script>hack</script>" },
      ],
      blockSeparator: "\n",
    });
    expect(r.parse_mode).toBe("HTML");
    expect(r.text).toContain("<b>Title</b>");
    expect(r.text).toContain("&lt;script&gt;hack&lt;/script&gt;");
    expect(r.metrics.fallback).toBe(0);
  });

  it("legacy_html: valid HTML passes", () => {
    const r = renderTelegramMessage({
      type: "legacy_html",
      html: '<b>ok</b>\n<a href="https://x.com">link</a>',
    });
    expect(r.parse_mode).toBe("HTML");
    expect(r.text).toContain("<b>ok</b>");
    expect(r.metrics.fallback).toBe(0);
  });

  it("legacy_html: disallowed tag triggers fallback", () => {
    const r = renderTelegramMessage({
      type: "legacy_html",
      html: "<div>bad</div>",
    });
    expect(r.parse_mode).toBe("NONE");
    expect(r.text).toMatch(/^\[HTML_FALLBACK\]/);
    expect(r.metrics.fallback).toBe(1);
  });

  it("legacy_html: double-escaped tags trigger fallback", () => {
    const r = renderTelegramMessage({
      type: "legacy_html",
      html: "&lt;b&gt;double escaped&lt;/b&gt;",
    });
    expect(r.parse_mode).toBe("NONE");
    expect(r.text).toMatch(/^\[HTML_FALLBACK\]/);
    expect(r.metrics.fallback).toBe(1);
  });

  it("legacy_html: br gets sanitized to newline", () => {
    const r = renderTelegramMessage({
      type: "legacy_html",
      html: "<b>test</b><br>line2",
    });
    expect(r.parse_mode).toBe("HTML");
    expect(r.text).not.toMatch(/<br/i);
    expect(r.text).toContain("\n");
  });

  it("legacy_html: 3+ newlines get capped", () => {
    const r = renderTelegramMessage({
      type: "legacy_html",
      html: "a\n\n\nb",
    });
    expect(r.parse_mode).toBe("HTML");
    expect(r.text).not.toMatch(/\n\n\n/);
    expect(r.metrics.max_consecutive_newlines).toBeLessThanOrEqual(2);
  });
});
