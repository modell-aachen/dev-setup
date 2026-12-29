#!/bin/sh
# Registers the Claude Code marketplace orgavision with auto-update and installs its core-be plugin.
set -eu

rerun="sh ~/.local/share/chezmoi/teams/ov/core-backend/home/run_onchange_claude-plugins.sh"
for cmd in claude jq; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "NOTE: $cmd is not on PATH, skipped the Claude Code plugins. After installing it, run: $rerun"
    exit 0
  fi
done

# The add may fail when the marketplace is already registered; the install still runs.
claude plugin marketplace add git@gitlab.com:orgavision/dev/claude-plugins.git || true
claude plugin install core-be@orgavision

# No CLI option turns on auto-update. cat over the file keeps a symlinked settings.json.
settings="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json"
if ! [ -f "$settings" ] || ! jq -e '.extraKnownMarketplaces.orgavision | objects' "$settings" >/dev/null 2>&1; then
  echo "NOTE: no orgavision marketplace entry in $settings, auto-update not set." >&2
  exit 0
fi
tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT
jq '.extraKnownMarketplaces.orgavision.autoUpdate = true' "$settings" > "$tmp"
cat "$tmp" > "$settings"
