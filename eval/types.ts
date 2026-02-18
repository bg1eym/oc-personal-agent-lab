/**
 * Types for eval IR, parse results, and failure records.
 * Failure-to-Golden: minimal, desensitized records only.
 */

export interface ParsedConstraints {
  /** Raw parsed object; structure depends on parser. */
  [key: string]: unknown;
}

export interface ParsedAcceptance {
  must_have_sections?: string[];
  must_include_fields?: string[];
  [key: string]: unknown;
}

export interface ParseTrace {
  errors?: string[];
  [key: string]: unknown;
}

export interface ParsedIR {
  ir_has_structured_fields: boolean;
  constraints_parsed: boolean;
  acceptance_parsed: boolean;
  constraints?: ParsedConstraints;
  acceptance?: ParsedAcceptance;
  trace?: ParseTrace;
  intent_type?: string;
}

export interface FailureRecord {
  recorded_at_utc: string;
  task_id: string;
  source_message_id: string;
  source_ts: number;
  user_content: string;
  intent_type?: string;
  constraints?: ParsedConstraints;
  acceptance?: ParsedAcceptance;
  failure_reasons: string[];
}

export interface EvalSample {
  message_id?: string;
  ts?: number;
  user_content: string;
  task_id?: string;
  /** Path to report.md for section/field checks; optional. */
  report_path?: string;
}

export interface EvalResult {
  sample_index: number;
  message_id?: string;
  success: boolean;
  failure_reasons?: string[];
  parsed?: ParsedIR;
}

export interface EvalReport {
  run_at: string;
  total: number;
  passed: number;
  failed: number;
  failure_count: number;
  results: EvalResult[];
}

export interface FailuresBaseline {
  failure_count: number;
  constraints_fail_rate: number;
  acceptance_fail_rate: number;
  recorded_at: string;
}
