/**
 * Telegram HTML renderer for radar. Uses \\n for newlines; no br tag, p, div, etc.
 * TG HTML only allows: b/strong/i/em/u/ins/s/strike/del/a/code/pre.
 */

import { NNL, NL } from "../integrations/telegram/index.js";

/** Separator between items. Blank line for URL non-stick. */
export const ITEM_SEP = NNL;

/** Separator between categories. */
export const CAT_SEP = NNL;

const BR_TAG = new RegExp("<" + "br" + "\\s*\\/?>", "gi");

/** Replace br tag variants with newlines. TG API rejects br tag. */
export function sanitizeBrToNewline(html: string): string {
  let out = html
    .replace(new RegExp(BR_TAG.source + "\\s*" + BR_TAG.source, "gi"), NNL)
    .replace(BR_TAG, NL);
  // Collapse 3+ consecutive newlines to 2 (TG dialect allows max \n\n)
  out = out.replace(/\n{3,}/g, NNL);
  return out;
}
