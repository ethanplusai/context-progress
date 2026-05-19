# context-progress

A tiny status-line script that renders a colored context-window bar under
your AI coding agent's prompt.

![context-progress bar at four color thresholds](docs/preview.svg)

- **<50%** green · **50–65%** yellow · **65–80%** orange · **80%+** red
- The percentage is normalized to *usable* context: 100% lines up with the
  auto-compact threshold, not the absolute window.
- Single file, no dependencies, no npm install.

## Supported tools

| Tool        | What you get                                                                                                                                                                                                                                            | Status                |
|-------------|---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|-----------------------|
| Claude Code | The full custom bar from `statusline.js` — green/yellow/orange/red thresholds, normalized to the auto-compact buffer.                                                                                                                                   | ✅ tested in CI       |
| Codex CLI   | Codex's **built-in** `context_usage` indicator. Codex has no command-backed status-line hook yet ([openai/codex#17827](https://github.com/openai/codex/issues/17827)), so we can't run the same script there — but the installer optionally enables Codex's own context display so you still see progress. | ✅ tested in CI       |

| Platform | Status                                                                                                                       |
|----------|------------------------------------------------------------------------------------------------------------------------------|
| macOS    | ✅ Tested in CI (Node 16/18/20/22)                                                                                            |
| Linux    | ✅ Tested in CI (Node 16/18/20/22)                                                                                            |
| Windows  | ⚠️ **Unverified.** `statusline.js` is portable Node; `install.sh` is bash-only. Try the [manual install](#manual-install) under Git Bash or WSL and please [file an issue](https://github.com/ethanplusai/context-progress/issues/new) if it works or doesn't. |

When Codex grows a command-backed status-line hook we'll wire `statusline.js`
into it too.

## Install

Requires **Node 16+**.

**macOS / Linux:**

```sh
git clone https://github.com/ethanplusai/context-progress
cd context-progress
./install.sh
```

**Windows:** `install.sh` is bash-only. Use Git Bash or WSL to run it, or
[follow the manual setup](#manual-install) below. The script itself
(`statusline.js`) is cross-platform — Claude Code on Windows runs `statusLine`
commands through Git Bash, so once wired up it works.

What `install.sh` does:

1. Finds a Node binary in this order: `NODE_BIN` env → `which node` (absolute path
   only) → nvm (resolves your `default` alias and walks the alias chain) → nvm's
   latest installed → `/opt/homebrew/bin/node` → `/usr/local/bin/node` →
   `/usr/bin/node`. Verifies it's Node 16+ before continuing.
2. Copies `statusline.js` to `~/.config/context-progress/statusline.js`.
3. Atomically writes the `statusLine` block into `~/.claude/settings.json`,
   preserving any other keys. Both paths are shell-quoted, so directories with
   spaces (`~/Library/Application Support/...` etc.) work.
4. If a `statusLine` already exists, **leaves it alone** and tells you how to remove it.
5. If `codex` is on `$PATH`, asks (interactive **y/N** prompt) whether to also add
   `[tui].status_line = ["model", "context_usage", "current_dir", "git_branch"]`
   to `~/.codex/config.toml`. The added line is tagged with a
   `# added by context-progress` marker so `uninstall.sh` can remove only what
   we added, never user-customized config.

   Skip the prompt in non-interactive runs (CI, `curl | bash`) with the env var:

   ```sh
   CONTEXT_PROGRESS_INSTALL_CODEX=1 ./install.sh   # auto-yes
   CONTEXT_PROGRESS_INSTALL_CODEX=0 ./install.sh   # auto-no
   ```

Start a fresh `claude` session — the bar appears under the prompt.

### Manual install

If you'd rather not run the script, do it by hand:

```sh
mkdir -p ~/.config/context-progress
cp statusline.js ~/.config/context-progress/statusline.js
chmod +x ~/.config/context-progress/statusline.js
```

Then add this to `~/.claude/settings.json` (replace the node path with your own):

```json
{
  "statusLine": {
    "type": "command",
    "command": "'/usr/local/bin/node' '/Users/you/.config/context-progress/statusline.js'"
  }
}
```

The single-quotes around each path matter — Claude Code runs the command
through a shell, and paths with spaces fail otherwise.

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
