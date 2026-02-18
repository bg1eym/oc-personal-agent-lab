import { describe, it, expect } from "vitest";
import { lintTelegramHtml, TgHtmlDialectError } from "./html_dialect.js";

describe("lintTelegramHtml", () => {
  it("rejects <br>", () => {
    expect(() => lintTelegramHtml("a<br>b")).toThrow(TgHtmlDialectError);
  });

  it("rejects <BR/>", () => {
    expect(() => lintTelegramHtml("x<BR/>y")).toThrow(TgHtmlDialectError);
  });

  it("rejects <br />", () => {
    expect(() => lintTelegramHtml("x<br />y")).toThrow(TgHtmlDialectError);
  });

  it("rejects &lt;br&gt; double-escaped", () => {
    expect(() => lintTelegramHtml("line1&lt;br&gt;line2")).toThrow(TgHtmlDialectError);
  });

  it("rejects &lt;b&gt; double-escaped", () => {
    expect(() => lintTelegramHtml("&lt;b&gt;double escaped&lt;/b&gt;")).toThrow(TgHtmlDialectError);
  });

  it("allows valid HTML with newlines", () => {
    const result = lintTelegramHtml('<b>ok</b>\n<a href="https://example.com">x</a>');
    expect(result).toEqual({ ok: true });
  });

  it("allows bold and link only", () => {
    const result = lintTelegramHtml('<b>bold</b> <a href="u">link</a>');
    expect(result).toEqual({ ok: true });
  });

  it("rejects more than 2 consecutive newlines", () => {
    expect(() => lintTelegramHtml("a\n\n\nb")).toThrow(TgHtmlDialectError);
  });

  it("allows exactly 2 newlines", () => {
    const result = lintTelegramHtml("a\n\nb");
    expect(result).toEqual({ ok: true });
  });

  it("rejects <span>", () => {
    expect(() => lintTelegramHtml("<span>bad</span>")).toThrow(TgHtmlDialectError);
  });

  it("rejects <p>", () => {
    expect(() => lintTelegramHtml("<p>bad</p>")).toThrow(TgHtmlDialectError);
  });

  it("rejects <strong> (use <b> only)", () => {
    expect(() => lintTelegramHtml("<strong>x</strong>")).toThrow(TgHtmlDialectError);
  });
});
