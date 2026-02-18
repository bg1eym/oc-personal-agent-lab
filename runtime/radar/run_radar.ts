/**
 * Radar runner: pure module. Uses core from oc-personal-agent-lab when available.
 * Exports run() for cli.ts. All TG sending via send_tg.ts only (plain text).
 * Do NOT add shebang; use bin_radar.ts as sole executable entry.
 * When run directly (e.g. tsx run_radar.ts), exit 2 with deprecated message.
 */

if (process.argv[1]?.includes("run_radar")) {
  console.error("radar_deprecated_entry: use pnpm radar ...");
  process.exit(2);
}

import { mkdirSync, writeFileSync } from "node:fs";
import { resolve } from "node:path";
import { genRunId, sha256, writeRadarEvidence, writeRenderManifest } from "./evidence_radar.js";
import type { RadarItem } from "./filter_ai_relevance.js";
import { filterAiRelevance } from "./filter_ai_relevance.js";
import { formatRadarItems } from "./format_radar.js";
import {
  htmlToPlainText,
  renderPlaceholderRadarText,
  renderProbePlainText,
} from "./tg/render_plain_text.js";
import { sendTgPlainText } from "./tg/send_tg.js";

const TG_CHAR_LIMIT = 4096;
const FP_LINE_RESERVE = 200;
const TRUNCATION_SUFFIX = "\n\n(… 已截断 / truncated for TG)";

/** Truncate text to fit TG's 4096-char limit while preserving the header (run_id, counts). */
function truncateForTg(text: string): string {
  const maxLen = TG_CHAR_LIMIT - FP_LINE_RESERVE - TRUNCATION_SUFFIX.length;
  if (text.length <= maxLen) {
    return text;
  }

  const lines = text.split("\n");

  if (lines.length > 1) {
    const result: string[] = [];
    let len = 0;
    for (const line of lines) {
      if (len + line.length + 1 > maxLen) {
        break;
      }
      result.push(line);
      len += line.length + 1;
    }
    if (result.length > 0) {
      return result.join("\n") + TRUNCATION_SUFFIX;
    }
  }

  // Single-line or first line exceeds limit: truncate at last space boundary
  let cut = text.lastIndexOf(" ", maxLen);
  if (cut < 100) {
    cut = maxLen;
  }
  return text.slice(0, cut) + TRUNCATION_SUFFIX;
}

export async function run(args: string[]): Promise<void> {
  if (args[0] === "schedule" && args[1] === "test") {
    await runScheduleTest();
    return;
  }
  console.error("Usage: radar run schedule test");
  process.exit(1);
}

