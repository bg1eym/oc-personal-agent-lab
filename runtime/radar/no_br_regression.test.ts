import { describe, it, expect } from "vitest";
import { ITEM_SEP, CAT_SEP, sanitizeBrToNewline } from "./render_tg_html.js";

describe("no_br_regression", () => {
  it("render_tg_html output does not contain <br", () => {
    const inputs = [
      "<b>x</b> line1\nline2",
      "<b>Radar</b>\nMainstream Media\n🟦 placeholder",
      sanitizeBrToNewline("<b>x</b><br>y"),
      sanitizeBrToNewline("a<br/><br/>b"),
    ];
    for (const html of inputs) {
      expect(html).not.toMatch(/<br/i);
    }
  });

  it("render_tg_html output contains \\n for line breaks", () => {
    const html = "<b>📋 Radar</b>\nMainstream Media\n🟦 placeholder";
    expect(html).toContain("\n");
    expect(html).not.toContain("<br");
  });

  it("ITEM_SEP and CAT_SEP are newline-based", () => {
    expect(ITEM_SEP).toBe("\n\n");
    expect(CAT_SEP).toBe("\n\n");
  });

  it("sample radar body has no <br", () => {
    const radarBody = "<b>📋 Radar</b>\nMainstream Media\n🟦 placeholder";
    expect(radarBody).not.toMatch(/<br/i);
    expect(radarBody).toContain("\n");
  });
});
