#!/usr/bin/env bash
# context-progress uninstaller.
#
# Removes the statusLine entry from Claude Code settings and deletes the
# installed script directory. Respects CLAUDE_SETTINGS for safe testing.
# Only removes the statusLine entry if it points at our install dir — won't
# touch a third-party statusLine you set up after us.

set -euo pipefail

INSTALL_DIR="${CONTEXT_PROGRESS_DIR:-$HOME/.config/context-progress}"
CLAUDE_SETTINGS="${CLAUDE_SETTINGS:-$HOME/.claude/settings.json}"

info() { printf 'context-progress: %s\n' "$*"; }

if [[ -f "$CLAUDE_SETTINGS" ]]; then
  if command -v jq >/dev/null 2>&1; then
    EXISTING_CMD="$(jq -r '.statusLine.command // ""' "$CLAUDE_SETTINGS" 2>/dev/null || printf '')"
    if [[ "$EXISTING_CMD" == *"$INSTALL_DIR"* ]]; then
      TMP="$(mktemp)"
      jq 'del(.statusLine)' "$CLAUDE_SETTINGS" > "$TMP"
      mv "$TMP" "$CLAUDE_SETTINGS"
      info "removed statusLine entry from $CLAUDE_SETTINGS"
    elif [[ -n "$EXISTING_CMD" ]]; then
      info "settings.json statusLine points elsewhere ($EXISTING_CMD) — leaving it alone."
    fi
  else
    info "jq not installed — open $CLAUDE_SETTINGS and remove the statusLine block manually if needed."
  fi
fi

if [[ -d "$INSTALL_DIR" ]]; then
  rm -rf "$INSTALL_DIR"
  info "removed $INSTALL_DIR"
fi

info "done."
