#!/usr/bin/env bash
# context-meter installer.
#
# Wires statusline.js into Claude Code's `statusLine` setting. Respects any
# pre-existing statusLine entry — won't clobber an Orcha/ccstatusline/etc.
# install.
#
# Env overrides (useful for testing and packaging):
#   NODE_BIN=/path/to/node           pin a specific Node binary
#   CONTEXT_METER_DIR=/some/dir   where to install the script
#   CLAUDE_SETTINGS=/some/file       settings.json path (e.g. $(mktemp))
#
# Codex CLI has no command-backed statusLine yet (openai/codex#17827, #20140,
# #20244). If `codex` is on PATH we prompt before editing ~/.codex/config.toml
# to enable Codex's built-in context_usage item. Set
# CONTEXT_METER_INSTALL_CODEX=1 to skip the prompt (non-interactive installs).

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT_SRC="$REPO_DIR/statusline.js"
HELPER="$REPO_DIR/scripts/settings.js"
CODEX_HELPER="$REPO_DIR/scripts/codex-config.js"
INSTALL_DIR="${CONTEXT_METER_DIR:-$HOME/.config/context-meter}"
SCRIPT_DST="$INSTALL_DIR/statusline.js"
CLAUDE_SETTINGS="${CLAUDE_SETTINGS:-$HOME/.claude/settings.json}"
CODEX_CONFIG="${CODEX_CONFIG:-$HOME/.codex/config.toml}"

err()  { printf 'context-meter: %s\n' "$*" >&2; }
info() { printf 'context-meter: %s\n' "$*"; }

if [[ ! -f "$SCRIPT_SRC" ]]; then
  err "statusline.js not found at $SCRIPT_SRC"
  exit 1
fi
if [[ ! -f "$HELPER" ]]; then
  err "scripts/settings.js not found at $HELPER"
  exit 1
fi

