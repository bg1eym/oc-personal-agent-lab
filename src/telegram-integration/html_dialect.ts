/**
 * Telegram HTML dialect linter. Rejects br tag, disallowed tags, and double-escaped tags.
 * TG parse_mode=HTML is NOT browser HTML; br tag is unsupported.
 */

const BR_RE = /<br\s*\/?>/i;
const ESCAPED_TAG_RE = /&lt;(b|br|i|u|a|code|pre)(\s|&gt;)/i;
const TAG_RE = /<\s*([a-zA-Z][a-zA-Z0-9]*)(?:\s|>|\/)/g;

/** TG HTML allowed: b, i, a, code, pre, s, tg-spoiler. No br, div, p, span, etc. */
const TG_HTML_ALLOWED = new Set(["b", "i", "a", "code", "pre", "s", "tg-spoiler"]);

export class TgHtmlDialectError extends Error {
  constructor(
    message: string,
    public readonly code: "TG_HTML_DIALECT_VIOLATION",
    public readonly found?: string,
    public readonly excerpt?: string,
  ) {
    super(message);
    this.name = "TgHtmlDialectError";
  }
}

/** Lint Telegram HTML; throws TgHtmlDialectError on violation. */
export function lintTelegramHtml(html: string): { ok: true } {
  const excerptLen = 40;

  const brMatch = html.match(BR_RE);
  if (brMatch) {
    const idx = html.indexOf(brMatch[0]);
    const start = Math.max(0, idx - excerptLen);
    const end = Math.min(html.length, idx + brMatch[0].length + excerptLen);
    const excerpt = JSON.stringify(html.slice(start, end));
    throw new TgHtmlDialectError(
      `found=${brMatch[0]} - Telegram HTML does not support br tag; use \\n`,
      "TG_HTML_DIALECT_VIOLATION",
      brMatch[0],
      excerpt,
    );
  }

  let m: RegExpExecArray | null;
  TAG_RE.lastIndex = 0;
  while ((m = TAG_RE.exec(html)) !== null) {
    const tag = m[1].toLowerCase();
    if (!TG_HTML_ALLOWED.has(tag)) {
      const idx = m.index;
      const start = Math.max(0, idx - excerptLen);
      const end = Math.min(html.length, idx + m[0].length + excerptLen);
      const excerpt = JSON.stringify(html.slice(start, end));
      throw new TgHtmlDialectError(
        `found=<${tag}> - Telegram HTML only allows b/i/a/code/pre/s/tg-spoiler`,
        "TG_HTML_DIALECT_VIOLATION",
        `<${tag}>`,
        excerpt,
      );
    }
  }

  if (/\n\n\n+/.test(html)) {
    const m = html.match(/\n\n\n+/);
    const match = m?.[0] ?? "\n\n\n";
    const idx = html.indexOf(match);
    const start = Math.max(0, idx - excerptLen);
    const end = Math.min(html.length, idx + match.length + excerptLen);
    const excerpt = JSON.stringify(html.slice(start, end));
    throw new TgHtmlDialectError(
      `consecutive newlines > 2 not allowed (max \\n\\n)`,
      "TG_HTML_DIALECT_VIOLATION",
      match,
      excerpt,
    );
  }

  if (ESCAPED_TAG_RE.test(html)) {
    const m = html.match(ESCAPED_TAG_RE);
    const match = m?.[0] ?? "&lt;...&gt;";
    const idx = html.indexOf(match);
    const start = Math.max(0, idx - excerptLen);
    const end = Math.min(html.length, idx + match.length + excerptLen);
    const excerpt = JSON.stringify(html.slice(start, end));
    throw new TgHtmlDialectError(
      `double-escaped tags (e.g. &lt;b&gt;) indicate wrong encoding`,
      "TG_HTML_DIALECT_VIOLATION",
      match,
      excerpt,
    );
  }

  return { ok: true };
}
