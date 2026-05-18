#!/usr/bin/env bash
# Fixture test for statusline.js. Pipes representative JSON into the script
# and asserts the output contains the expected segments. No install needed.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT/statusline.js"

fail=0
total=0

run_case() {
  local name="$1" json="$2" expect="$3"
  total=$((total + 1))
  local out
  out="$(printf '%s' "$json" | node "$SCRIPT" 2>&1 || true)"
  if [[ "$out" == *"$expect"* ]]; then
    printf 'ok   %s\n' "$name"
  else
    printf 'FAIL %s\n     expected substring: %q\n     got: %q\n' "$name" "$expect" "$out"
    fail=$((fail + 1))
  fi
}

# Plenty of context left: bar should read very low after autocompact-buffer
# normalization (remaining 90 → usable 88 → used 12) and be green.
run_case "low usage shows green percentage" \
  '{"model":{"display_name":"Opus"},"workspace":{"current_dir":"/tmp/demo"},"context_window":{"remaining_percentage":90}}' \
  '12%]'

# Near auto-compact: remaining 20 → usable ~4 → used ~96 → red.
run_case "near auto-compact shows high percentage" \
  '{"model":{"display_name":"Opus"},"workspace":{"current_dir":"/tmp/demo"},"context_window":{"remaining_percentage":20}}' \
  '96%]'

# Model + dir appear.
run_case "model name appears in output" \
  '{"model":{"display_name":"Opus"},"workspace":{"current_dir":"/tmp/demo"},"context_window":{"remaining_percentage":50}}' \
  'Opus'
run_case "dirname appears in output" \
  '{"model":{"display_name":"Opus"},"workspace":{"current_dir":"/tmp/demo-proj"},"context_window":{"remaining_percentage":50}}' \
  'demo-proj'

# No context_window field at all — script must still emit model/dir, never crash.
run_case "missing context_window does not crash" \
  '{"model":{"display_name":"Sonnet"},"workspace":{"current_dir":"/x"}}' \
  'Sonnet'

# Malformed input — script must exit cleanly with no exception.
run_case "malformed JSON exits silently" \
  'not-json' \
  ''

# Falls back to used_percentage if remaining_percentage absent.
run_case "used_percentage fallback" \
  '{"model":{"display_name":"Opus"},"workspace":{"current_dir":"/tmp/d"},"context_window":{"used_percentage":42}}' \
  '42%]'

printf '\n%d/%d passed\n' "$((total - fail))" "$total"
exit "$fail"