# Locate a Node binary that will work when Claude Code invokes the command
# from a non-interactive shell (so $PATH is bare). Order:
#   1) NODE_BIN env override
#   2) `which node` if it's an absolute path
#   3) nvm's default alias (chain-resolved), then nvm's latest installed
#   4) common system paths
find_node() {
  if [[ -n "${NODE_BIN:-}" && -x "$NODE_BIN" ]]; then
    printf '%s' "$NODE_BIN"; return 0
  fi
  if command -v node >/dev/null 2>&1; then
    local n
    n="$(command -v node)"
    [[ "$n" == /* ]] && { printf '%s' "$n"; return 0; }
  fi
  local nvm_dir="${NVM_DIR:-$HOME/.nvm}"
  if [[ -d "$nvm_dir/versions/node" ]]; then
    if [[ -f "$nvm_dir/alias/default" ]]; then
      local alias_val depth=0
      alias_val="$(tr -d '[:space:]' < "$nvm_dir/alias/default" 2>/dev/null || true)"
      while [[ -n "$alias_val" && -f "$nvm_dir/alias/$alias_val" && $depth -lt 5 ]]; do
        alias_val="$(tr -d '[:space:]' < "$nvm_dir/alias/$alias_val" 2>/dev/null || true)"
        depth=$((depth + 1))
      done
      if [[ -n "$alias_val" ]]; then
        alias_val="${alias_val#v}"
        local exact="$nvm_dir/versions/node/v$alias_val/bin/node"
        if [[ -x "$exact" ]]; then
          printf '%s' "$exact"; return 0
        fi
        # Iterate matching version dirs directly — safer than parsing ls output.
        local prefix_match=""
        local candidate base
        for candidate in "$nvm_dir/versions/node/v${alias_val}"*/; do
          [[ -d "$candidate" ]] || continue
          base="${candidate%/}"
          base="${base##*/}"
          # Confirm the suffix is empty or a dot-delimited version tail.
          if [[ "$base" =~ ^v${alias_val//./\\.}(\..*)?$ ]]; then
            printf '%s\n' "$base"
          fi
        done > /tmp/cp-nvm-$$ 2>/dev/null || true
        if [[ -s /tmp/cp-nvm-$$ ]]; then
          prefix_match="$(sort -V < /tmp/cp-nvm-$$ | tail -n1)"
        fi
        rm -f /tmp/cp-nvm-$$
        if [[ -n "$prefix_match" && -x "$nvm_dir/versions/node/$prefix_match/bin/node" ]]; then
          printf '%s' "$nvm_dir/versions/node/$prefix_match/bin/node"; return 0
        fi
      fi
    fi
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

NODE_MAJOR="$("$NODE_PATH" -e 'process.stdout.write(String(process.versions.node.split(".")[0]))' 2>/dev/null || printf '0')"
if [[ "$NODE_MAJOR" -lt 16 ]]; then
  err "found node at $NODE_PATH but it's v$NODE_MAJOR — context-meter needs Node 16+."
  exit 1
fi
info "using node at $NODE_PATH (v$NODE_MAJOR)"

mkdir -p "$INSTALL_DIR"
cp "$SCRIPT_SRC" "$SCRIPT_DST"
chmod +x "$SCRIPT_DST"
info "installed script to $SCRIPT_DST"

mkdir -p "$(dirname "$CLAUDE_SETTINGS")"

RESULT="$("$NODE_PATH" "$HELPER" install "$CLAUDE_SETTINGS" "$NODE_PATH" "$SCRIPT_DST")"

case "$RESULT" in
  WROTE)
    info "wrote statusLine entry to $CLAUDE_SETTINGS"
    ;;
  EXISTS:*)
    info "settings.json already has a statusLine: ${RESULT#EXISTS:}"
    info "leaving it alone. to switch to context-meter, remove the existing"
    info "  entry first (open $CLAUDE_SETTINGS and delete the statusLine block)."
    ;;
  *)
    err "unexpected installer result: $RESULT"
    exit 1
    ;;
esac

if command -v codex >/dev/null 2>&1; then
  info ""
  info "codex detected. codex has no command-backed statusLine yet"
  info "(openai/codex#17827), so we can't render the same custom bar there."
  info "but we can enable codex's own built-in context_usage display by"
  info "editing $CODEX_CONFIG to set:"
  printf '\n  [tui]\n  status_line = ["model", "context_usage", "current_dir", "git_branch"]\n\n'

  do_codex=""
  if [[ -n "${CONTEXT_METER_INSTALL_CODEX:-}" ]]; then
    case "${CONTEXT_METER_INSTALL_CODEX}" in
      1|yes|true|y) do_codex=yes ;;
      *)            do_codex=no ;;
    esac
  elif [[ -t 0 ]]; then
    printf 'context-meter: edit %s now? [y/N] ' "$CODEX_CONFIG"
    read -r reply || reply=""
    case "$reply" in
      y|Y|yes|YES) do_codex=yes ;;
      *)           do_codex=no ;;
    esac
  else
    info "(non-interactive shell — skipping codex prompt. set"
    info "CONTEXT_METER_INSTALL_CODEX=1 to enable, or run install.sh in a tty.)"
    do_codex=no
  fi

  if [[ "$do_codex" == "yes" ]]; then
    mkdir -p "$(dirname "$CODEX_CONFIG")"
    # Codex is optional — log failures but never abort the CC install.
    if CODEX_RESULT="$("$NODE_PATH" "$CODEX_HELPER" install "$CODEX_CONFIG" 2>&1)"; then
      case "$CODEX_RESULT" in
        WROTE|NO_TUI_BUT_ADDED) info "updated $CODEX_CONFIG" ;;
        EXISTS:*) info "$CODEX_CONFIG already has [tui].status_line: ${CODEX_RESULT#EXISTS:}"
                  info "leaving codex config alone." ;;
        *) err "unexpected codex result: $CODEX_RESULT" ;;
      esac
    else
      err "codex install failed (continuing): $CODEX_RESULT"
    fi
  else
    info "skipped codex config. add the snippet above manually if you want it."
  fi
fi

info "done. start a fresh \`claude\` session to see the bar."
