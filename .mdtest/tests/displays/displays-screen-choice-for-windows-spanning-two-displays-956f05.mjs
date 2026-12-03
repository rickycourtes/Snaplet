// mdtest-test: tests/displays.md#Displays › screen choice for windows spanning two displays
// mdtest-hash: 51baad01ec28e255defcaa302e74f31c1f7b77fc0638f0915a139a7ac52964a3
// Compiled by mdtest from tests/displays.md:15. Edit the test, not this file.

import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
const src = readFileSync(join(process.cwd(), 'Sources/Snaplet/WindowManager.swift'), 'utf8');
const start = src.search(/func\s+screen\s*\(\s*containing\s+(\w+)\s*:\s*CGRect\s*\)\s*->\s*NSScreen\s*\{/);
assert.ok(start >= 0, 'screen(containing:) -> NSScreen not found in WindowManager.swift');
const param = src.slice(start).match(/containing\s+(\w+)/)[1];
let i = src.indexOf('{', start), depth = 0, end = -1;
for (let j = i; j < src.length; j++) { if (src[j] === '{') depth++; else if (src[j] === '}') { depth--; if (depth === 0) { end = j; break; } } }
const body = src.slice(i, end + 1);
const ws = s => s.replace(/\s+/g, ' ');
const b = ws(body);
assert.match(b, /for (\w+) in NSScreen\.screens/, `should iterate NSScreen.screens; body: ${b}`);
const sv = b.match(/for (\w+) in NSScreen\.screens/)[1];
const inter = new RegExp(`let (\\w+) = (?:toAX\\(${sv}\\.frame\\)\\.intersection\\(${param}\\)|${param}\\.intersection\\(toAX\\(${sv}\\.frame\\)\\))`);
assert.match(b, inter, `should intersect the screen's AX frame with the window frame; body: ${b}`);
const iv = b.match(inter)[1];
const area = new RegExp(`let (\\w+) = ${iv}\\.isNull \\? 0 : ${iv}\\.width \\* ${iv}\\.height`);
assert.match(b, area, `should compute overlap area width*height; body: ${b}`);
const av = b.match(area)[1];
const cmp = new RegExp(`if ${av} > (\\w+) \\{ \\1 = ${av}; (\\w+) = ${sv} \\}`);
assert.match(b, cmp, `should keep the screen with the largest overlap area; body: ${b}`);
const bv = b.match(cmp)[2];
assert.match(b, new RegExp(`return ${bv}\\b`), `should return the best screen; body: ${b}`);
console.log('ok');
