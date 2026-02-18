/**
 * Telegram-safe rendering pipeline. Never inject untrusted HTML.
 * All external text MUST go through escapeTelegramHtmlText.
 * Use renderTelegramMessage for final payload; fallback to parse_mode=NONE on lint failure.
 */

import { lintTelegramHtml, TgHtmlDialectError } from "./html_dialect.js";

/** Escape &, <, >, " for safe inclusion in TG HTML. */
export function escapeTelegramHtmlText(text: string): string {
  return text
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}

/** Normalize newlines: \\r\\n -> \\n, trim trailing spaces per line, cap \\n{3,} to \\n\\n. */
export function normalizeTelegramNewlines(text: string): string {
  let out = text.replace(/\r\n/g, "\n").replace(/\r/g, "\n");
  out = out
    .split("\n")
    .map((line) => line.replace(/\s+$/, ""))
    .join("\n");
  out = out.replace(/\n{3,}/g, "\n\n");
  return out;
}

export type TgSegment =
  | { type: "plain"; text: string }
  | { type: "bold"; text: string }
  | { type: "italic"; text: string }
  | { type: "link"; text: string; href: string }
  | { type: "code"; text: string }
  | { type: "pre"; text: string };

export type StructuredRadarMessage =
  | { type: "structured"; segments: TgSegment[]; blockSeparator?: string }
  | { type: "legacy_html"; html: string }
  | { type: "plain"; text: string };

export type RenderTelegramResult = {
  parse_mode: "HTML" | "NONE";
  text: string;
  metrics: {
    max_consecutive_newlines: number;
    used_parse_mode: "HTML" | "NONE";
    fallback: 0 | 1;
  };
};

function countMaxConsecutiveNewlines(text: string): number {
  const matches = text.match(/\n+/g);
  if (!matches) {
    return 0;
  }
  return Math.max(...matches.map((m) => m.length));
}

function renderStructured(segments: TgSegment[], blockSeparator: string): string {
  const sep = blockSeparator ?? "\n";
  return segments
    .map((s) => {
      const escaped = escapeTelegramHtmlText(s.text);
      switch (s.type) {
        case "plain":
          return escaped;
        case "bold":
          return `<b>${escaped}</b>`;
        case "italic":
          return `<i>${escaped}</i>`;
        case "link":
          const hrefEscaped = escapeTelegramHtmlText(s.href);
          return `<a href="${hrefEscaped}">${escaped}</a>`;
        case "code":
          return `<code>${escaped}</code>`;
        case "pre":
          return `<pre>${escaped}</pre>`;
        default:
          return escaped;
      }
    })
    .join(sep);
}

/** Strip HTML tags and return plain text (for fallback). */
function stripTagsAndEscape(html: string): string {
  const stripped = html
    .replace(/<[^>]+>/g, " ")
    .replace(/\s+/g, " ")
    .trim();
  return escapeTelegramHtmlText(stripped);
}

/** Sanitize br tags to newlines (for legacy_html path). */
function sanitizeBrToNewline(html: string): string {
  const BR = /<br\s*\/?>/gi;
  let out = html.replace(BR, "\n");
  out = out.replace(/\n{3,}/g, "\n\n");
  return out;
}

/**
 * Render a message to TG-safe text. Uses trusted templates only; external text is escaped.
 * On lint failure, falls back to parse_mode=NONE with [HTML_FALLBACK] prefix.
 */
export function renderTelegramMessage(model: StructuredRadarMessage): RenderTelegramResult {
  let text: string;
  let parseMode: "HTML" | "NONE" = "HTML";
  let fallback: 0 | 1 = 0;

  if (model.type === "plain") {
    text = normalizeTelegramNewlines(model.text);
    parseMode = "NONE";
  } else if (model.type === "structured") {
    text = renderStructured(model.segments, model.blockSeparator ?? "\n");
    text = normalizeTelegramNewlines(text);
  } else {
    // legacy_html: sanitize br, normalize newlines, then lint
    text = sanitizeBrToNewline(model.html);
    text = normalizeTelegramNewlines(text);
    try {
      lintTelegramHtml(text);
    } catch (err) {
      if (err instanceof TgHtmlDialectError) {
        text = "[HTML_FALLBACK] " + stripTagsAndEscape(model.html);
        parseMode = "NONE";
        fallback = 1;
      } else {
        throw err;
      }
    }
  }

  const maxNewlines = countMaxConsecutiveNewlines(text);
  return {
    parse_mode: parseMode,
    text,
    metrics: {
      max_consecutive_newlines: maxNewlines,
      used_parse_mode: parseMode,
      fallback,
    },
  };
}
