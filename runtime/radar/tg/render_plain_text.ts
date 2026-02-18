/**
 * Radar plain-text renderer. Output must never contain < or >.
 * Use \\n, ==, --, emoji for hierarchy. Links as raw URLs.
 */

import {
  assertPlainTextSafe,
  containsAngleBrackets,
} from "../../../src/telegram-integration/plaintext_safe.js";

export { assertPlainTextSafe, containsAngleBrackets };

const ANGLE_L = "＜";
const ANGLE_R = "＞";

/** Replace angle brackets with full-width to avoid tag-like output. */
export function sanitizeAngleBrackets(text: string): string {
  return text.replace(/</g, ANGLE_L).replace(/>/g, ANGLE_R);
}

const HTML_TAG_RE = /<\s*\/?\s*[a-zA-Z][^>]*>/g;
const BR_RE = new RegExp("<" + "br" + "\\s*\\/?>", "gi");

/**
 * Convert HTML to plain text. Strips tags, extracts link URLs.
 * Sanitizes remaining < > in content to full-width.
 */
export function htmlToPlainText(html: string): string {
  let out = html;
  out = out.replace(BR_RE, "\n");
  const anchorRe = new RegExp(
    "<" + "a" + "\\s+href=[\"']([^\"']+)[\"'][^>]*>([^<]*)<" + "/" + "a" + ">",
    "gi",
  );
  out = out.replace(anchorRe, (_m, href: string, text: string) => {
    const t = (text ?? "").trim();
    return t ? `${t} ${href}` : href;
  });
  out = out.replace(HTML_TAG_RE, " ");
  out = out
    .replace(/&lt;/g, ANGLE_L)
    .replace(/&gt;/g, ANGLE_R)
    .replace(/&amp;/g, "&")
    .replace(/&quot;/g, '"');
  out = out.replace(/\s+/g, " ").replace(/\n\s+/g, "\n").trim();
  out = out.replace(/\n{3,}/g, "\n\n");
  return sanitizeAngleBrackets(out);
}

export type PlaceholderDemoOptions = {
  demoBadHtml?: boolean;
  demoBadNewlines?: boolean;
  demoNonAiItem?: boolean;
  demoBadFormat?: boolean;
};

/** Render placeholder radar body (when core unavailable). Contract-compliant structure. */
export function renderPlaceholderRadarText(runId?: string, opts?: PlaceholderDemoOptions): string {
  const rid = runId ?? `${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 8)}`;
  const today = new Date().toISOString().slice(0, 10);

  let body = [
    `📋 Radar ${today}`,
    `run_id: ${rid}`,
    "总条数: 1 | 去重: 1",
    "",
    "🟦 事实",
    "",
    "Mainstream Media（1条）",
    "",
    "OpenAI 发布新模型",
    "Source: Example",
    "Summary: 示例 AI 模型更新摘要。",
    "https://example.com/ai-update",
    "",
  ].join("\n");

  if (opts?.demoBadHtml) {
    body = body.replace("OpenAI 发布新模型", "<b>OpenAI</b> 发布新模型");
  }
  if (opts?.demoBadNewlines) {
    body = body.replace("\n\n", "\n\n\n\n");
  }
  if (opts?.demoBadFormat) {
    body = `📋 Radar ${today} run_id: ${rid} 总条数: 1 | 去重: 1 🟦 事实 Mainstream Media（1条） OpenAI 发布新模型 Source: Example Summary: 示例 https://example.com/ai-update`;
  }
  if (opts?.demoNonAiItem) {
    body = [
      `📋 Radar ${today}`,
      `run_id: ${rid}`,
      "总条数: 2 | 去重: 2",
      "",
      "🟦 事实",
      "",
      "Mainstream Media（2条）",
      "",
      "OpenAI 发布新模型",
      "Source: Example",
      "Summary: 示例 AI 模型更新摘要。",
      "https://example.com/ai-update",
      "",
      "Gaza conflict: hostages released",
      "Source: Reuters",
      "Summary: 人质释放相关报道。",
      "https://example.com/gaza",
      "",
    ].join("\n");
  }

  return body;
}

/** Render probe message (plain text only). */
export function renderProbePlainText(): string {
  return "📋 Radar probe\nhttps://example.com";
}
