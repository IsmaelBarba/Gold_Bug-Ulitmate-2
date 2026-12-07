#!/usr/bin/env bash
# Install Claude Trading Skills (tradermonty/claude-trading-skills, MIT) for Claude Code.
set -euo pipefail
DEST="${HOME}/.claude/skills"
TMP="$(mktemp -d)"
git clone --depth 1 https://github.com/tradermonty/claude-trading-skills.git "$TMP/cts"
mkdir -p "$DEST"
cp -r "$TMP/cts/skills/"* "$DEST/"
rm -rf "$TMP"
echo "Installed $(ls "$DEST" | wc -l) skills into $DEST"
