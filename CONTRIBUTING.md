# Contributing

Bug reports, feature suggestions, and PRs are welcome. context-progress is
a small utility so the bar is low — open an issue if you're not sure
something fits.

## Repo layout

```
statusline.js              the actual product. one Node script, no deps.
install.sh / uninstall.sh  bash wrappers. only call into Node helpers below.
scripts/settings.js        edits ~/.claude/settings.json
scripts/codex-config.js    edits ~/.codex/config.toml
test/test.sh               fixture + integration suite
```

The bash scripts are intentionally thin — all JSON/TOML manipulation
lives in the Node helpers so it's testable in isolation.

## Running tests

Requires **Node 16+** and **bash**. No other dependencies.

```sh
./test/test.sh
```

You should see all cases printed as `ok` and a final `N/N passed` line.
Tests are isolated — they never touch your real `~/.claude/settings.json`
or `~/.codex/config.toml` (they use `mktemp` + `CLAUDE_SETTINGS` /
`CODEX_CONFIG` env overrides).

CI runs on Ubuntu and macOS across Node 16/18/20/22, plus an end-to-end
`install -> idempotent re-install -> uninstall` dry-run. See
`.github/workflows/ci.yml`.

## Supported environments

| Environment        | Status                                                           |
|--------------------|------------------------------------------------------------------|
| macOS (bash 3.2+)  | First-class. Tested in CI.                                       |
| Linux (bash 4+)    | First-class. Tested in CI.                                       |
| Windows (Git Bash) | Unverified. `statusline.js` is portable Node; `install.sh` is bash. |

If you run on Windows and the manual-install path works (or doesn't),
please file an issue — happy to keep the docs honest.

## What we'll happily take

- Bug fixes and CI improvements.
- Codex command-backed status-line support, once
  [openai/codex#17827](https://github.com/openai/codex/issues/17827)
  lands.
- A `--width N` flag for the bar, or other small UX knobs that don't
  expand the dependency surface (no npm install, no node\_modules).
- Better Windows support (PowerShell installer, etc.) — needs someone
  who can actually test it.

## What we'll probably decline

- A config file. The script is tiny; if you want a different look,
  fork it.
- npm packaging. The whole point is "one Node script, no install
  step." We already have a one-line install.
- Anything that requires another runtime (Python, Go, etc.).

## Code style

- No external dependencies. Node built-ins only.
- The bash scripts target Bash 3.2 (macOS default). Avoid `mapfile`,
  associative arrays, etc.
- `set -euo pipefail` in all bash scripts. Optional steps wrap calls
  in `if` to keep `set -e` from aborting on failure.
- Atomic writes for all config-file mutations (temp file + `rename()`).

## Releases

Versions tagged as `vMAJOR.MINOR.PATCH`. No formal cadence — when
something material lands, we cut a tag. Breaking changes (statusLine
behavior, install paths) bump MAJOR; new env vars or features bump
MINOR; bug fixes bump PATCH.

There's no auto-update — installs are pinned to whatever commit you
cloned. To upgrade: `git pull && ./install.sh`.
