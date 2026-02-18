/**
 * Radar CLI: schedule test, tg probe, and other radar commands.
 * Probe and real TG sending use the same send_tg.ts.
 * Entry via bin_radar.ts only.
 */

import { resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { guardOrExit } from "../../environment/guard.js";
import { assertWorkspace, printFingerprint, findRepoRoot, loadPkg } from "./fingerprint.js";

// Hard-rules guard: enforce env constraints when real TG send is requested
if (process.env.RADAR_SEND_TG === "1") {
  guardOrExit({ needToken: true, forbidMock: true });
}

// B) TG sender single-point: only openclaw may send. Exit 6 if non-openclaw tries.
if (process.env.RADAR_SEND_TG === "1") {
  const root = findRepoRoot(process.cwd());
  const pkg = root ? loadPkg(root) : { name: "?", version: "?" };
  if (pkg.name !== "openclaw") {
    const entry = resolve(fileURLToPath(import.meta.url));
    console.error(`tg_send_forbidden_in_package: pkg=${pkg.name}@${pkg.version} entry=${entry}`);
    process.exit(6);
  }
}

assertWorkspace();
const entryPath = resolve(fileURLToPath(import.meta.url));
console.log("radar_entry: cli.ts");
const root = findRepoRoot(process.cwd());
const pkg = root ? loadPkg(root) : { name: "?", version: "?" };
console.log("runner_repo=openclaw runner_pkg=" + pkg.name + "@" + pkg.version);
printFingerprint(entryPath);

import { verifyTelegramDelivery } from "../../src/telegram-integration/verify_readback.js";
import { run } from "./run_radar.js";
import { renderProbePlainText } from "./tg/render_plain_text.js";
import { sendTgPlainText } from "./tg/send_tg.js";
import { writeTgSentJson } from "./tg/sent_recorder.js";

async function runTgProbe(): Promise<void> {
  const sendTg = process.env.RADAR_SEND_TG === "1";
  if (!sendTg) {
    console.log("(RADAR_SEND_TG not set; set to 1 to send probe)");
    return;
  }
  const r = await sendTgPlainText({
    text: renderProbePlainText(),
    caller: "tg_probe",
    isProbe: true,
  });
  console.log(`tg_probe_sent: msgId=${r.messageId}`);
  await runTgVerifyIfEnabled();
}

async function runTgVerifyIfEnabled(): Promise<void> {
  const sendTg = process.env.RADAR_SEND_TG === "1";
  const verify = process.env.RADAR_TG_VERIFY === "1";
  if (!sendTg || !verify) {
    return;
  }
  const record = writeTgSentJson();
  if (!record) {
    console.error("tg_verify_skip: no tg_sent.json (no messages recorded)");
    process.exit(7);
  }
  const { validateTelegramEnv } = await import("../integrations/telegram/index.js");
  let cfg: { token: string; chatId: string };
  try {
    cfg = validateTelegramEnv(process.env);
  } catch {
    console.error("tg_verify_failed: required env missing (TELEGRAM_BOT_TOKEN, TELEGRAM_CHAT_ID)");
    process.exit(7);
  }
  const { getTgSentRecord, getLastParseMode } = await import("./tg/sent_recorder.js");
  const sent = getTgSentRecord();
  if (!sent || sent.msg_ids.length === 0) {
    console.error("tg_verify_failed: no msg_ids to verify");
    process.exit(7);
  }
  const result = await verifyTelegramDelivery({
    token: cfg.token,
    chat_id: cfg.chatId,
    msg_ids: sent.msg_ids,
    pollSeconds: 30,
    lastParseMode: getLastParseMode?.(),
  });
  if (!result.ok) {
    console.error(`tg_verify_failed: ${result.failures.join("; ")}`);
    process.exit(7);
  }
  console.log("tg_verify_ok: all invariants passed");
}

function printHelp(): void {
  console.log("radar_help:");
  console.log("Usage: radar run schedule test | radar schedule test | radar tg probe");
  console.log("       radar --help | radar help");
  console.log("Commands:");
  console.log("  run schedule test   Run schedule test (via run_radar)");
  console.log("  schedule test       Run schedule test");
  console.log("  tg probe            Send TG probe messages");
}

export async function main(): Promise<void> {
  const args = process.argv.slice(2).filter((a) => a !== "--");
  if (args[0] === "--help" || args[0] === "help") {
    printHelp();
    return;
  }
  if (args[0] === "tg" && args[1] === "probe") {
    await runTgProbe();
    return;
  }
  if (args[0] === "run") {
    await run(args.slice(1));
    await runTgVerifyIfEnabled();
    return;
  }
  if (args[0] === "schedule" && args[1] === "test") {
    await run(args.slice(0));
    await runTgVerifyIfEnabled();
    return;
  }
  if (args[0] === "apf-run") {
    const { runOrchestrator } = await import("./orchestrator.js");
    const sendTg = process.env.RADAR_SEND_TG === "1";
    const result = await runOrchestrator(sendTg);
    console.log(`apf_run_id=${result.runId}`);
    console.log(`artifacts_dir=${result.artifactsDir}`);
    console.log(`render_sha=${result.provenance.render_sha ?? "?"}`);
    console.log(`send_sha=${result.provenance.send_sha ?? "?"}`);
    console.log(`readback_sha=${result.provenance.readback_sha ?? "?"}`);
    return;
  }
  console.error(
    "Usage: radar run schedule test | radar schedule test | radar tg probe | radar apf-run",
  );
  process.exit(1);
}
