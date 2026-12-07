#!/usr/bin/env bash
# Install Claude Trading Skills (tradermonty/claude-trading-skills, MIT) for Claude Code.
set -euo pipefail
DEST="${HOME}/.claude/skills"
TMP="$(mktemp -d)"
git clone --depth 1 https://github.com/tradermonty/claude-trading-skills.git "$TMP/cts"
mkdir -p "$DEST"
cp -r "$TMP/cts/skills/"* "$DEST/"
# day-trader-skill (Jakeschincariol/day-trader-skill, MIT): 11 trader-* skills incl. trader-timemachine
git clone --depth 1 https://github.com/Jakeschincariol/day-trader-skill.git "$TMP/dts"
cp -r "$TMP/dts/"trader-* "$DEST/"
rm -rf "$TMP"
echo "Installed $(ls "$DEST" | wc -l) skills into $DEST"
