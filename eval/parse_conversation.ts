/**
 * Parses /bind-style conversation content into structured IR.
 * No LLM; rule-based extraction only.
 */

import type { ParsedIR, ParsedConstraints, ParsedAcceptance, ParseTrace } from "./types.js";

const BIND_PREFIX = "/bind";
const CONSTRAINT_KEYWORDS = ["constraints", "constraint"];
const ACCEPTANCE_KEYWORDS = ["acceptance", "acceptance criteria", "must have"];

function hasKeyword(text: string, keywords: string[]): boolean {
  const lower = text.toLowerCase();
  return keywords.some((k) => lower.includes(k));
}

/** "do not mention X" negates the presence of X. */
function isNegated(text: string, keyword: string): boolean {
  const lower = text.toLowerCase();
  const idx = lower.indexOf(keyword);
  if (idx < 0) {
    return false;
  }
  const before = lower.slice(Math.max(0, idx - 30), idx);
  return /do not mention|without|skip|omit\s/.test(before) || before.endsWith("don't ");
}

function extractIntentType(text: string): string {
  const trimmed = text.replace(BIND_PREFIX, "").trim();
  if (!trimmed) {
    return "unknown";
  }
  const firstWord = trimmed.split(/\s+/)[0];
  return firstWord || "unknown";
}

/**
 * Parses user content (e.g. /bind message) into structured IR.
 */
export function parseConversation(userContent: string): ParsedIR {
  const trimmed = (userContent ?? "").trim();
  const hasBind = trimmed.toLowerCase().startsWith(BIND_PREFIX);
  const hasConstraints =
    hasKeyword(trimmed, CONSTRAINT_KEYWORDS) &&
    !isNegated(trimmed, "constraints") &&
    !isNegated(trimmed, "constraint");
  const hasAcceptance =
    hasKeyword(trimmed, ACCEPTANCE_KEYWORDS) && !isNegated(trimmed, "acceptance");

  const trace: ParseTrace = { errors: [] };

  // ir_has_structured_fields: must look like a structured /bind command
  const ir_has_structured_fields =
    hasBind && (hasConstraints || hasAcceptance || trimmed.length > BIND_PREFIX.length + 5);

  const constraints_parsed = hasConstraints;
  const acceptance_parsed = hasAcceptance;

  if (!ir_has_structured_fields) {
    trace.errors!.push("ir_has_structured_fields=false: missing /bind or structure");
  }
  if (!constraints_parsed) {
    trace.errors!.push("constraints_parsed=false: no constraints keyword");
  }
  if (!acceptance_parsed) {
    trace.errors!.push("acceptance_parsed=false: no acceptance keyword");
  }

  const constraints: ParsedConstraints | undefined = constraints_parsed
    ? { raw: trimmed }
    : undefined;
  const acceptance: ParsedAcceptance | undefined = acceptance_parsed
    ? { must_have_sections: [], must_include_fields: [] }
    : undefined;

  return {
    ir_has_structured_fields,
    constraints_parsed,
    acceptance_parsed,
    constraints,
    acceptance,
    trace,
    intent_type: extractIntentType(trimmed),
  };
}
