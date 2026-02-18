/**
 * Structural regression: no br tag literal in runtime TS files (excluding *.test.ts).
 * TG parse_mode=HTML rejects br tag; any literal would cause 400 or raw display.
 */

import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, it, expect } from "vitest";

const RUNTIME_ROOT = join(fileURLToPath(import.meta.url), "../..");
const BR_PATTERN = /<br/i;
const ESCAPED_BR_PATTERN = /&lt;br/i;

function collectTsFiles(dir: string): { path: string; content: string; lines: string[] }[] {
  const results: { path: string; content: string; lines: string[] }[] = [];
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    const full = join(dir, entry.name);
    if (entry.isDirectory() && !entry.name.startsWith(".") && entry.name !== "node_modules") {
      results.push(...collectTsFiles(full));
    } else if (entry.isFile() && entry.name.endsWith(".ts") && !entry.name.endsWith(".test.ts")) {
      const content = readFileSync(full, "utf-8");
      const lines = content.split("\n");
      results.push({ path: full, content, lines });
    }
  }
  return results;
}

function findViolations(file: {
  path: string;
  content: string;
  lines: string[];
}): { line: number; match: string }[] {
  const violations: { line: number; match: string }[] = [];
  for (let i = 0; i < file.lines.length; i++) {
    const line = file.lines[i];
    if (line.includes("RADAR_TG_FORCE_BAD_BR")) {
      continue;
    }
    const brMatch = line.match(BR_PATTERN);
    if (brMatch) {
      violations.push({ line: i + 1, match: brMatch[0] ?? "<br" });
    }
    const escapedMatch = line.match(ESCAPED_BR_PATTERN);
    if (escapedMatch) {
      violations.push({ line: i + 1, match: escapedMatch[0] ?? "&lt;br" });
    }
  }
  return violations;
}

describe("no_br_literal_runtime", () => {
  it("runtime/**/*.ts (excl *.test.ts) must not contain <br or &lt;br literal", () => {
    const files = collectTsFiles(RUNTIME_ROOT);
    const allViolations: { path: string; line: number; match: string }[] = [];

    for (const file of files) {
      const relPath = file.path.replace(RUNTIME_ROOT + "/", "runtime/");
      const violations = findViolations(file);
      for (const v of violations) {
        allViolations.push({ path: relPath, line: v.line, match: v.match });
      }
    }

    if (allViolations.length > 0) {
      const msg = allViolations.map((v) => `${v.path}:${v.line} contains "${v.match}"`).join("\n");
      expect.fail(`Found <br literal in runtime (TG parse_mode=HTML rejects it):\n${msg}`);
    }
  });
});
