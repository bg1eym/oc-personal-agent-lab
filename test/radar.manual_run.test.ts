/**
 * radar manual run test — 模拟 radar:run 核心逻辑，断言 artifacts 结构完整
 */

import { existsSync, readFileSync } from "node:fs";
import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import {
  closeStreams,
  createRunDir,
  failureResultMdTemplate,
  finalize,
  runStep,
  writeResultMd,
} from "../src/lib/runAudit.js";

describe("radar manual run", () => {
  it("produces complete artifact structure on success", async () => {
    const tmp = mkdtempSync(join(tmpdir(), "radar-run-"));
    try {
      const ctx = createRunDir("radar_daily", tmp);

      await runStep(ctx, "mock_fetch", async () => "ok", 1000);
      await runStep(ctx, "mock_render", async () => "report body", 1000);

      writeResultMd(ctx, "# Radar Run 成功\n\nreport body");
      finalize(ctx, "success", 0, "");
      closeStreams(ctx);

      const runDir = ctx.runDir;
      expect(existsSync(join(runDir, "run.json"))).toBe(true);
      expect(existsSync(join(runDir, "stdout.log"))).toBe(true);
      expect(existsSync(join(runDir, "stderr.log"))).toBe(true);
      expect(existsSync(join(runDir, "result.md"))).toBe(true);

      const runJson = JSON.parse(readFileSync(join(runDir, "run.json"), "utf-8"));
      expect(runJson.task_id).toBe("radar_daily");
      expect(runJson.status).toBe("success");
      expect(runJson.steps).toHaveLength(2);
      expect(runJson.outputs.result_md_path).toContain("result.md");

      const resultMd = readFileSync(join(runDir, "result.md"), "utf-8");
      expect(resultMd).toContain("report body");
    } finally {
      rmSync(tmp, { recursive: true });
    }
  });

  it("produces result.md on failure", async () => {
    const tmp = mkdtempSync(join(tmpdir(), "radar-fail-"));
    try {
      const ctx = createRunDir("radar_daily", tmp);

      await runStep(
        ctx,
        "fetch",
        async () => {
          throw new Error("MOCK_FAIL: simulated fetch failure");
        },
        1000,
      ).catch(() => {});

      const resultContent = failureResultMdTemplate(
        "fetch",
        "MOCK_FAIL: simulated fetch failure",
        ctx.runJson.steps,
      );
      writeResultMd(ctx, resultContent);
      finalize(ctx, "failed", 1, "MOCK_FAIL: simulated fetch failure");
      closeStreams(ctx);

      expect(existsSync(join(ctx.runDir, "result.md"))).toBe(true);
      const resultMd = readFileSync(join(ctx.runDir, "result.md"), "utf-8");
      expect(resultMd).toContain("失败点");
      expect(resultMd).toContain("MOCK_FAIL");
    } finally {
      rmSync(tmp, { recursive: true });
    }
  });
});
