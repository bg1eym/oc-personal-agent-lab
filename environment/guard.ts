/**
 * Hard-rules enforcement guard v2 — Immutable E2E Contract.
 *
 * Loads HARD_RULES.json and enforces all invariants globally.
 * If immutable=true, no runtime override or CLI flag may disable enforcement.
 *
 * Every acceptance script, radar CLI entrypoint, and TG send path MUST call
 * guardOrExit() before doing real work.
 */

import { existsSync, readFileSync } from "node:fs";
import { resolve } from "node:path";

// ── Types ───────────────────────────────────────────────────────────

export type HardRules = {
  version: string;
  mode: "STRICT" | "PERMISSIVE";
  immutable: boolean;
  require_full_pipeline: boolean;
  require_provenance_chain: boolean;
  require_tg_readback_layout: boolean;
  require_audit_logs: boolean;
  require_render_manifest: boolean;
  enforcement_mode: "STRICT" | "PERMISSIVE";
  forbidden_env_prefixes: string[];
  forbidden_env_exact: string[];
  require_real_tg_for_pass: boolean;
  require_schedule_in_same_run: boolean;
  require_render_called: boolean;
  require_send_called: boolean;
  require_readback_called: boolean;
  layout_input_source_required: string;
  exit_codes: { BLOCKED: number; FAIL: number; PASS: number };
  evidence_root_dir: string;
  evidence_kind: string;
  freshness_window_seconds: number;
  forbid_placeholder_sources: string[];
  anti_cheat: {
    max_single_item_placeholder: boolean;
    forbidden_domains: string[];
    forbidden_title_keywords: string[];
    require_item_count_consistency: boolean;
    require_pipeline_run_id_match: boolean;
    require_evidence_freshness: boolean;
  };
  render_manifest_required_fields: string[];
  required_provenance_fields: string[];
  required_audit_files: string[];
  ledger_paths: {
    iteration_ledger: string;
    failure_memory: string;
  };
};

export type GuardStatus = {
  ok: boolean;
  code: "PASS" | "BLOCKED" | "FAIL";
  exitCode: number;
  reason?: string;
  forbiddenVars?: string[];
};

export type GuardOpts = {
  mode?: "STRICT" | "PERMISSIVE";
  needToken?: boolean;
  forbidMock?: boolean;
  repoRoot?: string;
};

// ── Loader ──────────────────────────────────────────────────────────

let _cached: HardRules | null = null;
let _cachedRoot: string | null = null;

function findRepoRoot(startDir?: string): string {
  let dir = startDir ?? process.cwd();
  for (let i = 0; i < 10; i++) {
    try {
      readFileSync(resolve(dir, "environment", "HARD_RULES.json"), "utf-8");
      return dir;
    } catch {
      const parent = resolve(dir, "..");
      if (parent === dir) {
        break;
      }
      dir = parent;
    }
  }
  return startDir ?? process.cwd();
}

export function loadHardRules(repoRoot?: string): HardRules {
  const root = repoRoot ?? findRepoRoot();
  if (_cached && _cachedRoot === root) {
    return _cached;
  }

  const configPath = resolve(root, "environment", "HARD_RULES.json");
  let raw: string;
  try {
    raw = readFileSync(configPath, "utf-8");
  } catch {
    console.error(`HARD_RULES MISSING: ${configPath}`);
    console.error("Cannot enforce hard rules — config file not found. Exiting.");
    process.exit(1);
  }

  let parsed: HardRules;
  try {
    parsed = JSON.parse(raw) as HardRules;
  } catch {
    console.error(`HARD_RULES INVALID JSON: ${configPath}`);
    process.exit(1);
  }

  if (!parsed.version || !parsed.mode) {
    console.error("HARD_RULES SCHEMA ERROR: missing version or mode");
    process.exit(1);
  }
  if (!parsed.exit_codes || typeof parsed.exit_codes.BLOCKED !== "number") {
    console.error("HARD_RULES SCHEMA ERROR: missing or invalid exit_codes");
    process.exit(1);
  }

  _cached = parsed;
  _cachedRoot = root;
  return parsed;
}

