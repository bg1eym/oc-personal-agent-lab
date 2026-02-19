# Radar Runbook — 任务执行审计框架

## 概述

Radar 定点报告采用「任务执行审计框架」，确保每次运行可追踪、可复现、可自愈。

- **到点必可追踪**：是否触发、跑到哪一步、为何失败、一键复盘
- **即使失败也交付**：至少生成 `result.md`（失败说明 + 下一步建议）
- **全程禁止交互卡死**：任何步骤可超时、可终止、可落盘

## 手动跑一次

```bash
# 从 openclaw 仓库根目录执行
pnpm radar:run -- --task radar_daily
```

产出目录结构：

```
runs/radar_daily/<YYYY-MM-DD_HHMM>/
├── run.json      # 运行元数据（task_id, run_id, steps, status, exit_code）
├── stdout.log    # 标准输出
├── stderr.log    # 标准错误
└── result.md     # 成功=报告正文；失败=失败说明+建议
```

## 定位问题

### 未触发

- **现象**：到点没有产出
- **排查**：30 秒内检查 `runs/<task_id>/` 是否有新目录
- **若目录空缺**：scheduler 未触发，检查 cron/CI 配置、进程是否存活

### 中途失败

- **现象**：`run.json` 中 `status: "failed"`
- **排查**：查看 `run.json.steps` 中 `status !== "success"` 的步骤
- **查看**：`stderr.log`、`result.md` 中的错误摘要与建议

### 交付失败

- **现象**：无 `result.md` 或内容异常
- **排查**：框架保证任意失败都会写入 `result.md`；若缺失，检查磁盘空间与权限

## 最近一次运行

```bash
pnpm radar:last -- --task radar_daily
```

输出：`run_id`、`status`、`result_md_path`、`error_summary`（如有）

## 模拟失败（测试用）

```bash
# 模拟 fetch 步骤失败
pnpm radar:run -- --task radar_daily --fail-step=fetch

# 或使用环境变量
MOCK_FAIL=1 pnpm radar:run -- --task radar_daily
```

## 常见错误对照

| 错误类型  | 可能原因                     | 建议排查                         |
| --------- | ---------------------------- | -------------------------------- |
| 权限      | 目录不可写、Notes 账号无权限 | 检查 `runs/` 权限、账号配置      |
| 网络      | 抓取失败、代理不可达         | 检查网络、代理、目标站点可访问性 |
| LLM       | API key 无效、配额耗尽       | 检查环境变量、API 配额           |
| JSON 解析 | 上游返回格式异常             | 查看 stdout.log 原始响应         |

## run.json 必填字段

- `task_id`, `run_id`, `start_ts`, `end_ts`, `duration_ms`
- `status`: `"success"` | `"failed"`
- `steps[]`: `{ name, status, start_ts, end_ts, duration_ms, error? }`
- `exit_code`
- `error_summary`（失败必填）
- `outputs.result_md_path`