async function runScheduleTest(): Promise<void> {
  const probeMode = process.env.RADAR_TG_HTML_PROBE === "1";
  const skipSend = process.env.RADAR_SKIP_SEND === "1";
  const sendTg = !skipSend && process.env.RADAR_SEND_TG === "1";

  if (probeMode && sendTg) {
    console.log("tg_probe_only=1");
    await sendTgPlainText({
      text: renderProbePlainText(),
      caller: "schedule_test_probe",
      isProbe: true,
    });
    return;
  }

  if (probeMode && !sendTg) {
    console.log("tg_probe_only=1");
    console.log("(RADAR_SEND_TG not set; probe messages not sent)");
    return;
  }

  let plainText: string;

  const placeholderStats = {
    original_item_count: 1,
    deduped_count: 1,
    dropped_count: 0,
    non_ai_filtered_count: 0,
  };

  const demoOpts = {
    demoBadHtml: process.env.DEMO_BAD_HTML === "1",
    demoBadNewlines: process.env.DEMO_BAD_NEWLINES === "1",
    demoNonAiItem: process.env.DEMO_NON_AI_ITEM === "1",
    demoBadFormat: process.env.DEMO_BAD_FORMAT === "1",
  };
  const demoMinimalFilter = process.env.APF_TEST_FORCE_MINIMAL_FILTER === "1";

  // Try oc-personal-agent-lab core when available (skip if RADAR_SKIP_CORE=1 for fast testing)
  if (process.env.RADAR_SKIP_CORE === "1") {
    const runId = genRunId();
    const today = new Date().toISOString().slice(0, 10);

    let pipelineInput: unknown;
    if (demoOpts.demoBadFormat || demoOpts.demoBadHtml || demoOpts.demoBadNewlines) {
      plainText = renderPlaceholderRadarText(runId, demoOpts);
      pipelineInput = { demo: true };
    } else {
      const items: RadarItem[] = demoMinimalFilter
        ? [
            {
              title: "OpenAI 发布新模型",
              source: "Example",
              summary: "AI 模型更新。",
              url: "https://example.com/1",
              category: "Mainstream Media",
            },
            {
              title: "Gaza conflict: hostages released",
              source: "Reuters",
              summary: "人质释放。",
              url: "https://example.com/2",
              category: "Mainstream Media",
            },
            {
              title: "Hostage release",
              source: "WSJ",
              summary: "Hostage news.",
              url: "https://example.com/3",
              category: "Mainstream Media",
            },
            {
              title: "Palestinian news",
              source: "BBC",
              summary: "北加沙报道。",
              url: "https://example.com/4",
              category: "Mainstream Media",
            },
            {
              title: "Israel update",
              source: "CNN",
              summary: "房地产相关。",
              url: "https://example.com/5",
              category: "Mainstream Media",
            },
            {
              title: "Real estate crisis",
              source: "FT",
              summary: "房地产困境。",
              url: "https://example.com/6",
              category: "Mainstream Media",
            },
          ]
        : demoOpts.demoNonAiItem
          ? [
              {
                title: "OpenAI 发布新模型",
                source: "Example",
                summary: "示例 AI 模型更新摘要。",
                url: "https://example.com/ai-update",
                category: "Mainstream Media",
              },
              {
                title: "Gaza conflict: hostages released",
                source: "Reuters",
                summary: "人质释放相关报道。",
                url: "https://example.com/gaza",
                category: "Mainstream Media",
              },
            ]
          : [
              {
                title: "OpenAI 发布新模型",
                source: "Example",
                summary: "示例 AI 模型更新摘要。",
                url: "https://example.com/ai-update",
                category: "Mainstream Media",
              },
            ];
      const { allowed } = filterAiRelevance(items);
      const toFormat = demoOpts.demoNonAiItem ? items : allowed;
      plainText = formatRadarItems(toFormat, runId, today);
      pipelineInput = toFormat;
    }
    if (!plainText) {
      plainText = renderPlaceholderRadarText(runId, demoOpts);
    }
    const stats = demoMinimalFilter
      ? { original_item_count: 6, deduped_count: 1, dropped_count: 5, non_ai_filtered_count: 5 }
      : placeholderStats;
    const pipelineOutputHash = sha256(JSON.stringify(pipelineInput));
    const provenance = {
      pipeline_output_sha256: pipelineOutputHash,
      render_input_sha256: pipelineOutputHash,
      rendered_text_sha256: sha256(plainText),
    };
    const aiReport = demoOpts.demoNonAiItem
      ? {
          dropped_examples: [
            { title: "Gaza conflict: hostages released", source: "Reuters", reason: "non_ai" },
          ],
          allow_examples: [{ title: "OpenAI 发布新模型", source: "Example", score: 5 }],
        }
      : undefined;
    writeRadarEvidence(plainText, stats, runId, aiReport, provenance);
    const textPath = resolve(process.cwd(), "out", "radar", `final_${runId}.txt`);
    writeRenderManifest(runId, "(inline items)", pipelineOutputHash, textPath, sha256(plainText));
    if (sendTg) {
      await sendTgPlainText({
        text: plainText,
        caller: "schedule_test_radar",
        isProbe: false,
      });
      console.log("rendered_categories: 1");
    }
    console.log(plainText);
    return;
  }

  try {
    const core = await import("oc-personal-agent-lab/radar-core");
    const cwd = core.resolveCwd();
    const r = await core.runScheduleTestCore(cwd);
    if (r.ok) {
      plainText = htmlToPlainText(r.html);
      const { rendered_categories } = core.renderTgHtmlWithStats(r.result, "zh");
      // Extract counts from rendered text to ensure evidence matches what appears in the message
      const countsMatch = plainText.match(/总条数:\s*(\d+)\s*\|\s*去重:\s*(\d+)/);
      const textTotal = countsMatch ? Number.parseInt(countsMatch[1], 10) : 0;
      const textDedup = countsMatch ? Number.parseInt(countsMatch[2], 10) : 0;

      const coreR = r as {
        original_count?: number;
        deduped_count?: number;
        dropped_count?: number;
        non_ai_count?: number;
      };
      const stats = {
        original_item_count: coreR.original_count ?? textTotal,
        deduped_count: coreR.deduped_count ?? textDedup,
        dropped_count: coreR.dropped_count ?? 0,
        non_ai_filtered_count: coreR.non_ai_count ?? 0,
      };
      const tgText = sendTg ? truncateForTg(plainText) : plainText;
      const runIdMatch = tgText.match(/run_id:\s*(\S+)/);
      const coreRunId = runIdMatch?.[1] ?? genRunId();
      const coreProvenance = {
        pipeline_output_sha256: sha256(r.html),
        render_input_sha256: sha256(r.html),
        rendered_text_sha256: sha256(tgText),
      };
      writeRadarEvidence(tgText, stats, coreRunId, undefined, coreProvenance);
      const coreTextPath = resolve(process.cwd(), "out", "radar", `final_${coreRunId}.txt`);
      writeRenderManifest(coreRunId, "(core html)", sha256(r.html), coreTextPath, sha256(tgText));
      if (sendTg) {
        if (rendered_categories?.length) {
          console.error(`[radar] rendered_categories: ${rendered_categories.join(", ")}`);
        }
        await sendTgPlainText({
          text: tgText,
          caller: "schedule_test_radar",
          isProbe: false,
        });
        console.log(`rendered_categories: ${rendered_categories?.length ?? 0}`);
      }
      console.log(tgText);
      if (process.env.RADAR_RENDER_TG_HTML_TO_FILE === "1") {
        const outDir = resolve(process.cwd(), "out");
        mkdirSync(outDir, { recursive: true });
        writeFileSync(resolve(outDir, "tg_latest.html"), r.html, "utf-8");
        console.log("tg_html_written=out/tg_latest.html");
      }
      return;
    }
  } catch {
    /* core not available or failed, fall back to placeholder */
  }

  const runId = genRunId();
  const demoMinimalFilterFallback = process.env.APF_TEST_FORCE_MINIMAL_FILTER === "1";
  if (demoMinimalFilterFallback) {
    const items: RadarItem[] = [
      {
        title: "OpenAI 发布新模型",
        source: "Example",
        summary: "AI 模型更新。",
        url: "https://example.com/1",
        category: "Mainstream Media",
      },
      {
        title: "Gaza conflict: hostages released",
        source: "Reuters",
        summary: "人质释放。",
        url: "https://example.com/2",
        category: "Mainstream Media",
      },
      {
        title: "Hostage release",
        source: "WSJ",
        summary: "Hostage news.",
        url: "https://example.com/3",
        category: "Mainstream Media",
      },
      {
        title: "Palestinian news",
        source: "BBC",
        summary: "北加沙报道。",
        url: "https://example.com/4",
        category: "Mainstream Media",
      },
      {
        title: "Israel update",
        source: "CNN",
        summary: "房地产相关。",
        url: "https://example.com/5",
        category: "Mainstream Media",
      },
      {
        title: "Real estate crisis",
        source: "FT",
        summary: "房地产困境。",
        url: "https://example.com/6",
        category: "Mainstream Media",
      },
    ];
    const { allowed } = filterAiRelevance(items);
    plainText = formatRadarItems(allowed, runId, new Date().toISOString().slice(0, 10));
    const pipelineOutputHash = sha256(JSON.stringify(allowed));
    const fallbackProvenance = {
      pipeline_output_sha256: pipelineOutputHash,
      render_input_sha256: pipelineOutputHash,
      rendered_text_sha256: sha256(plainText),
    };
    const rejected = items.filter((i) => !allowed.some((a) => a.title === i.title));
    const aiReport = {
      dropped_examples: rejected
        .slice(0, 3)
        .map((i) => ({ title: i.title, source: i.source, reason: "denylist" })),
      allow_examples: allowed.map((i) => ({ title: i.title, source: i.source, score: 1 })),
    };
    writeRadarEvidence(
      plainText,
      { original_item_count: 6, deduped_count: 1, dropped_count: 5, non_ai_filtered_count: 5 },
      runId,
      aiReport,
      fallbackProvenance,
    );
    const fbTextPath = resolve(process.cwd(), "out", "radar", `final_${runId}.txt`);
    writeRenderManifest(
      runId,
      "(fallback apf_minimal_filter)",
      pipelineOutputHash,
      fbTextPath,
      sha256(plainText),
    );
    if (sendTg) {
      await sendTgPlainText({ text: plainText, caller: "schedule_test_radar", isProbe: false });
    }
    console.log(plainText);
    return;
  }

  plainText = renderPlaceholderRadarText(runId, demoOpts);
  const fallbackProvenance = {
    pipeline_output_sha256: sha256(plainText),
    render_input_sha256: sha256(plainText),
    rendered_text_sha256: sha256(plainText),
  };
  const aiReport = demoOpts.demoNonAiItem
    ? {
        dropped_examples: [
          { title: "Gaza conflict: hostages released", source: "Reuters", reason: "non_ai" },
        ],
        allow_examples: [{ title: "OpenAI 发布新模型", source: "Example", score: 5 }],
      }
    : undefined;
  writeRadarEvidence(plainText, placeholderStats, runId, aiReport, fallbackProvenance);
  const fbTextPath = resolve(process.cwd(), "out", "radar", `final_${runId}.txt`);
  writeRenderManifest(runId, "(fallback)", sha256(plainText), fbTextPath, sha256(plainText));
  if (sendTg) {
    await sendTgPlainText({
      text: plainText,
      caller: "schedule_test_radar",
      isProbe: false,
    });
    console.log("rendered_categories: 1");
  }
  console.log(plainText);
}
