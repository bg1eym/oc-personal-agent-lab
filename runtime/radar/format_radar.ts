/**
 * Formatter: structured items -> final text.
 * Strict line-by-line contract:
 *   L1: 📋 Radar YYYY-MM-DD
 *   L2: run_id: xxx
 *   L3: 总条数: N | 去重: M
 *   L4: (empty)
 *   L5: 🟦 事实
 *   L6: (empty)
 *   L7: Category（N条）
 *   L8: (empty)
 *   Items: Title / Source: / Summary: / URL (4 lines each), 1 blank between items.
 * No \r\n, no multiple spaces, no leading/trailing spaces, max 1 consecutive blank.
 */

import type { RadarItem } from "./filter_ai_relevance.js";

const URL_RE = /https?:\/\/[^\s)]+/g;

function extractSingleUrl(item: RadarItem): string {
  const urls = (item.url || "").match(URL_RE) || [];
  if (urls.length === 0) {
    return "";
  }
  return urls[0].replace(/[.,;:)]+$/, "");
}

function isValidUrl(s: string): boolean {
  return /^https?:\/\//.test(s) && s.length > 10 && s !== "—" && s.trim() !== "—";
}

/** Normalize: \r\n -> \n, collapse multiple spaces to single, trim lines. */
function normalizeLine(s: string): string {
  return s
    .replace(/\r\n/g, "\n")
    .replace(/\r/g, "\n")
    .replace(/[ \t]+/g, " ")
    .trim();
}

/** Drop items with 抓取失败, (无标题), or invalid content. */
function shouldDrop(item: RadarItem): boolean {
  const t = (item.title || "").trim();
  const s = (item.summary || "").trim();
  if (/^\(无标题\)|^\(no title\)|抓取失败/i.test(t)) {
    return true;
  }
  if (/抓取失败/i.test(s)) {
    return true;
  }
  return false;
}

export function formatRadarItems(items: RadarItem[], runId: string, today: string): string {
  const filtered = items.filter((i) => !shouldDrop(i));
  const lines: string[] = [];

  const total = filtered.length;
  const deduped = total;

  // L1-L8 strict
  lines.push(`📋 Radar ${today}`);
  lines.push(`run_id: ${runId}`);
  lines.push(`总条数: ${total} | 去重: ${deduped}`);
  lines.push("");
  lines.push("🟦 事实");
  lines.push("");

  const byCategory = new Map<string, RadarItem[]>();
  for (const item of filtered) {
    const cat = item.category || "Mainstream Media";
    if (!byCategory.has(cat)) {
      byCategory.set(cat, []);
    }
    byCategory.get(cat)!.push(item);
  }

  const categoryOrder = [
    "Mainstream Media",
    "Official Blogs",
    "X KOL",
    "Hacker News",
    "Reddit",
    "Alignment Forum",
    "Podcasts",
    "Reports",
    "Substack",
    "Ethics Orgs",
  ];

  for (const cat of categoryOrder) {
    const list = byCategory.get(cat);
    if (!list?.length) {
      continue;
    }

    lines.push(`${cat}（${list.length}条）`);
    lines.push("");

    for (const item of list) {
      const title = normalizeLine(item.title || "");
      if (!title) {
        continue;
      }

      const url = extractSingleUrl(item);
      if (!isValidUrl(url)) {
        continue;
      }

      const source = normalizeLine(item.source || "") || "—";
      const summary = normalizeLine(item.summary || "") || "—";

      lines.push(title);
      lines.push(`Source: ${source}`);
      lines.push(`Summary: ${summary}`);
      lines.push(url);
      lines.push("");
    }
  }

  let out = lines
    .join("\n")
    .replace(/\n{3,}/g, "\n\n")
    .trimEnd();
  if (out && !out.endsWith("\n")) {
    out += "\n";
  }
  return out.replace(/\r\n/g, "\n").replace(/\r/g, "\n");
}
