# Telegram HTML Dialect

## Why This Matters

Telegram's `parse_mode=HTML` is **not** browser HTML. It is a restricted subset. Common browser tags like `<br>`, `<p>`, `<div>`, `<span>` are **unsupported** and cause the Bot API to reject messages with:

```
Bad Request: can't parse entities: Unsupported start tag "br" at byte offset 14
```

**Never inject untrusted HTML.** Titles, summaries, source names, and any external text must be treated as plain text and HTML-escaped before inclusion. Use the renderer pipeline + fallback.

## Rules

- **Line breaks**: Use `\n` (never `<br>`).
- **Blank lines**: Use `\n\n` (max 2 consecutive newlines).
- **Allowed tags**: `b`, `i`, `a`, `code`, `pre` only.
- **Forbidden**: `<br>`, `<div>`, `<p>`, `<span>`, `<strong>`, and any tag not in the allowed list.
- **Double-escaping**: `&lt;b&gt;` etc. indicate wrong encoding; triggers fallback.

## Rendering Pipeline

1. **`renderTelegramMessage()`** in `runtime/integrations/telegram/renderer.ts` is the single entry for TG-safe output.
2. **`escapeTelegramHtmlText()`** escapes `&`, `<`, `>`, `"` for any untrusted text.
3. **`normalizeTelegramNewlines()`** caps consecutive newlines to 2.
4. **Lint** runs on final output. If it fails → **fallback** to `parse_mode=NONE` with `[HTML_FALLBACK]` prefix so the message still delivers.

## How We Prevent Regressions

1. **Lint** in `runtime/integrations/telegram/html_dialect.ts` detects disallowed tags, double-escaped tags, and excessive newlines.
2. **Fallback** (not exit): on lint failure, we send plain text with `[HTML_FALLBACK]` prefix instead of failing.
3. **Payload preview**: `out/tg_payload_preview.txt` is written on every send (including dry-run) for inspection.
4. **Acceptance script** (`scripts/acceptance_radar.sh`) asserts preview constraints and fallback behavior.

## Avoid Copying Browser HTML

When building Telegram messages, do not copy HTML from web templates or rich-text editors. Use `\n` for line breaks and the allowed tags only. See `runtime/integrations/telegram/format.ts` for helpers (`lines()`, `blocks()`).
