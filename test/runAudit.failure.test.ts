/**
 * runAudit failure test — 注入会抛错的 step，断言 run.json.status=failed、result.md 存在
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

describe("runAudit failure", () => {
  it("on step failure: run.json.status=failed, result.md exists with error summary", async () => {
    const tmp = mkdtempSync(join(tmpdir(), "runAudit-fail-"));
    try {
      const ctx = createRunDir("radar_daily", tmp);

      try {
        await runStep(
          ctx,
          "fetch",
          async () => {
            throw new Error("simulated fetch failure");
          },
          5000,
        );
      } catch {
        /* expected */
      }

      const lastFailed = ctx.runJson.steps.filter((s) => s.status !== "success").pop();
      expect(lastFailed?.name).toBe("fetch");
      expect(lastFailed?.status).toBe("failed");
      expect(lastFailed?.error).toContain("simulated fetch failure");

      const resultContent = failureResultMdTemplate(
        "fetch",
        "simulated fetch failure",
        ctx.runJson.steps,
      );
      writeResultMd(ctx, resultContent);
      finalize(ctx, "failed", 1, "simulated fetch failure");
      closeStreams(ctx);

      const runJson = JSON.parse(readFileSync(join(ctx.runDir, "run.json"), "utf-8"));
      expect(runJson.status).toBe("failed");
      expect(runJson.exit_code).toBe(1);
      expect(runJson.error_summary).toBe("simulated fetch failure");

      const resultPath = join(ctx.runDir, "result.md");
      expect(existsSync(resultPath)).toBe(true);
      const resultMd = readFileSync(resultPath, "utf-8");
      expect(resultMd).toContain("失败点");
      expect(resultMd).toContain("fetch");
      expect(resultMd).toContain("simulated fetch failure");
      expect(resultMd).toContain("建议排查");
    } finally {
      rmSync(tmp, { recursive: true });
    }
  });
});
