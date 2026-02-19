/**
 * runAudit contract test — 断言 run.json 包含必填字段
 */

import { existsSync, readFileSync } from "node:fs";
import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import {
  appendStep,
  closeStreams,
  createRunDir,
  finalize,
  writeResultMd,
} from "../src/lib/runAudit.js";

describe("runAudit contract", () => {
  it("creates run dir with run.json containing required fields", () => {
    const tmp = mkdtempSync(join(tmpdir(), "runAudit-"));
    try {
      const ctx = createRunDir("radar_daily", tmp);

      expect(existsSync(ctx.runDir)).toBe(true);
      expect(existsSync(join(ctx.runDir, "run.json"))).toBe(true);
      expect(existsSync(ctx.stdoutPath)).toBe(true);
      expect(existsSync(ctx.stderrPath)).toBe(true);

      const runJson = JSON.parse(readFileSync(join(ctx.runDir, "run.json"), "utf-8"));

      expect(runJson.task_id).toBe("radar_daily");
      expect(typeof runJson.run_id).toBe("string");
      expect(runJson.run_id.length).toBeGreaterThan(0);
      expect(typeof runJson.start_ts).toBe("string");
      expect(runJson.status).toBe("success");
      expect(Array.isArray(runJson.steps)).toBe(true);
      expect(typeof runJson.exit_code).toBe("number");
      expect(typeof runJson.error_summary).toBe("string");
      expect(runJson.outputs).toBeDefined();
      expect(typeof runJson.outputs.result_md_path).toBe("string");

      appendStep(ctx, {
        name: "test_step",
        status: "success",
        start_ts: new Date().toISOString(),
        end_ts: new Date().toISOString(),
        duration_ms: 10,
      });

      writeResultMd(ctx, "# Success\n\nReport body.");
      finalize(ctx, "success", 0, "");
      closeStreams(ctx);

      const runJson2 = JSON.parse(readFileSync(join(ctx.runDir, "run.json"), "utf-8"));
      expect(runJson2.steps).toHaveLength(1);
      expect(runJson2.steps[0].name).toBe("test_step");
      expect(runJson2.end_ts).toBeDefined();
      expect(runJson2.duration_ms).toBeGreaterThanOrEqual(0);
    } finally {
      rmSync(tmp, { recursive: true });
    }
  });
});
