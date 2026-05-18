#!/bin/bash
set -euo pipefail

# Renders fleet/fleet-status.json into SessionStart context so every
# Claude Code on the web session opens with the current bot scoreboard.
# Read-only: needs no network access (works behind any network policy).

STATUS_FILE="${CLAUDE_PROJECT_DIR:-.}/fleet/fleet-status.json"

emit() {
  jq -n --arg ctx "$1" \
    '{hookSpecificOutput:{hookEventName:"SessionStart",additionalContext:$ctx}}'
}

if [ ! -f "$STATUS_FILE" ]; then
  emit "FLEET STATUS: fleet/fleet-status.json not found — no snapshot to report."
  exit 0
fi

if ! jq empty "$STATUS_FILE" 2>/dev/null; then
  emit "FLEET STATUS: fleet/fleet-status.json is present but not valid JSON — publisher likely wrote a partial file."
  exit 0
fi

REPORT=$(jq -r '
  def money: if . >= 0 then "+$\(.)" else "-$\(.|fabs)" end;
  "=== FLEET STATUS (from fleet/fleet-status.json) ===",
  "Updated: \(.updatedAt)   Source: \(.generatedBy)",
  "",
  "POLYMARKET — \(.polymarket.botsOnline) bots, realized since \(.polymarket.realizedSince): \(.polymarket.realizedTotalUsd|money)",
  "  filter md5 \(.polymarket.filterMd5) (\(.polymarket.filterTests) tests), legacy-bag MTM $\(.polymarket.legacyBagMtmUsd)",
  (.polymarket.bots[] | "  - \(.name): \(.realizedPnlUsd|money)  [\(.wl)]  open buys $\(.openBuysUsd)"),
  "",
  "HYPERLIQUID — realized since start ~$\(.hyperliquid.realizedSinceUsd)",
  (.hyperliquid.bots[] | "  - \(.name) [\(.status)]: \(.realizedPnlUsd|money)  — \(.note)"),
  "",
  "WATCH ITEMS:",
  (.watchItems[] | "  ! \(.)"),
  "",
  "NOTE: \(.notes)"
' "$STATUS_FILE")

# Staleness check: warn if snapshot older than 24h.
UPDATED=$(jq -r '.updatedAt' "$STATUS_FILE")
NOW_TS=$(date -u +%s)
UPD_TS=$(date -u -d "$UPDATED" +%s 2>/dev/null || echo 0)
if [ "$UPD_TS" -gt 0 ]; then
  AGE_H=$(( (NOW_TS - UPD_TS) / 3600 ))
  if [ "$AGE_H" -ge 24 ]; then
    REPORT="${REPORT}

WARNING: snapshot is ${AGE_H}h old (>24h) — the VPS publisher may have stopped pushing. Treat numbers as stale."
  fi
fi

emit "$REPORT"
