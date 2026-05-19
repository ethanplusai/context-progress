#!/usr/bin/env node
// Internal helper: edit ~/.codex/config.toml to enable Codex's built-in
// context-usage status line. We only touch [tui].status_line — everything
// else in the file is preserved byte-for-byte.
//
// Codex has no command-backed statusLine hook (yet — openai/codex#17827).
// Until it does, this is the best we can do for Codex: turn on their
// built-in context_usage item.
//
// Usage:
//   codex-config.js install   <config-toml>
//   codex-config.js uninstall <config-toml>
//
// Stdout:
//   install: WROTE | EXISTS:<line> | NO_TUI_BUT_ADDED
//   uninstall: REMOVED | NO_STATUS_LINE | FOREIGN:<line>

const fs = require('node:fs');

const SECTION_HEADER = '[tui]';
const STATUS_LINE_KEY = 'status_line';
const OUR_VALUE = '["model", "context_usage", "current_dir", "git_branch"]';
const OUR_LINE = `${STATUS_LINE_KEY} = ${OUR_VALUE}`;
const MARKER = ' # added by context-progress';

function readFileOrEmpty(file) {
  try { return fs.readFileSync(file, 'utf8'); } catch { return ''; }
}

function writeAtomic(file, contents) {
  const tmp = file + '.context-progress.tmp';
  fs.writeFileSync(tmp, contents);
  fs.renameSync(tmp, file);
}

// Strip a TOML trailing comment ("# foo" outside string literals) and trim.
// TOML headers and bare keys never contain '#' or '"', so a naive split on
// '#' is safe for the lines we care about.
function stripTrailingComment(line) {
  const hash = line.indexOf('#');
  return (hash === -1 ? line : line.slice(0, hash)).trim();
}

// Match any TOML table header `[name]` or array-of-tables `[[name]]`, with
// optional surrounding whitespace and an optional trailing # comment.
function isTableHeader(line) {
  const stripped = stripTrailingComment(line);
  return /^\[\[?[^\[\]]+\]\]?$/.test(stripped);
}

// Find the [tui] section bounds in `lines`. Returns {start, end} where
// `start` is the index of the `[tui]` header line and `end` is one past
// the last line of the section (i.e. the next table header, or
// lines.length). Returns null if no [tui] section exists.
function findTuiSection(lines) {
  let start = -1;
  for (let i = 0; i < lines.length; i++) {
    if (stripTrailingComment(lines[i]) === SECTION_HEADER) { start = i; break; }
  }
  if (start === -1) return null;
  let end = lines.length;
  for (let i = start + 1; i < lines.length; i++) {
    if (isTableHeader(lines[i])) { end = i; break; }
  }
  return { start, end };
}

// Within a [tui] section's line range, find any line matching `key = ...`.
// Returns the line index, or -1.
function findKeyLine(lines, sectionStart, sectionEnd, key) {
  const re = new RegExp(`^\\s*${key}\\s*=`);
  for (let i = sectionStart + 1; i < sectionEnd; i++) {
    if (re.test(lines[i])) return i;
  }
  return -1;
}

function cmdInstall(file) {
  const raw = readFileOrEmpty(file);
  const lines = raw.length ? raw.split('\n') : [];
  // raw.split('\n') on "a\nb\n" yields ["a","b",""] — last empty represents
  // the trailing newline. Track whether we should preserve it.
  const hadTrailingNewline = raw.endsWith('\n') || raw.length === 0;

  // Work on a copy without the trailing empty placeholder, re-add at end.
  let working = lines.slice();
  if (hadTrailingNewline && working.length > 0 && working[working.length - 1] === '') {
    working.pop();
  }

  const section = findTuiSection(working);
  if (section) {
    const existing = findKeyLine(working, section.start, section.end, STATUS_LINE_KEY);
    if (existing !== -1) {
      process.stdout.write(`EXISTS:${working[existing].trim()}\n`);
      return;
    }
    // Insert OUR_LINE at the end of the [tui] section.
    const insertAt = section.end;
    working.splice(insertAt, 0, OUR_LINE + MARKER);
  } else {
    // Append a fresh [tui] section. If file isn't empty and last line
    // isn't blank, add a separator blank line.
    if (working.length > 0 && working[working.length - 1].trim() !== '') {
      working.push('');
    }
    working.push(SECTION_HEADER);
    working.push(OUR_LINE + MARKER);
  }

  let out = working.join('\n');
  if (hadTrailingNewline) out += '\n';
  writeAtomic(file, out);
  process.stdout.write(section ? 'WROTE\n' : 'NO_TUI_BUT_ADDED\n');
}

function cmdUninstall(file) {
  const raw = readFileOrEmpty(file);
  if (!raw) { process.stdout.write('NO_STATUS_LINE\n'); return; }
  const lines = raw.split('\n');
  const hadTrailingNewline = raw.endsWith('\n');
  let working = lines.slice();
  if (hadTrailingNewline && working.length > 0 && working[working.length - 1] === '') {
    working.pop();
  }

  const section = findTuiSection(working);
  if (!section) { process.stdout.write('NO_STATUS_LINE\n'); return; }

  const idx = findKeyLine(working, section.start, section.end, STATUS_LINE_KEY);
  if (idx === -1) { process.stdout.write('NO_STATUS_LINE\n'); return; }

  const line = working[idx];
  // Only remove if it's still our exact line (with the marker comment).
  // If the user customized it, treat as foreign and leave alone.
  if (!line.includes(MARKER)) {
    process.stdout.write(`FOREIGN:${line.trim()}\n`);
    return;
  }

  working.splice(idx, 1);

  // If the [tui] section is now empty (only the header remains and no
  // content lines through end-of-section), drop the header too. Also drop
  // a single trailing blank line that was the separator we added.
  const newSection = findTuiSection(working);
  if (newSection) {
    let hasContent = false;
    for (let i = newSection.start + 1; i < newSection.end; i++) {
      if (working[i].trim() !== '') { hasContent = true; break; }
    }
    if (!hasContent) {
      working.splice(newSection.start, newSection.end - newSection.start);
      // Trim a single trailing blank line if we created one as a separator.
      if (working.length > 0 && working[working.length - 1].trim() === '') {
        working.pop();
      }
    }
  }

  let out = working.join('\n');
  if (hadTrailingNewline && out.length > 0) out += '\n';
  if (out.length === 0 && hadTrailingNewline) out = '';
  writeAtomic(file, out);
  process.stdout.write('REMOVED\n');
}

const [, , subcommand, ...rest] = process.argv;
switch (subcommand) {
  case 'install':
    if (rest.length !== 1) {
      console.error('usage: codex-config.js install <config-toml>');
      process.exit(2);
    }
    cmdInstall(rest[0]);
    break;
  case 'uninstall':
    if (rest.length !== 1) {
      console.error('usage: codex-config.js uninstall <config-toml>');
      process.exit(2);
    }
    cmdUninstall(rest[0]);
    break;
  default:
    console.error(`unknown subcommand: ${subcommand || '<missing>'}`);
    process.exit(2);
}
