/**
 * Plain-text safety for Telegram. No < or > allowed.
 * Used by sendTelegramPlainTextStrict and Radar render_plain_text.
 */

export function containsAngleBrackets(text: string): boolean {
  return text.includes("<") || text.includes(">");
}

export function containsHtmlEscape(text: string): boolean {
  return text.includes("&lt;") || text.includes("&gt;");
}

export function maxConsecutiveNewlines(text: string): number {
  const matches = text.match(/\n+/g);
  if (!matches) {
    return 0;
  }
  return Math.max(...matches.map((m) => m.length));
}

/**
 * Assert text contains no < or >. Throws with tg_plaintext_violation on violation.
 */
export function assertPlainTextSafe(text: string): void {
  const idxL = text.indexOf("<");
  const idxR = text.indexOf(">");
  if (idxL >= 0) {
    const excerpt = text.slice(Math.max(0, idxL - 20), idxL + 30);
    console.error(`tg_plaintext_violation: found="<" excerpt=${JSON.stringify(excerpt)}`);
    throw new Error("tg_plaintext_violation: angle bracket < in plain text");
  }
  if (idxR >= 0) {
    const excerpt = text.slice(Math.max(0, idxR - 20), idxR + 30);
    console.error(`tg_plaintext_violation: found=">" excerpt=${JSON.stringify(excerpt)}`);
    throw new Error("tg_plaintext_violation: angle bracket > in plain text");
  }
}
