/**
 * Meta test: ensures no direct .sendMessage( outside send_unified.ts.
 * All TG text sends MUST go through sendTelegramMessage (single exit).
 */

import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, it, expect } from "vitest";

const REPO_ROOT = join(fileURLToPath(import.meta.url), "..", "..");
const SRC = join(REPO_ROOT, "src");
const RUNTIME = join(REPO_ROOT, "runtime");

/** Only send_unified.ts may contain .sendMessage( (it uses fetch, not grammy; no sendFn). */
const SEND_MESSAGE_PATTERN = /(?:^|[^\w])\.sendMessage\s*\(/;
const SEND_MESSAGE_DRAFT_PATTERN = /sendMessageDraft\s*\(/;

function collectTsFiles(dir: string): string[] {
  const files: string[] = [];
  try {
    for (const entry of readdirSync(dir, { withFileTypes: true })) {
      const full = join(dir, entry.name);
      if (entry.isDirectory() && !entry.name.startsWith(".") && entry.name !== "node_modules") {
        files.push(...collectTsFiles(full));
      } else if (entry.isFile() && (entry.name.endsWith(".ts") || entry.name.endsWith(".tsx"))) {
        if (!entry.name.endsWith(".test.ts") && !entry.name.endsWith(".meta.test.ts")) {
          files.push(full);
        }
      }
    }
  } catch {
    /* dir may not exist */
  }
  return files;
}

describe("TG send meta: no .sendMessage( except in send_unified.ts", () => {
  it("no file in src/ or runtime/ uses .sendMessage except send_unified.ts", () => {
    const files = [...collectTsFiles(SRC), ...collectTsFiles(RUNTIME)];
    const violations: { file: string }[] = [];

    for (const file of files) {
      if (file.endsWith("send_unified.ts")) {
        continue;
      }
      const content = readFileSync(file, "utf-8");
      if (SEND_MESSAGE_PATTERN.test(content) && !SEND_MESSAGE_DRAFT_PATTERN.test(content)) {
        violations.push({ file });
      }
    }

    expect(violations).toEqual([]);
  });
});