/** Clear cached rules (for testing). */
export function _resetCache(): void {
  _cached = null;
  _cachedRoot = null;
}

export function resolveFromRoot(relPath: string, repoRoot?: string): string {
  const root = repoRoot ?? _cachedRoot ?? findRepoRoot();
  return resolve(root, relPath);
}

// ── Immutability assertions ─────────────────────────────────────────

/** Verify HARD_RULES.json is loaded and present. Exits 1 if not. */
export function assertHardRulesLoaded(repoRoot?: string): HardRules {
  return loadHardRules(repoRoot);
}

/** Verify immutable mode is active. If immutable=true, no overrides permitted. */
export function assertImmutableMode(repoRoot?: string): void {
  const rules = loadHardRules(repoRoot);
  if (!rules.immutable) {
    console.error("HARD_RULES: immutable=false — contract not enforced. Exiting.");
    process.exit(rules.exit_codes.FAIL);
  }
}

// ── Guard ───────────────────────────────────────────────────────────

export function guardOrExit(opts: GuardOpts = {}): GuardStatus {
  const rules = loadHardRules(opts.repoRoot);

  // Immutable mode: ignore any attempt to weaken via opts
  const mode = rules.immutable ? rules.mode : (opts.mode ?? rules.mode);
  const needToken = rules.immutable
    ? rules.require_real_tg_for_pass
    : (opts.needToken ?? rules.require_real_tg_for_pass);
  const forbidMock = rules.immutable ? true : (opts.forbidMock ?? true);

  console.log(`HARD_RULES version=${rules.version} mode=${mode} immutable=${rules.immutable}`);

  if (forbidMock) {
    let forbidden = detectForbiddenEnv(rules);
    if (needToken) {
      const testOnly = (rules as { test_only_env_vars?: string[] }).test_only_env_vars ?? [];
      for (const key of testOnly) {
        if (process.env[key]?.trim()) {
          forbidden = [...forbidden, key];
        }
      }
    }
    if (forbidden.length > 0) {
      const msg = `BLOCKED: FORBIDDEN_ENV — ${forbidden.join(", ")}`;
      console.error(msg);
      console.error("NOT_DONE");
      if (mode === "STRICT") {
        process.exit(rules.exit_codes.BLOCKED);
      }
      return {
        ok: false,
        code: "BLOCKED",
        exitCode: rules.exit_codes.BLOCKED,
        reason: msg,
        forbiddenVars: forbidden,
      };
    }
  }

  if (needToken) {
    const token = process.env.TELEGRAM_BOT_TOKEN?.trim();
    const chatId = process.env.TELEGRAM_CHAT_ID?.trim();
    if (!token || !chatId) {
      const missing: string[] = [];
      if (!token) {
        missing.push("TELEGRAM_BOT_TOKEN");
      }
      if (!chatId) {
        missing.push("TELEGRAM_CHAT_ID");
      }
      const msg = `BLOCKED: missing ${missing.join(" + ")} — real TG proof required`;
      console.error(msg);
      console.error("NOT_DONE");
      if (mode === "STRICT") {
        process.exit(rules.exit_codes.BLOCKED);
      }
      return { ok: false, code: "BLOCKED", exitCode: rules.exit_codes.BLOCKED, reason: msg };
    }
  }

  return { ok: true, code: "PASS", exitCode: rules.exit_codes.PASS };
}

// ── Pipeline invariant assertions ───────────────────────────────────

export function assertFullPipelineRun(
  flags: { scheduled: boolean; rendered: boolean; sent: boolean; readback: boolean },
  repoRoot?: string,
): void {
  const rules = loadHardRules(repoRoot);
  const checks: [boolean, string, boolean][] = [
    [rules.require_schedule_in_same_run, "schedule not called in this run", flags.scheduled],
    [rules.require_render_called, "render not called in this run", flags.rendered],
    [rules.require_send_called, "send not called in this run", flags.sent],
    [rules.require_readback_called, "readback not called in this run", flags.readback],
  ];
  for (const [required, msg, flag] of checks) {
    if (required && !flag) {
      console.error(`FAIL: ${msg} — regression-only PASS forbidden`);
      process.exit(rules.exit_codes.FAIL);
    }
  }
}

