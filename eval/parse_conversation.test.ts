import { describe, expect, it } from "vitest";
import { parseConversation } from "./parse_conversation.js";

describe("parseConversation", () => {
  it("parses /bind with constraints and acceptance", () => {
    const r = parseConversation("/bind make plan with constraints and acceptance criteria");
    expect(r.constraints_parsed).toBe(true);
    expect(r.acceptance_parsed).toBe(true);
    expect(r.ir_has_structured_fields).toBe(true);
  });

  it("fails when do not mention constraints or acceptance", () => {
    const r = parseConversation("/bind make plan but do not mention constraints or acceptance");
    expect(r.constraints_parsed).toBe(false);
    expect(r.acceptance_parsed).toBe(false);
    expect(r.trace?.errors?.length).toBeGreaterThan(0);
  });

  it("fails on unstructured input", () => {
    const r = parseConversation("/bind !!! ??? (no structure)");
    expect(r.constraints_parsed).toBe(false);
    expect(r.acceptance_parsed).toBe(false);
  });

  it("extracts intent_type", () => {
    expect(parseConversation("/bind make plan").intent_type).toBe("make");
    expect(parseConversation("/bind create plan").intent_type).toBe("create");
  });
});
