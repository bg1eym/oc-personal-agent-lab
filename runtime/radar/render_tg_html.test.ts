import { describe, it, expect } from "vitest";
import { ITEM_SEP, CAT_SEP, sanitizeBrToNewline } from "./render_tg_html.js";

describe("render_tg_html", () => {
  it("ITEM_SEP and CAT_SEP are blank line", () => {
    expect(ITEM_SEP).toBe("\n\n");
    expect(CAT_SEP).toBe("\n\n");
  });

  it("sanitizeBrToNewline replaces <br> with \\n", () => {
    expect(sanitizeBrToNewline("a<br>b")).toBe("a\nb");
    expect(sanitizeBrToNewline("a<br/>b")).toBe("a\nb");
    expect(sanitizeBrToNewline("a<BR>b")).toBe("a\nb");
  });

  it("sanitizeBrToNewline replaces <br><br> with \\n\\n", () => {
    expect(sanitizeBrToNewline("a<br><br>b")).toBe("a\n\nb");
    expect(sanitizeBrToNewline("a<br/><br/>b")).toBe("a\n\nb");
  });

  it("sanitizeBrToNewline collapses 3+ newlines to 2 (dialect compliant)", () => {
    expect(sanitizeBrToNewline("a<br><br><br>b")).toBe("a\n\nb");
    expect(sanitizeBrToNewline("x<br/><br/><br/><br/>y")).toBe("x\n\ny");
  });

  it("output does not contain <br", () => {
    const inputs = ["<b>x</b><br>y", "a<br/><br/>b", "x<BR />y"];
    for (const input of inputs) {
      const out = sanitizeBrToNewline(input);
      expect(out).not.toContain("<br");
    }
  });
});