// ── Render manifest validation ──────────────────────────────────────

/**
 * The render_manifest.json may use nested fields (render_version.git_sha).
 * This type covers both flat and nested schemas.
 */
export type RenderManifest = {
  pipeline_run_id: string;
  render_input_sha256: string;
  render_output_sha256: string;
  render_git_hash?: string;
  render_timestamp?: string;
  render_input_path?: string;
  render_output_path?: string;
  render_version?: { git_sha: string; entry: string };
  timestamp?: string;
};

/** Resolve a nested field path like "render_git_hash" into the manifest value. */
function resolveManifestField(manifest: Record<string, unknown>, field: string): unknown {
  if (field === "render_git_hash") {
    return (
      manifest.render_git_hash ?? (manifest.render_version as Record<string, unknown>)?.git_sha
    );
  }
  if (field === "render_timestamp") {
    return manifest.render_timestamp ?? manifest.timestamp;
  }
  return manifest[field];
}

/**
 * Validate that render_manifest.json exists and contains all required fields.
 * Returns the parsed manifest or exits with FAIL code.
 */
export function assertRenderManifest(manifestPath: string, repoRoot?: string): RenderManifest {
  const rules = loadHardRules(repoRoot);

  if (!rules.require_render_manifest) {
    return {} as RenderManifest;
  }

  if (!existsSync(manifestPath)) {
    console.error(`FAIL: render_manifest.json MISSING at ${manifestPath}`);
    process.exit(rules.exit_codes.FAIL);
  }

  let manifest: RenderManifest;
  try {
    manifest = JSON.parse(readFileSync(manifestPath, "utf-8")) as RenderManifest;
  } catch {
    console.error(`FAIL: render_manifest.json INVALID JSON at ${manifestPath}`);
    process.exit(rules.exit_codes.FAIL);
  }

  for (const field of rules.render_manifest_required_fields) {
    const val = resolveManifestField(manifest as unknown as Record<string, unknown>, field);
    if (val === undefined || val === null || val === "") {
      console.error(`FAIL: render_manifest.json missing required field: ${field}`);
      process.exit(rules.exit_codes.FAIL);
    }
  }

  return manifest;
}

/**
 * Verify render_input_sha256 in the manifest matches pipeline_output_sha256.
 */
export function assertRenderInputMatchesPipeline(
  manifest: RenderManifest,
  pipelineOutputSha256: string,
  repoRoot?: string,
): void {
  const rules = loadHardRules(repoRoot);
  if (manifest.render_input_sha256 !== pipelineOutputSha256) {
    console.error(
      `FAIL: render_input_sha256 (${manifest.render_input_sha256}) != pipeline_output_sha256 (${pipelineOutputSha256})`,
    );
    process.exit(rules.exit_codes.FAIL);
  }
}

// ── Anti-cheat checks ───────────────────────────────────────────────

export type AntiCheatInput = {
  itemCount: number;
  sources: string[];
  titles: string[];
  urls: string[];
  pipelineRunId: string;
  evidenceRunId: string;
  evidenceMtimeEpoch: number;
  runStartEpoch: number;
  renderedItemCount?: number;
};

/**
 * Run all anti-cheat checks. Returns list of violations (empty = clean).
 * In STRICT mode, exits on first violation.
 */
