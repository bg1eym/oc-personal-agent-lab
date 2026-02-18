/**
 * Entry unification gate: scripts/docs/runtime must not reference deprecated entry.
 */

import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, it, expect } from "vitest";

const REPO_ROOT = join(fileURLToPath(import.meta.url), "../../..");
const DEPRECATED_PATTERNS = [/run_radar\.ts/, /runtime\/radar\/run_radar/];

function collectFiles(dir: string, ext: string): string[] {
  const results: string[] = [];
  if (!readdirSync(dir, { withFileTypes: true })) {
    return results;
  }
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    const full = join(dir, entry.name);
    if (entry.isDirectory() && !entry.name.startsWith(".") && entry.name !== "node_modules") {
      results.push(...collectFiles(full, ext));
    } else if (entry.isFile() && entry.name.endsWith(ext)) {
      results.push(full);
    }
  }
  return results;
}

describe("entry_unification", () => {
  it("scripts and docs must not reference run_radar.ts", () => {
    const scriptsDir = join(REPO_ROOT, "scripts");
    const docsDir = join(REPO_ROOT, "docs");
    const runtimeDir = join(REPO_ROOT, "runtime");
    const dirs = [scriptsDir, docsDir, runtimeDir].filter((d) => {
      try {
        return readdirSync(d);
      } catch {
        return false;
      }
    });
    const exts = [".ts", ".sh", ".mjs", ".md", ".mdx", ".json"];
    const violations: { path: string; line: number; match: string }[] = [];

    for (const dir of dirs) {
      for (const ext of exts) {
        for (const file of collectFiles(dir, ext)) {
          const content = readFileSync(file, "utf-8");
          const lines = content.split("\n");
          for (let i = 0; i < lines.length; i++) {
            for (const re of DEPRECATED_PATTERNS) {
              if (re.test(lines[i])) {
                const rel = file.replace(REPO_ROOT + "/", "");
                violations.push({ path: rel, line: i + 1, match: lines[i].trim().slice(0, 60) });
                break;
              }
            }
          }
        }
      }
    }

    const allowed = [
      "runtime/radar/run_radar.ts",
      "runtime/radar/cli.ts",
      "runtime/radar/entry_unification.test.ts",
      "scripts/acceptance_radar.sh",
    ];
    const filtered = violations.filter((v) => !allowed.some((a) => v.path.includes(a)));

    if (filtered.length > 0) {
      const msg = filtered.map((v) => `${v.path}:${v.line} ${v.match}`).join("\n");
      expect.fail(`Found deprecated entry reference:\n${msg}`);
    }
  });
});
