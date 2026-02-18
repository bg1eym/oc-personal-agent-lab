/**
 * Meta test: ensures no direct TG send patterns exist outside send_tg.ts.
 * The radar runtime must use sendTgPlainText (via send_unified) as the ONLY Telegram send entry.
 * Gate 2: no <b>/<i>/<a/<br in radar TG send path (plain text only).
 */

import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, it, expect } from "vitest";

const RUNTIME_RADAR = join(fileURLToPath(import.meta.url), "../..");
const ALLOWED_SENDER = "send_tg.ts";

const FORBIDDEN_PATTERNS = [
  /api\.telegram\.org/,
  /sendMessage\s*\(/,
  /\.sendMessage\s*\(/,
  /fetch\s*\(\s*[`'"].*telegram/,
] as const;

/** Patterns that must not appear in radar TG send path (plain text contract). */
const PLAINTEXT_FORBIDDEN = [
  /<b>/i,
  /<\/b>/i,
  /<i>/i,
  /<\/i>/i,
  /<a\s/i,
  /<\/a>/i,
  /<br\s/i,
  /<br>/i,
];

function collectTsFiles(dir: string, excludeTests = true): string[] {
  const files: string[] = [];
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    const full = join(dir, entry.name);
    if (entry.isDirectory() && !entry.name.startsWith(".") && entry.name !== "node_modules") {
      files.push(...collectTsFiles(full, excludeTests));
    } else if (entry.isFile() && (entry.name.endsWith(".ts") || entry.name.endsWith(".tsx"))) {
      if (
        excludeTests &&
        (entry.name.endsWith(".test.ts") || entry.name.endsWith(".meta.test.ts"))
      ) {
        continue;
      }
      files.push(full);
    }
  }
  return files;
}

/** Radar TG send path: run_radar, cli, send_tg, render_plain_text. */
function getRadarTgSendPathFiles(): string[] {
  const base = join(RUNTIME_RADAR, "..", "..");
  const radarFiles = collectTsFiles(RUNTIME_RADAR).filter(
    (f) =>
      f.includes("run_radar") ||
      f.includes("cli.ts") ||
      f.includes("send_tg") ||
      f.includes("render_plain_text"),
  );
  return radarFiles;
}

describe("radar TG send meta test", () => {
  it("no file in runtime/radar except send_tg.ts contains forbidden TG send patterns", () => {
    const files = collectTsFiles(RUNTIME_RADAR);
    const violations: { file: string; pattern: string }[] = [];

    for (const file of files) {
      const basename = file.split(/[/\\]/).pop() ?? "";
      if (basename === ALLOWED_SENDER) {
        continue;
      }
      const content = readFileSync(file, "utf-8");
      for (const re of FORBIDDEN_PATTERNS) {
        if (re.test(content)) {
          violations.push({ file, pattern: String(re) });
        }
      }
    }

    expect(violations).toEqual([]);
  });

  it("radar TG send path has no <b>/<i>/<a/<br literals (plain text only)", () => {
    const files = getRadarTgSendPathFiles();
    const violations: { file: string; pattern: string }[] = [];

    for (const file of files) {
      const content = readFileSync(file, "utf-8");
      for (const re of PLAINTEXT_FORBIDDEN) {
        if (re.test(content)) {
          violations.push({ file, pattern: String(re) });
        }
      }
    }

    expect(violations).toEqual([]);
  });
});
