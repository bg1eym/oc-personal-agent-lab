import { describe, it, expect, vi, beforeEach, afterEach } from "vitest";
import {
  findRepoRoot,
  assertWorkspace,
  getGitSha,
  loadPkg,
  getNodeVersion,
  getPnpmVersion,
  printFingerprint,
} from "./fingerprint.js";

describe("fingerprint", () => {
  afterEach(() => {
    vi.restoreAllMocks();
  });

  it("findRepoRoot returns root when .radar-root exists", () => {
    const root = findRepoRoot(process.cwd());
    expect(root).toBeTruthy();
    expect(root).toContain("openclaw");
  });

  it("assertWorkspace exits 10 when not in repo", () => {
    vi.spyOn(process, "exit").mockImplementation((code?: number) => {
      throw new Error(`exit(${code})`);
    });
    const consoleSpy = vi.spyOn(console, "error").mockImplementation(() => {});
    expect(() => assertWorkspace("/tmp")).toThrow("exit(10)");
    expect(consoleSpy).toHaveBeenCalledWith(
      expect.stringMatching(/radar_wrong_cwd: expected=.*got=\/tmp/),
    );
    consoleSpy.mockRestore();
  });

  it("getGitSha returns short sha or ?", () => {
    const root = findRepoRoot(process.cwd());
    if (root) {
      const sha = getGitSha(root);
      expect(sha).toMatch(/^[a-f0-9]+$|^\?$/);
    }
  });

  it("loadPkg returns name and version", () => {
    const root = findRepoRoot(process.cwd());
    if (root) {
      const pkg = loadPkg(root);
      expect(pkg.name).toBeTruthy();
      expect(pkg.version).toBeTruthy();
    }
  });

  it("getNodeVersion returns v string", () => {
    expect(getNodeVersion()).toMatch(/^v\d+\.\d+\.\d+/);
  });

  it("printFingerprint outputs radar_fingerprint line", () => {
    const logSpy = vi.spyOn(console, "log").mockImplementation(() => {});
    printFingerprint(process.cwd() + "/runtime/radar/cli.ts");
    expect(logSpy).toHaveBeenCalledWith(
      expect.stringMatching(/^radar_fingerprint: repo=.*pkg=.*git=.*entry=.*node=.*pnpm=/),
    );
    logSpy.mockRestore();
  });
});
