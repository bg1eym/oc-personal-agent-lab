/**
 * Telegram HTML formatting helpers. Use \\n for line breaks; never br tag.
 * TG parse_mode=HTML rejects br tag.
 */

export const NL = "\n";
export const NNL = "\n\n";

/** Join lines with single newline. */
export function lines(arr: string[]): string {
  return arr.join(NL);
}

/** Join blocks with blank line. */
export function blocks(arr: string[]): string {
  return arr.join(NNL);
}
