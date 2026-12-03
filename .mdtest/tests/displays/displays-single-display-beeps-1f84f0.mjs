// mdtest-test: tests/displays.md#Displays › single display beeps
// mdtest-hash: 4b2254cd469fb5a48dc0e75825f084a1015ba2458d6f9f8a8c18c21439a8664a
// Compiled by mdtest from tests/displays.md:7. Edit the test, not this file.

import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import assert from 'node:assert/strict';

const src = readFileSync(join(process.cwd(), 'Sources/Snaplet/WindowManager.swift'), 'utf8');
const start = src.search(/func\s+moveToNextDisplay\s*\(/);
assert.ok(start >= 0, 'moveToNextDisplay function not found in WindowManager.swift');
let i = src.indexOf('{', start), depth = 0, end = -1;
for (let j = i; j < src.length; j++) {
  if (src[j] === '{') depth++;
  else if (src[j] === '}') { depth--; if (depth === 0) { end = j; break; } }
}
assert.ok(end > 0, 'could not find end of moveToNextDisplay');
const body = src.slice(i + 1, end);

// The single-display bail-out: a guard on count > 1 (or >= 2), or an if on count == 1 / <= 1 / < 2,
// whose block beeps and returns.
const patterns = [
  /guard\b[^{]*?\b(\w+)\.count\s*(?:>\s*1|>=\s*2)\b[^{]*?else\s*\{([^}]*)\}/,
  /if\b[^{]*?\b(\w+)\.count\s*(?:==\s*1|<=\s*1|<\s*2)\b[^{]*?\{([^}]*)\}/,
];
let m = null;
for (const p of patterns) { m = body.match(p); if (m) break; }
assert.ok(m, 'expected a single-display check (count > 1 guard or count == 1 branch) in moveToNextDisplay');
const block = m[2];
assert.match(block, /NSSound\.beep\(\)/, `single-display branch must call NSSound.beep(); got: ${block.trim()}`);
assert.match(block, /\breturn\b/, `single-display branch must return; got: ${block.trim()}`);
assert.doesNotMatch(block, /\bapply\s*\(/, 'single-display branch must not call apply');

// The collection checked must come from NSScreen.screens
const name = m[1];
const before = body.slice(0, m.index);
assert.ok(name === 'screens' && /NSScreen\.screens/.test(before + m[0]) || new RegExp(`\\b${name}\\s*=\\s*NSScreen\\.screens`).test(before),
  `count check must be on NSScreen.screens (checked "${name}")`);

// No apply before the bail-out
assert.doesNotMatch(before, /\bapply\s*\(/, 'apply is called before the single-display check');
console.log('ok');