export function runAntiCheatChecks(input: AntiCheatInput, repoRoot?: string): string[] {
  const rules = loadHardRules(repoRoot);
  const ac = rules.anti_cheat;
  const violations: string[] = [];

  // A1: Single-item placeholder detection
  if (ac.max_single_item_placeholder && input.itemCount === 1) {
    for (const src of input.sources) {
      for (const domain of ac.forbidden_domains) {
        if (src.toLowerCase().includes(domain.toLowerCase())) {
          violations.push(`A1: single item with placeholder domain "${domain}" in source "${src}"`);
        }
      }
    }
    for (const title of input.titles) {
      for (const kw of ac.forbidden_title_keywords) {
        if (title.toLowerCase().includes(kw.toLowerCase())) {
          violations.push(`A1: single item with placeholder keyword "${kw}" in title "${title}"`);
        }
      }
    }
  }

  // A2: Item count consistency (schedule produced N, rendered only 1)
  if (ac.require_item_count_consistency && input.renderedItemCount !== undefined) {
    if (input.itemCount > 10 && input.renderedItemCount === 1) {
      violations.push(
        `A2: pipeline produced ${input.itemCount} items but rendered only ${input.renderedItemCount}`,
      );
    }
  }

  // A3: pipeline_run_id must match
  if (ac.require_pipeline_run_id_match) {
    if (input.pipelineRunId !== input.evidenceRunId) {
      violations.push(
        `A3: pipeline_run_id "${input.pipelineRunId}" != evidence run_id "${input.evidenceRunId}"`,
      );
    }
  }

  // A4: Evidence freshness
  if (ac.require_evidence_freshness) {
    const age = input.runStartEpoch - input.evidenceMtimeEpoch;
    if (age > rules.freshness_window_seconds) {
      violations.push(
        `A4: evidence is ${age}s old, exceeds freshness_window of ${rules.freshness_window_seconds}s`,
      );
    }
  }

  if (violations.length > 0 && rules.mode === "STRICT") {
    for (const v of violations) {
      console.error(`ANTI-CHEAT FAIL: ${v}`);
    }
    process.exit(rules.exit_codes.FAIL);
  }

  return violations;
}

// ── Audit completeness assertion ────────────────────────────────────

/**
 * Verify that all required audit files exist in the audit directory.
 * Call before writing the final PASS verdict.
 */
export function assertAuditComplete(auditDir: string, repoRoot?: string): void {
  const rules = loadHardRules(repoRoot);
  if (!rules.require_audit_logs) {
    return;
  }

  for (const file of rules.required_audit_files) {
    const p = resolve(auditDir, file);
    if (!existsSync(p)) {
      console.error(`FAIL: required audit file missing: ${p}`);
      process.exit(rules.exit_codes.FAIL);
    }
  }
}

// ── Generic invariant ───────────────────────────────────────────────

export function assertInvariant(
  name: string,
  condition: boolean,
  diag: string,
  repoRoot?: string,
): boolean {
  if (condition) {
    return true;
  }
  const rules = loadHardRules(repoRoot);
  console.error(`INVARIANT FAIL [${name}]: ${diag}`);
  if (rules.mode === "STRICT") {
    process.exit(rules.exit_codes.FAIL);
  }
  return false;
}

// ── Placeholder source check ────────────────────────────────────────

export function assertNoPlaceholderSources(sources: string[], repoRoot?: string): boolean {
  const rules = loadHardRules(repoRoot);
  for (const src of sources) {
    for (const f of rules.forbid_placeholder_sources) {
      if (src.toLowerCase().includes(f.toLowerCase())) {
        console.error(`INVARIANT FAIL [NO_PLACEHOLDER]: source "${src}" matches forbidden "${f}"`);
        if (rules.mode === "STRICT") {
          process.exit(rules.exit_codes.FAIL);
        }
        return false;
      }
    }
  }
  return true;
}

// ── Exit codes ──────────────────────────────────────────────────────

export function getExitCodes(repoRoot?: string): { blocked: number; fail: number; pass: number } {
  const rules = loadHardRules(repoRoot);
  return {
    blocked: rules.exit_codes.BLOCKED,
    fail: rules.exit_codes.FAIL,
    pass: rules.exit_codes.PASS,
  };
}

// ── Helpers ─────────────────────────────────────────────────────────

function detectForbiddenEnv(rules: HardRules): string[] {
  const found: string[] = [];
  for (const key of Object.keys(process.env)) {
    const val = process.env[key];
    if (!val) {
      continue;
    }

    if (rules.forbidden_env_exact.includes(key)) {
      found.push(key);
      continue;
    }

    const upper = key.toUpperCase();
    for (const prefix of rules.forbidden_env_prefixes) {
      if (upper.startsWith(prefix.toUpperCase())) {
        found.push(key);
        break;
      }
    }
  }
  return found;
}
