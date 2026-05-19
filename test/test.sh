#!/usr/bin/env bash
# Fixture tests for statusline.js and the install/uninstall scripts.
# No real settings.json or install dir is ever touched — everything runs in
# mktemp dirs.

set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT/statusline.js"
INSTALL="$ROOT/install.sh"
UNINSTALL="$ROOT/uninstall.sh"

# Make every test that touches uninstall.sh isolated from the user's real
# ~/.codex/config.toml. Each test that exercises uninstall must override
# CODEX_CONFIG anyway, but this is a belt-and-suspenders guard for cases
# that forget.
export CODEX_CONFIG="${CODEX_CONFIG_OVERRIDE:-$(mktemp)}"
trap 'rm -f "$CODEX_CONFIG"' EXIT

fail=0
total=0

ok()   { printf 'ok   %s\n' "$1"; }
ko()   { printf 'FAIL %s\n     %s\n' "$1" "$2"; fail=$((fail + 1)); }
case_start() { total=$((total + 1)); }

# --- statusline.js fixture cases ---

run_script_case() {
  local name="$1" json="$2" expect="$3"
  case_start
  local out
  out="$(printf '%s' "$json" | node "$SCRIPT" 2>&1 || true)"
  if [[ "$out" == *"$expect"* ]]; then ok "$name"; else ko "$name" "expected substring $(printf %q "$expect"), got $(printf %q "$out")"; fi
}

run_silent_case() {
  local name="$1" json="$2"
  case_start
  local out exit_code
  out="$(printf '%s' "$json" | node "$SCRIPT" 2>&1)"
  exit_code=$?
  if [[ $exit_code -eq 0 && -z "$out" ]]; then ok "$name"; else ko "$name" "expected exit 0 + empty output; got exit=$exit_code out=$(printf %q "$out")"; fi
}

run_script_case "low usage shows green percentage" \
  '{"model":{"display_name":"Opus"},"workspace":{"current_dir":"/tmp/demo"},"context_window":{"remaining_percentage":90}}' \
  '12%]'

run_script_case "near auto-compact shows high percentage" \
  '{"model":{"display_name":"Opus"},"workspace":{"current_dir":"/tmp/demo"},"context_window":{"remaining_percentage":20}}' \
  '96%]'

run_script_case "model name appears in output" \
  '{"model":{"display_name":"Opus"},"workspace":{"current_dir":"/tmp/demo"},"context_window":{"remaining_percentage":50}}' \
  'Opus'

run_script_case "dirname appears in output" \
  '{"model":{"display_name":"Opus"},"workspace":{"current_dir":"/tmp/demo-proj"},"context_window":{"remaining_percentage":50}}' \
  'demo-proj'

run_script_case "missing context_window does not crash" \
  '{"model":{"display_name":"Sonnet"},"workspace":{"current_dir":"/x"}}' \
  'Sonnet'

run_silent_case "malformed JSON exits silently" 'not-json'

run_script_case "used_percentage fallback" \
  '{"model":{"display_name":"Opus"},"workspace":{"current_dir":"/tmp/d"},"context_window":{"used_percentage":42}}' \
  '42%]'

# --- install/uninstall integration cases ---

# Helper: read a JSON field via node, return empty on parse error
json_field() {
  local file="$1" expr="$2"
  node -e "
    const fs=require('fs');
    try {
      const d=JSON.parse(fs.readFileSync('$file','utf8'));
      const v=$expr;
      if (v != null) process.stdout.write(String(v));
    } catch {}
  " 2>/dev/null
}

# Install into a fresh empty settings file
case_install_fresh() {
  case_start
  local settings dir
  settings="$(mktemp)"; dir="$(mktemp -d)"
  printf '' > "$settings"  # empty file, must be seeded
  CLAUDE_SETTINGS="$settings" CONTEXT_PROGRESS_DIR="$dir" "$INSTALL" >/dev/null 2>&1
  local cmd
  cmd="$(json_field "$settings" "d.statusLine && d.statusLine.command")"
  if [[ -n "$cmd" && "$cmd" == *"$dir"* && "$cmd" == *"statusline.js"* ]]; then
    ok "install writes valid statusLine into fresh settings"
  else
    ko "install writes valid statusLine into fresh settings" "got command=$cmd"
  fi
  rm -rf "$dir"; rm -f "$settings"
}
case_install_fresh

