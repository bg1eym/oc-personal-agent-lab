#!/usr/bin/env bash
# CI/cron guard: when CI=1 or CRON=1, require real Telegram evidence.
# Must have TELEGRAM_BOT_TOKEN, TELEGRAM_CHAT_ID, RADAR_SEND_TG=1 or FAIL.

set -euo pipefail

if [ "${CI:-}" != "1" ] && [ "${CRON:-}" != "1" ]; then
  exit 0
fi

if [ -z "${TELEGRAM_BOT_TOKEN:-}" ] || [ -z "${TELEGRAM_CHAT_ID:-}" ]; then
  echo "ci_guard_fail: CI/CRON requires TELEGRAM_BOT_TOKEN and TELEGRAM_CHAT_ID"
  exit 1
fi

if [ "${RADAR_SEND_TG:-}" != "1" ]; then
  echo "ci_guard_fail: CI/CRON requires RADAR_SEND_TG=1 to produce real evidence"
  exit 1
fi

# ACCEPTANCE_SKIP_TG forbidden in CI/cron
if [ "${ACCEPTANCE_SKIP_TG:-}" = "1" ]; then
  echo "ci_guard_fail: ACCEPTANCE_SKIP_TG=1 forbidden in CI/cron"
  exit 1
fi

echo "ci_guard_ok"
