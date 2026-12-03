// mdtest-test: tests/settings.md#Settings › default shortcuts match the README
// mdtest-hash: c30b6a544be9cbb2052fc7d8c75c48607feef49f07476970012dd4da0804c3e3
// Compiled by mdtest from tests/settings.md:15. Edit the test, not this file.

import fs from 'node:fs';
import path from 'node:path';
import assert from 'node:assert/strict';
const root = process.cwd();
const src = fs.readFileSync(path.join(root, 'Sources/Snaplet/Settings.swift'), 'utf8');
const readme = fs.readFileSync(path.join(root, 'README.md'), 'utf8');

// Command display names
const names = {};
for (const m of src.matchAll(/case \.(\w+): return "([^"]+)"/g)) if (!(m[1] in names)) names[m[1]] = m[2];

// Modifier constants
const ctrlOptM = src.match(/static let ctrlOpt\s*=\s*UInt32\(([^)]*)\)/);
assert.ok(ctrlOptM, 'ctrlOpt definition not found');
const modSym = { controlKey: '⌃', optionKey: '⌥', shiftKey: '⇧', cmdKey: '⌘' };
const order = ['controlKey', 'optionKey', 'shiftKey', 'cmdKey'];
function mods(expr) {
  const set = new Set();
  for (const tok of expr.match(/\w+/g) || []) {
    if (tok === 'ctrlOpt') for (const t of ctrlOptM[1].match(/\w+/g)) set.add(t);
    else if (tok in modSym) set.add(tok);
  }
  return order.filter(k => set.has(k)).map(k => modSym[k]).join('');
}
const keyCodeLabels = { 123: '←', 124: '→', 125: '↓', 126: '↑', 36: '↩', 49: 'Space', 48: '⇥', 53: '⎋', 8: 'C' };
const block = src.match(/static let defaults: \[Command: Hotkey\] = \[([\s\S]*?)\n\s*\]/);
assert.ok(block, 'Hotkey.defaults not found');
const defaults = {};
for (const m of block[1].matchAll(/\.(\w+):\s*Hotkey\(keyCode:\s*(\d+),\s*modifiers:\s*([^,]+),\s*keyLabel:\s*"([^"]+)"\)/g)) {
  const [, cmd, code, modExpr, label] = m;
  if (keyCodeLabels[code]) assert.equal(label, keyCodeLabels[code], `keyCode ${code} for ${cmd} does not match label ${label}`);
  assert.ok(names[cmd], `no display name for command ${cmd}`);
  defaults[names[cmd]] = mods(modExpr) + label;
}
assert.ok(Object.keys(defaults).length > 0, 'no defaults parsed');

const sec = readme.split(/^## Default shortcuts\s*$/m)[1];
assert.ok(sec, 'README Default shortcuts section missing');
const table = {};
for (const line of sec.split('\n').slice(1)) {
  if (/^## /.test(line)) break;
  const cells = line.split('|').map(s => s.trim()).filter((_, i, a) => i > 0 && i < a.length - 1);
  if (cells.length < 2 || /^-+$/.test(cells[0]) || cells[0] === 'Action') continue;
  table[cells[0]] = cells[1];
}
for (const [action, sc] of Object.entries(table)) {
  assert.ok(action in defaults, `README action "${action}" not in Hotkey.defaults (${JSON.stringify(defaults)})`);
  assert.equal(sc, defaults[action], `README shortcut for "${action}" is ${sc}, defaults have ${defaults[action]}`);
}
for (const action of Object.keys(defaults)) assert.ok(action in table, `Command "${action}" missing from README table`);
console.log('OK', defaults);
