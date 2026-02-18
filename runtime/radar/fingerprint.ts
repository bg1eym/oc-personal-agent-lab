/**
 * Runtime fingerprint for radar CLI. Printed once at startup.
 * Format: radar_fingerprint: repo=<abs_path> pkg=<name>@<version> git=<shortsha> entry=<abs_path> node=<v> pnpm=<v>
 */

import { execSync } from "node:child_process";
import { existsSync, readFileSync } from "node:fs";
import { resolve, dirname } from "node:path";

const SENTINEL = ".radar-root";

export function findRepoRoot(cwd: string = process.cwd()): string | null {
  let dir = resolve(cwd);
  for (;;) {
    if (existsSync(resolve(dir, SENTINEL))) {
      return dir;
    }
    const parent = dirname(dir);
    if (parent === dir) {
      return null;
    }
    dir = parent;
  }
}

export function assertWorkspace(cwd: string = process.cwd()): void {
  const root = findRepoRoot(cwd);
  if (!root) {
    const expected = "directory containing " + SENTINEL;
    console.error(`radar_wrong_cwd: expected=${expected} got=${cwd} hint="cd <repo_root> 再运行"`);
    process.exit(10);
  }
}

export function getGitSha(root: string): string {
  try {
    return execSync("git rev-parse --short HEAD", {
      encoding: "utf-8",
      cwd: root,
    }).trim();
  } catch {
    return "?";
  }
}

export function loadPkg(root: string): { name: string; version: string } {
  try {
    const raw = readFileSync(resolve(root, "package.json"), "utf-8");
    const pkg = JSON.parse(raw) as { name?: string; version?: string };
    return {
      name: pkg.name ?? "?",
      version: pkg.version ?? "?",
    };
  } catch {
    return { name: "?", version: "?" };
  }
}

export function getNodeVersion(): string {
  return process.version;
}

export function getPnpmVersion(): string {
  try {
    const out = execSync("pnpm -v", { encoding: "utf-8" }).trim();
    return out || "?";
  } catch {
    return "?";
  }
}

export function printFingerprint(entryPath: string): void {
  const root = findRepoRoot(process.cwd());
  if (!root) {
    assertWorkspace(process.cwd());
    return;
  }
  const pkg = loadPkg(root);
  const git = getGitSha(root);
  const node = getNodeVersion();
  const pnpm = getPnpmVersion();
  const entry = resolve(entryPath);
  console.log(
    `radar_fingerprint: repo=${root} pkg=${pkg.name}@${pkg.version} git=${git} entry=${entry} node=${node} pnpm=${pnpm}`,
  );
}