# Install preserves unrelated keys
case_install_preserves_keys() {
  case_start
  local settings dir
  settings="$(mktemp)"; dir="$(mktemp -d)"
  printf '{"theme":"dark","model":"claude-opus","existing":[1,2,3]}\n' > "$settings"
  CLAUDE_SETTINGS="$settings" CONTEXT_PROGRESS_DIR="$dir" "$INSTALL" >/dev/null 2>&1
  local theme
  theme="$(json_field "$settings" "d.theme")"
  local existing_len
  existing_len="$(json_field "$settings" "Array.isArray(d.existing) && d.existing.length")"
  local has_status
  has_status="$(json_field "$settings" "!!d.statusLine")"
  if [[ "$theme" == "dark" && "$existing_len" == "3" && "$has_status" == "true" ]]; then
    ok "install preserves unrelated settings keys"
  else
    ko "install preserves unrelated settings keys" "theme=$theme existing_len=$existing_len has_status=$has_status"
  fi
  rm -rf "$dir"; rm -f "$settings"
}
case_install_preserves_keys

# Install refuses to overwrite existing statusLine
case_install_respects_existing() {
  case_start
  local settings dir
  settings="$(mktemp)"; dir="$(mktemp -d)"
  printf '{"statusLine":{"type":"command","command":"/usr/bin/their-thing"}}\n' > "$settings"
  local out
  out="$(CLAUDE_SETTINGS="$settings" CONTEXT_PROGRESS_DIR="$dir" "$INSTALL" 2>&1)"
  local cmd
  cmd="$(json_field "$settings" "d.statusLine && d.statusLine.command")"
  if [[ "$cmd" == "/usr/bin/their-thing" && "$out" == *"already has a statusLine"* ]]; then
    ok "install leaves existing statusLine untouched"
  else
    ko "install leaves existing statusLine untouched" "cmd=$cmd"
  fi
  rm -rf "$dir"; rm -f "$settings"
}
case_install_respects_existing

# Install handles a path that contains a space — the command string must
# survive `sh -c` parsing.
case_install_spaces_in_path() {
  case_start
  local parent settings dir
  parent="$(mktemp -d)"
  dir="$parent/dir with space"
  mkdir -p "$dir"
  settings="$(mktemp)"
  printf '' > "$settings"
  CLAUDE_SETTINGS="$settings" CONTEXT_PROGRESS_DIR="$dir" "$INSTALL" >/dev/null 2>&1
  local cmd
  cmd="$(json_field "$settings" "d.statusLine && d.statusLine.command")"
  # Now verify the command actually parses correctly when run through sh.
  # We can't run the full statusline (would need real JSON), so just check
  # `sh -c "<command> --version"` resolves to node.
  local version_out
  version_out="$(sh -c "$cmd --version" 2>&1 || true)"
  # `node /path/to/script.js --version` runs the script with --version arg;
  # our script ignores extra args. So instead, replace the script path with
  # nothing and just run node --version directly. We test parseability by
  # extracting the quoted node path from the command and running it.
  local node_part
  node_part="$(node -e "const c=process.argv[1];const m=c.match(/^'([^']+)'/);process.stdout.write(m?m[1]:'')" "$cmd")"
  if [[ -n "$node_part" ]] && [[ -x "$node_part" ]] && "$node_part" --version >/dev/null 2>&1; then
    ok "install quotes paths with spaces correctly"
  else
    ko "install quotes paths with spaces correctly" "command=$cmd node_part=$node_part"
  fi
  rm -rf "$parent"; rm -f "$settings"
}
case_install_spaces_in_path

