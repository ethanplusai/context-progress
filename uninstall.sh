#!/usr/bin/env bash
# context-progress uninstaller. Removes the statusLine entry from Claude Code
# settings only if it points at our install dir, then deletes the install dir.
# Honors the same env overrides as install.sh.

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HELPER="$REPO_DIR/scripts/settings.js"
CODEX_HELPER="$REPO_DIR/scripts/codex-config.js"
INSTALL_DIR="${CONTEXT_PROGRESS_DIR:-$HOME/.config/context-progress}"
CLAUDE_SETTINGS="${CLAUDE_SETTINGS:-$HOME/.claude/settings.json}"
CODEX_CONFIG="${CODEX_CONFIG:-$HOME/.codex/config.toml}"

info() { printf 'context-progress: %s\n' "$*"; }
err()  { printf 'context-progress: %s\n' "$*" >&2; }

find_node_for_uninstall() {
  if [[ -n "${NODE_BIN:-}" && -x "$NODE_BIN" ]]; then
    printf '%s' "$NODE_BIN"; return 0
  fi
  if command -v node >/dev/null 2>&1; then
    local n
    n="$(command -v node)"
    [[ "$n" == /* ]] && { printf '%s' "$n"; return 0; }
  fi
  for candidate in /opt/homebrew/bin/node /usr/local/bin/node /usr/bin/node; do
    [[ -x "$candidate" ]] && { printf '%s' "$candidate"; return 0; }
  done
  return 1
}

if [[ -f "$CLAUDE_SETTINGS" && -f "$HELPER" ]]; then
  NODE_PATH="$(find_node_for_uninstall || true)"
  if [[ -z "$NODE_PATH" ]]; then
    err "node not found — open $CLAUDE_SETTINGS and remove the statusLine block manually."
  else
    RESULT="$("$NODE_PATH" "$HELPER" uninstall "$CLAUDE_SETTINGS" "$INSTALL_DIR")"
    case "$RESULT" in
      REMOVED)        info "removed statusLine entry from $CLAUDE_SETTINGS" ;;
      NO_STATUSLINE)  info "no statusLine entry to remove" ;;
      FOREIGN:*)      info "settings.json statusLine points elsewhere (${RESULT#FOREIGN:}) — leaving it alone." ;;
      *)              err "unexpected uninstaller result: $RESULT" ;;
    esac
  fi
fi

if [[ -f "$CODEX_CONFIG" && -f "$CODEX_HELPER" ]]; then
  NODE_PATH="${NODE_PATH:-$(find_node_for_uninstall || true)}"
  if [[ -n "$NODE_PATH" ]]; then
    # Codex cleanup is best-effort — never let a failure here block the
    # main uninstall (the `|| true` keeps set -e quiet, the if-test
    # catches the non-zero exit explicitly).
    if CODEX_RESULT="$("$NODE_PATH" "$CODEX_HELPER" uninstall "$CODEX_CONFIG" 2>&1)"; then
      case "$CODEX_RESULT" in
        REMOVED)          info "removed our [tui].status_line from $CODEX_CONFIG" ;;
        NO_STATUS_LINE)   ;;
        FOREIGN:*)        info "codex config status_line is not ours (${CODEX_RESULT#FOREIGN:}) — leaving it alone." ;;
        *)                err "unexpected codex uninstall result: $CODEX_RESULT" ;;
      esac
    else
      err "codex cleanup failed (continuing): $CODEX_RESULT"
    fi
  fi
fi

if [[ -d "$INSTALL_DIR" ]]; then
  rm -rf "$INSTALL_DIR"
  info "removed $INSTALL_DIR"
fi

info "done."
