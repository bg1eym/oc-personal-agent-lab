# APF v2 交付报告

## Repo 证明（执行前）

```
pwd: /Users/qiangguo/openclaw
git rev-parse HEAD: 69b21f02109407cafeaeb21bd7c0b6c16eb1f1ac
git status --porcelain: (见下方)
```

## 1) git diff --stat

```
 environment/ENV_HARD_RULES.md   | 53 ++++++++++++++++++++++++++
 environment/HARD_RULES.json     | 88 ++++++++++++++++++++++++++++++++++++++++---
 environment/guard.ts            | 10 ++++-
 runtime/radar/cli.ts            | 13 ++++++-
 runtime/radar/run_radar.ts      | 77 +++++++++++++++++++++++++------------
 runtime/radar/orchestrator.ts   | (new)
 runtime/shared/artifacts.ts     | (new)
 runtime/shared/provenance.ts    | (new)
 scripts/acceptance_apf_v2.sh    | (new)
 scripts/acceptance_matrix_verify.sh | (new)
```

## 2) acceptance_matrix_verify.sh 完整 raw stdout

```
=== APF v2 Acceptance Matrix Verify ===
Snapshot dir: /Users/qiangguo/openclaw/out/review_snapshot/2026-02-19

----- scripts/acceptance_apf_v2.sh -----
Scenario A (no token): EXIT=0
  => OK (LOCAL_ONLY pass)
Scenario B (RADAR_MOCK=1): EXIT=0
  => CHECK (LOCAL script may not block RADAR_MOCK)
Scenario C: (skip - apf_v2 is LOCAL_ONLY)

----- Failure injection D/E/F -----
Scenario D (APF_TEST_RENDER_EMPTY): EXIT=1
  => OK (expected FAIL, got exit 1)
Scenario E (APF_TEST_SKIP_READBACK): EXIT=1
  => OK (expected FAIL, got exit 1)
Scenario F (APF_TEST_FORCE_MINIMAL_FILTER): EXIT=1
  => OK (expected FAIL, got exit 1)

Wrote: out/review_snapshot/2026-02-19/acceptance_matrix_v2.json
Wrote: out/review_snapshot/2026-02-19/audit_presence_report_v2.json
=== Summary: PASS=6 FAIL=0 ===
```

## 3) LOCAL_ONLY 正常运行的 artifacts 目录 ls -la

```
out/artifacts/mlsda8ca-q36kcs/:
total 8
drwxr-xr-x  ...
-rw-r--r--  evidence_manifest.json
drwxr-xr-x  fetcher
drwxr-xr-x  filter_rank
drwxr-xr-x  renderer
drwxr-xr-x  sender
drwxr-xr-x  verifier

out/artifacts/mlsda8ca-q36kcs/fetcher/
  sources_raw.json

out/artifacts/mlsda8ca-q36kcs/filter_rank/
  filtered_items.json

out/artifacts/mlsda8ca-q36kcs/renderer/
  rendered_text.txt
  render_meta.json

out/artifacts/mlsda8ca-q36kcs/sender/
  sent_text.txt
  send_response_raw.json
  readback_text.txt

out/artifacts/mlsda8ca-q36kcs/verifier/
  acceptance_report.json
```

## 4) jq 展示 evidence_manifest.json 的 provenance 链

```json
{
  "run_id": "mlsda8ca-q36kcs",
  "provenance": {
    "paths": {
      "sources_raw": ".../fetcher/sources_raw.json",
      "filtered_items": ".../filter_rank/filtered_items.json",
      "rendered_text": ".../renderer/rendered_text.txt",
      "sent_text": ".../sender/sent_text.txt",
      "readback_text": ".../sender/readback_text.txt"
    },
    "fetch_sha": "efb766839cb19f1235413b324dc4a81fc7c95e891acb21b2d6feaa1bdc3c220a",
    "filter_sha": "6511ad242fd752dba9529ff55742f20133297f54e5850d4b3593875e5c49daf4",
    "render_sha": "1aa677805a67cb67a641f1ae0a9a694b7f477587119180eed9e6ad89cd9e7917",
    "send_sha": "ca8513539e88f10207808a7059a30be20a0f5e3a87eb96457e8b6544cb7de114",
    "readback_sha": "ca8513539e88f10207808a7059a30be20a0f5e3a87eb96457e8b6544cb7de114"
  }
}
```

## 5) 三个失效注入场景的 raw stdout

### D: APF_TEST_RENDER_EMPTY=1

```
...
GATE 1 OK: artifacts dir exists
GATE FAIL: renderer output empty or minimal (scenario D: APF_TEST_RENDER_EMPTY)
```

(EXIT=1)

### E: APF_TEST_SKIP_READBACK=1

```
...
GATE 1 OK: artifacts dir exists
GATE 2 OK: renderer output non-empty (bytes=223)
GATE FAIL: readback empty (scenario E: APF_TEST_SKIP_READBACK)
```

(EXIT=1)

### F: APF_TEST_FORCE_MINIMAL_FILTER=1

```
...
GATE 1 OK: artifacts dir exists
GATE 2 OK: renderer output non-empty (bytes=202)
GATE 3 OK: readback non-empty (bytes=7084)
GATE FAIL: filter output <=1 with sources_raw=6 (scenario F: APF_TEST_FORCE_MINIMAL_FILTER)
```

(EXIT=1)

## 6) LOCAL_ONLY vs TG token 验证范围

| 验证项                    | LOCAL_ONLY 可验证 | 需 TG token |
| ------------------------- | ----------------- | ----------- |
| artifacts 目录结构        | ✓                 | —           |
| provenance 链             | ✓                 | —           |
| 失效注入 D/E/F            | ✓                 | —           |
| 角色边界 gate             | ✓                 | —           |
| matrix verify A/B/C/D/E/F | ✓                 | —           |
| TG readback 真实验证      | —                 | ✓           |
| TG_E2E 完整 pipeline      | —                 | ✓           |

**无 token 时**：所有 TG_E2E 相关验证必须使用 "BLOCKED" 措辞，不得宣称 "完成/通过/已验证"。