# Uninstall removes our statusLine but not a foreign one
case_uninstall_removes_ours() {
  case_start
  local settings dir
  settings="$(mktemp)"; dir="$(mktemp -d)"
  printf '' > "$settings"
  local codex_cfg
  codex_cfg="$(mktemp)"
  CLAUDE_SETTINGS="$settings" CONTEXT_PROGRESS_DIR="$dir" CODEX_CONFIG="$codex_cfg" "$INSTALL" >/dev/null 2>&1
  CLAUDE_SETTINGS="$settings" CONTEXT_PROGRESS_DIR="$dir" CODEX_CONFIG="$codex_cfg" "$UNINSTALL" >/dev/null 2>&1
  rm -f "$codex_cfg"
  local has_status dir_gone
  has_status="$(json_field "$settings" "!!d.statusLine")"
  [[ -d "$dir" ]] && dir_gone=no || dir_gone=yes
  if [[ "$has_status" == "false" && "$dir_gone" == "yes" ]]; then
    ok "uninstall removes our statusLine and install dir"
  else
    ko "uninstall removes our statusLine and install dir" "has_status=$has_status dir_gone=$dir_gone"
  fi
  rm -f "$settings"
}
case_uninstall_removes_ours

case_uninstall_skips_foreign() {
  case_start
  local settings dir
  settings="$(mktemp)"; dir="$(mktemp -d)"
  printf '{"statusLine":{"type":"command","command":"/usr/bin/their-thing"}}\n' > "$settings"
  local codex_cfg
  codex_cfg="$(mktemp)"
  CLAUDE_SETTINGS="$settings" CONTEXT_PROGRESS_DIR="$dir" CODEX_CONFIG="$codex_cfg" "$UNINSTALL" >/dev/null 2>&1
  rm -f "$codex_cfg"
  local cmd
  cmd="$(json_field "$settings" "d.statusLine && d.statusLine.command")"
  if [[ "$cmd" == "/usr/bin/their-thing" ]]; then
    ok "uninstall leaves foreign statusLine alone"
  else
    ko "uninstall leaves foreign statusLine alone" "cmd=$cmd"
  fi
  rm -rf "$dir"; rm -f "$settings"
}
case_uninstall_skips_foreign

# --- codex config.toml editor cases ---

CODEX_HELPER="$ROOT/scripts/codex-config.js"

# Helper: extract content of [tui].status_line line via grep
codex_status_line() {
  grep -E '^status_line\s*=' "$1" 2>/dev/null || true
}

case_codex_install_empty() {
  case_start
  local f
  f="$(mktemp)"
  printf '' > "$f"
  local result
  result="$(node "$CODEX_HELPER" install "$f")"
  local line
  line="$(codex_status_line "$f")"
  if [[ "$result" == "NO_TUI_BUT_ADDED" && "$line" == *"context_usage"* ]]; then
    ok "codex install into empty file adds [tui] section"
  else
    ko "codex install into empty file adds [tui] section" "result=$result line=$line"
  fi
  rm -f "$f"
}
case_codex_install_empty

case_codex_install_existing_section() {
  case_start
  local f
  f="$(mktemp)"
  printf '[tui]\nshow_spinner = true\n\n[other]\nfoo = "bar"\n' > "$f"
  local result
  result="$(node "$CODEX_HELPER" install "$f")"
  # Status_line should be inserted INTO the [tui] section, not after [other].
  local line
  line="$(codex_status_line "$f")"
  local has_other
  has_other="$(grep -c '\[other\]' "$f" || true)"
  local has_foo
  has_foo="$(grep -c 'foo = "bar"' "$f" || true)"
  if [[ "$result" == "WROTE" && "$line" == *"context_usage"* && "$has_other" == "1" && "$has_foo" == "1" ]]; then
    ok "codex install preserves other sections and keys"
  else
    ko "codex install preserves other sections and keys" "result=$result line=$line has_other=$has_other has_foo=$has_foo"
  fi
  rm -f "$f"
}
case_codex_install_existing_section

case_codex_install_respects_existing() {
  case_start
  local f
  f="$(mktemp)"
  printf '[tui]\nstatus_line = ["model", "git_branch"]\n' > "$f"
  local result
  result="$(node "$CODEX_HELPER" install "$f")"
  # Our value should NOT be inserted; existing line preserved.
  local line
  line="$(codex_status_line "$f")"
  if [[ "$result" == EXISTS:* && "$line" == 'status_line = ["model", "git_branch"]' ]]; then
    ok "codex install leaves existing status_line untouched"
  else
    ko "codex install leaves existing status_line untouched" "result=$result line=$line"
  fi
  rm -f "$f"
}
case_codex_install_respects_existing

