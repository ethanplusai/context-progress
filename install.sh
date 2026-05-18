#!/usr/bin/env bash
# context-progress installer.
#
# Wires statusline.js into Claude Code's `statusLine` setting. Respects any
# pre-existing statusLine entry — won't clobber an Orcha/ccstatusline/etc
# install.
#
# Safe local testing without touching real settings:
#   CLAUDE_SETTINGS=$(mktemp) ./install.sh
#   cat "$CLAUDE_SETTINGS"
#
# Codex CLI doesn't have a command-backed statusLine hook as of mid-2026
# (see openai/codex#17827, #20140, #20244). If `codex` is on PATH we print
# the recommended ~/.codex/config.toml snippet for Codex's built-in
# status_line items and exit without touching that file.

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT_SRC="$REPO_DIR/statusline.js"
INSTALL_DIR="${CONTEXT_PROGRESS_DIR:-$HOME/.config/context-progress}"
SCRIPT_DST="$INSTALL_DIR/statusline.js"
CLAUDE_SETTINGS="${CLAUDE_SETTINGS:-$HOME/.claude/settings.json}"

err()  { printf 'context-progress: %s\n' "$*" >&2; }
info() { printf 'context-progress: %s\n' "$*"; }

if [[ ! -f "$SCRIPT_SRC" ]]; then
  err "statusline.js not found at $SCRIPT_SRC"
  exit 1
fi

find_node() {
  if [[ -n "${NODE_BIN:-}" && -x "$NODE_BIN" ]]; then
    printf '%s' "$NODE_BIN"; return 0
  fi
  if command -v node >/dev/null 2>&1; then
    command -v node; return 0
  fi
  local nvm_dir="${NVM_DIR:-$HOME/.nvm}"
  if [[ -d "$nvm_dir/versions/node" ]]; then
    local latest
    latest="$(ls -1 "$nvm_dir/versions/node" 2>/dev/null | sort -V | tail -n1 || true)"
    if [[ -n "$latest" && -x "$nvm_dir/versions/node/$latest/bin/node" ]]; then
      printf '%s' "$nvm_dir/versions/node/$latest/bin/node"; return 0
    fi
  fi
  for candidate in /opt/homebrew/bin/node /usr/local/bin/node /usr/bin/node; do
    [[ -x "$candidate" ]] && { printf '%s' "$candidate"; return 0; }
  done
  return 1
}

NODE_PATH="$(find_node || true)"
if [[ -z "$NODE_PATH" ]]; then
  err "could not find a node binary."
  err "install Node.js 16+ (https://nodejs.org) or set NODE_BIN=/path/to/node and retry."
  exit 1
fi
info "using node at $NODE_PATH"

mkdir -p "$INSTALL_DIR"
cp "$SCRIPT_SRC" "$SCRIPT_DST"
chmod +x "$SCRIPT_DST"
info "installed script to $SCRIPT_DST"

mkdir -p "$(dirname "$CLAUDE_SETTINGS")"
# Seed an empty/missing/invalid settings file with {} so jq has something to read.
if [[ ! -s "$CLAUDE_SETTINGS" ]] || ! "$NODE_PATH" -e 'JSON.parse(require("fs").readFileSync(process.argv[1],"utf8"))' "$CLAUDE_SETTINGS" 2>/dev/null; then
  printf '{}\n' > "$CLAUDE_SETTINGS"
fi

CMD="$NODE_PATH $SCRIPT_DST"

if command -v jq >/dev/null 2>&1; then
  EXISTING="$(jq -r 'if .statusLine then (.statusLine.command // "<unknown>") else "" end' "$CLAUDE_SETTINGS" 2>/dev/null || printf '')"
  if [[ -n "$EXISTING" ]]; then
    info "settings.json already has a statusLine: $EXISTING"
    info "leaving it alone. remove it manually if you want context-progress to take over:"
    info "  jq 'del(.statusLine)' \"$CLAUDE_SETTINGS\" > /tmp/s && mv /tmp/s \"$CLAUDE_SETTINGS\""
  else
    TMP="$(mktemp)"
    jq --arg cmd "$CMD" '.statusLine = {type: "command", command: $cmd}' "$CLAUDE_SETTINGS" > "$TMP"
    mv "$TMP" "$CLAUDE_SETTINGS"
    info "wrote statusLine entry to $CLAUDE_SETTINGS"
  fi
else
  if grep -q '"statusLine"' "$CLAUDE_SETTINGS" 2>/dev/null; then
    info "settings.json already has a statusLine entry (jq not installed, can't show value)."
    info "leaving it alone. install jq for nicer handling, or remove the entry manually."
  else
    info "jq not installed — falling back to a node-based merge."
    "$NODE_PATH" -e '
      const fs = require("fs");
      const f = process.argv[1];
      const cmd = process.argv[2];
      let data = {};
      try { data = JSON.parse(fs.readFileSync(f, "utf8") || "{}"); } catch {}
      data.statusLine = { type: "command", command: cmd };
      fs.writeFileSync(f, JSON.stringify(data, null, 2) + "\n");
    ' "$CLAUDE_SETTINGS" "$CMD"
    info "wrote statusLine entry to $CLAUDE_SETTINGS"
  fi
fi

if command -v codex >/dev/null 2>&1; then
  info ""
  info "codex detected. it has no command-backed statusLine (yet), but you"
  info "can enable its built-in context display by adding this to ~/.codex/config.toml:"
  printf '\n  [tui]\n  status_line = ["model", "context_usage", "current_dir", "git_branch"]\n\n'
  info "we don't auto-edit ~/.codex/config.toml. track openai/codex#17827 for"
  info "command-backed statusline support — when it lands we'll wire this script in too."
fi

info "done. start a fresh \`claude\` session to see the bar."
