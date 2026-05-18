# context-progress

A tiny status-line script that renders a colored context-window bar under
your AI coding agent's prompt.

```
[██████░░░░ 62%]  Opus  my-project
```

- **<50%** green · **50–65%** yellow · **65–80%** orange · **80%+** red
- The percentage is normalized to *usable* context: 100% lines up with the
  auto-compact threshold, not the absolute window.
- Single file, no dependencies, no npm install.

## Supported tools

| Tool        | Support | How                                                                   |
|-------------|---------|-----------------------------------------------------------------------|
| Claude Code | ✅ Full  | Wires `statusline.js` into the `statusLine` setting in `settings.json` |
| Codex CLI   | ⚠️ Partial | Codex has no command-backed status-line yet ([openai/codex#17827](https://github.com/openai/codex/issues/17827), [#20140](https://github.com/openai/codex/issues/20140), [#20244](https://github.com/openai/codex/issues/20244)). We print the recommended `[tui].status_line` items for its built-in renderer. |

When Codex grows a command-backed status-line hook we'll wire `statusline.js`
into it the same way.

## Install

Requires **Node 16+**.

```sh
git clone https://github.com/ethanplusai/context-progress
cd context-progress
./install.sh
```

What `install.sh` does:

1. Finds a Node binary (`NODE_BIN` env → `which node` → nvm → common paths).
2. Copies `statusline.js` to `~/.config/context-progress/statusline.js`.
3. Writes the `statusLine` block into `~/.claude/settings.json`.
4. If a `statusLine` already exists, **leaves it alone** and tells you how to remove it.
5. If `codex` is on `$PATH`, prints the recommended `~/.codex/config.toml`
   snippet (we don't auto-edit the Codex config).

Start a fresh `claude` session — the bar appears under the prompt.

## Uninstall

```sh
./uninstall.sh
```

Removes the `statusLine` block (only if it points at our install dir) and
deletes `~/.config/context-progress/`.

## Test it without touching your real settings

Two ways:

**A. Run `install.sh` against a temp settings file:**

```sh
CLAUDE_SETTINGS=$(mktemp) CONTEXT_PROGRESS_DIR=$(mktemp -d) ./install.sh
cat "$CLAUDE_SETTINGS"
```

You'll see exactly the JSON that would be written to `~/.claude/settings.json`.
No risk to the real file.

**B. Exercise the script with a JSON fixture:**

```sh
./test/test.sh
```

Or feed it your own JSON directly:

```sh
echo '{"model":{"display_name":"Opus"},"workspace":{"current_dir":"/tmp/demo"},"context_window":{"remaining_percentage":42}}' | node statusline.js
```

You should see a colored bar print to stdout.

## How it works

Claude Code invokes the `statusLine` command on every refresh and pipes
a JSON event to its stdin describing the current session — model, cwd,
context-window usage, etc. The script reads stdin, formats one line, writes
it to stdout. CC renders that line under the prompt.

Full schema: <https://code.claude.com/docs/en/statusline>

## Already have a status-line tool installed?

`install.sh` will detect any existing `statusLine` entry in your
`settings.json` and refuse to overwrite it. Remove the existing entry first
if you want context-progress to take over:

```sh
jq 'del(.statusLine)' ~/.claude/settings.json > /tmp/s && mv /tmp/s ~/.claude/settings.json
./install.sh
```

## License

MIT — see [LICENSE](LICENSE).
