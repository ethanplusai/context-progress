#!/usr/bin/env node
// context-progress: render a colored context-window bar under the Claude Code
// prompt. Wired up via the `statusLine` setting in ~/.claude/settings.json —
// Claude Code pipes a JSON event to this script's stdin each refresh, and
// whatever we write to stdout becomes the status line.
//
// 100% means "context is full enough that auto-compact is imminent" — not
// "the absolute window is full". We normalize remaining_percentage against
// the auto-compact buffer so the bar reaches red right when it matters.

const path = require('node:path');

const AUTO_COMPACT_BUFFER_PCT = 16.5;
const BAR_WIDTH = 10;
const STDIN_TIMEOUT_MS = 3000;

const stdinTimeout = setTimeout(() => process.exit(0), STDIN_TIMEOUT_MS);

let input = '';
process.stdin.setEncoding('utf8');
process.stdin.on('data', (chunk) => { input += chunk; });
process.stdin.on('end', () => {
  clearTimeout(stdinTimeout);
  try {
    const data = JSON.parse(input || '{}');
    const model = data.model?.display_name || 'Claude';
    const cwd = data.workspace?.current_dir || data.cwd || process.cwd();
    const dirName = path.basename(cwd);

    const remaining = data.context_window?.remaining_percentage;
    const usedRaw = data.context_window?.used_percentage;

    let ctx = '';
    let used = null;
    if (remaining != null) {
      const usableRemaining = Math.max(
        0,
        ((remaining - AUTO_COMPACT_BUFFER_PCT) / (100 - AUTO_COMPACT_BUFFER_PCT)) * 100,
      );
      used = Math.max(0, Math.min(100, Math.round(100 - usableRemaining)));
    } else if (usedRaw != null) {
      used = Math.max(0, Math.min(100, Math.round(usedRaw)));
    }

    if (used != null) {
      const filled = Math.floor(used / (100 / BAR_WIDTH));
      const bar = '█'.repeat(filled) + '░'.repeat(BAR_WIDTH - filled);

      let color;
      if (used < 50) color = '\x1b[32m';
      else if (used < 65) color = '\x1b[33m';
      else if (used < 80) color = '\x1b[38;5;208m';
      else color = '\x1b[31m';
      const reset = '\x1b[0m';
      ctx = `${color}[${bar} ${used}%]${reset}`;
    }

    const dim = '\x1b[2m';
    const reset = '\x1b[0m';
    const parts = [];
    if (ctx) parts.push(ctx);
    parts.push(`${dim}${model}${reset}`);
    if (dirName) parts.push(`${dim}${dirName}${reset}`);
    process.stdout.write(parts.join('  '));
  } catch {
    // Never break the host's status-line render
  }
  process.exit(0);
});
