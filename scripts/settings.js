#!/usr/bin/env node
// Internal helper for install.sh / uninstall.sh. Reads ~/.claude/settings.json,
// adds or removes a `statusLine` block, writes atomically via rename().
//
// Usage:
//   settings.js install   <settings> <node-bin> <script-path>
//   settings.js uninstall <settings> <install-dir>
//
// Stdout is a single status token (machine-readable for the bash callers):
//   install: WROTE | EXISTS:<existing-command>
//   uninstall: REMOVED | NO_STATUSLINE | FOREIGN:<existing-command>
// Errors go to stderr; exit non-zero.

const fs = require('node:fs');

const sq = (s) => "'" + String(s).replace(/'/g, "'\\''") + "'";

function loadSettings(file) {
  let raw = '';
  try { raw = fs.readFileSync(file, 'utf8'); } catch {}
  if (!raw.trim()) return {};
  let data;
  try { data = JSON.parse(raw); }
  catch (e) {
    console.error(`${file}: not valid JSON — ${e.message}`);
    process.exit(2);
  }
  if (typeof data !== 'object' || data === null || Array.isArray(data)) {
    console.error(`${file}: must be a JSON object`);
    process.exit(2);
  }
  return data;
}

function writeSettingsAtomic(file, data) {
  const tmp = file + '.context-progress.tmp';
  fs.writeFileSync(tmp, JSON.stringify(data, null, 2) + '\n');
  fs.renameSync(tmp, file);
}

function cmdInstall(settingsFile, nodePath, scriptPath) {
  const data = loadSettings(settingsFile);
  if (data.statusLine && typeof data.statusLine === 'object') {
    process.stdout.write(`EXISTS:${data.statusLine.command || '<no command field>'}\n`);
    return;
  }
  data.statusLine = {
    type: 'command',
    command: `${sq(nodePath)} ${sq(scriptPath)}`,
  };
  writeSettingsAtomic(settingsFile, data);
  process.stdout.write('WROTE\n');
}

// Extract the script path from a command string of the form
//   '<node>' '<script>'
// We wrote it ourselves, so each token is single-quoted with our `'\''`
// escape for internal apostrophes. Returns null if the format doesn't
// match — i.e. the entry isn't ours.
function parseOurCommand(command) {
  const matches = command.match(/'((?:[^']|'\\'')*)'/g);
  if (!matches || matches.length !== 2) return null;
  const unquote = (s) => s.slice(1, -1).replace(/'\\''/g, "'");
  return { nodePath: unquote(matches[0]), scriptPath: unquote(matches[1]) };
}

function cmdUninstall(settingsFile, installDir) {
  const data = loadSettings(settingsFile);
  const sl = data.statusLine;
  if (!sl || typeof sl !== 'object' || typeof sl.command !== 'string') {
    process.stdout.write('NO_STATUSLINE\n');
    return;
  }
  const parsed = parseOurCommand(sl.command);
  const expectedScript = installDir.replace(/\/+$/, '') + '/statusline.js';
  if (!parsed || parsed.scriptPath !== expectedScript) {
    process.stdout.write(`FOREIGN:${sl.command}\n`);
    return;
  }
  delete data.statusLine;
  writeSettingsAtomic(settingsFile, data);
  process.stdout.write('REMOVED\n');
}

const [, , subcommand, ...rest] = process.argv;
switch (subcommand) {
  case 'install':
    if (rest.length !== 3) {
      console.error('usage: settings.js install <settings> <node-bin> <script-path>');
      process.exit(2);
    }
    cmdInstall(rest[0], rest[1], rest[2]);
    break;
  case 'uninstall':
    if (rest.length !== 2) {
      console.error('usage: settings.js uninstall <settings> <install-dir>');
      process.exit(2);
    }
    cmdUninstall(rest[0], rest[1]);
    break;
  default:
    console.error(`unknown subcommand: ${subcommand || '<missing>'}`);
    process.exit(2);
}