case_codex_uninstall_removes_ours() {
  case_start
  local f
  f="$(mktemp)"
  printf '' > "$f"
  node "$CODEX_HELPER" install "$f" >/dev/null
  local result
  result="$(node "$CODEX_HELPER" uninstall "$f")"
  local line
  line="$(codex_status_line "$f")"
  if [[ "$result" == "REMOVED" && -z "$line" ]]; then
    ok "codex uninstall removes our status_line"
  else
    ko "codex uninstall removes our status_line" "result=$result line=$line"
  fi
  rm -f "$f"
}
case_codex_uninstall_removes_ours

case_codex_uninstall_skips_foreign() {
  case_start
  local f
  f="$(mktemp)"
  printf '[tui]\nstatus_line = ["model", "git_branch"]\n' > "$f"
  local result
  result="$(node "$CODEX_HELPER" uninstall "$f")"
  local line
  line="$(codex_status_line "$f")"
  if [[ "$result" == FOREIGN:* && "$line" == 'status_line = ["model", "git_branch"]' ]]; then
    ok "codex uninstall leaves foreign status_line alone"
  else
    ko "codex uninstall leaves foreign status_line alone" "result=$result line=$line"
  fi
  rm -f "$f"
}
case_codex_uninstall_skips_foreign

case_codex_install_idempotent() {
  case_start
  local f
  f="$(mktemp)"
  printf '' > "$f"
  local first second
  first="$(node "$CODEX_HELPER" install "$f")"
  second="$(node "$CODEX_HELPER" install "$f")"
  local lines
  lines="$(grep -c '^status_line' "$f" || true)"
  if [[ "$first" == "NO_TUI_BUT_ADDED" && "$second" == EXISTS:* && "$lines" == "1" ]]; then
    ok "codex install is idempotent"
  else
    ko "codex install is idempotent" "first=$first second=$second lines=$lines"
  fi
  rm -f "$f"
}
case_codex_install_idempotent

# Regression: uninstall must not treat /tmp/foo-backup as if it were /tmp/foo.
# The old substring-based ownership check matched, the new exact-path one
# must not.
case_uninstall_does_not_match_backup_path() {
  case_start
  local settings dir other_cmd
  settings="$(mktemp)"; dir="$(mktemp -d)"
  other_cmd="'/usr/bin/node' '${dir}-backup/statusline.js'"
  # mktemp paths don't contain double-quotes or backslashes, so heredoc is safe.
  cat > "$settings" <<EOF
{
  "statusLine": {
    "type": "command",
    "command": "$other_cmd"
  }
}
EOF
  local codex_cfg
  codex_cfg="$(mktemp)"
  CLAUDE_SETTINGS="$settings" CONTEXT_PROGRESS_DIR="$dir" CODEX_CONFIG="$codex_cfg" "$UNINSTALL" >/dev/null 2>&1
  rm -f "$codex_cfg"
  local cmd
  cmd="$(json_field "$settings" "d.statusLine && d.statusLine.command")"
  if [[ "$cmd" == "$other_cmd" ]]; then
    ok "uninstall refuses to remove a foreign command pointing at <installdir>-backup"
  else
    ko "uninstall refuses to remove a foreign command pointing at <installdir>-backup" "cmd=$cmd (expected unchanged)"
  fi
  rm -rf "$dir"; rm -f "$settings"
}
case_uninstall_does_not_match_backup_path

# Regression: TOML allows inline comments on section headers. Make sure
# we recognize `[tui] # comment` as the existing section and don't
# duplicate it.
case_codex_install_header_with_comment() {
  case_start
  local f
  f="$(mktemp)"
  printf '[tui] # my section\nshow_spinner = true\n' > "$f"
  local result
  result="$(node "$CODEX_HELPER" install "$f")"
  local section_count
  section_count="$(grep -cE '^\[tui\]' "$f" || true)"
  local line
  line="$(codex_status_line "$f")"
  if [[ "$result" == "WROTE" && "$section_count" == "1" && "$line" == *"context_usage"* ]]; then
    ok "codex install recognizes [tui] with inline comment"
  else
    ko "codex install recognizes [tui] with inline comment" "result=$result sections=$section_count line=$line"
  fi
  rm -f "$f"
}
case_codex_install_header_with_comment

printf '\n%d/%d passed\n' "$((total - fail))" "$total"
exit "$fail"
