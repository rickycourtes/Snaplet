// mdtest-test: tests/snapping.md#Snapping › fixed-size windows › toggling a fixed-width window does not advance the size
// mdtest-hash: 30377895bdac3948b248185e3216b5ceb9c90e51e3a0973576fa6bcc9602db0d
// Compiled by mdtest from tests/snapping.md:34. Edit the test, not this file.

import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
// The app needs a GUI and Accessibility access, so the behaviour is checked from the source.
const src = readFileSync(join(process.cwd(), 'Sources/Snaplet/WindowManager.swift'), 'utf8');
function body(sig) {
  const i = src.indexOf(sig);
  assert.ok(i >= 0, `function not found: ${sig}`);
  let j = src.indexOf('{', i), d = 0, k = j;
  for (; k < src.length; k++) { if (src[k] === '{') d++; else if (src[k] === '}' && --d === 0) break; }
  return src.slice(j, k + 1);
}
const cyc = body('private func cycleSize()');
const m = cyc.match(/let\s+(\w+)\s*=\s*settings\.currentSize[\s\S]*?settings\.advanceSize\(\)/);
assert.ok(m, 'cycleSize should save currentSize before advanceSize()');
const old = m[1];
const restore = new RegExp(`if\\s+apply\\([\\s\\S]*?\\)\\s*\\{\\s*settings\\.currentSize\\s*=\\s*${old}\\s*\\}`);
assert.ok(restore.test(cyc), `cycleSize should restore settings.currentSize = ${old} when apply reports no size change; body:\n${cyc}`);
const ap = body('private func apply(');
const lim = ap.indexOf('if let limit');
assert.ok(lim >= 0, 'apply should handle a refused size');
const limBlock = ap.slice(lim);
assert.match(limBlock, /case "width":\s*return\s+abs\(before\.width\s*-\s*actual\.width\)\s*<\s*\d/, 'apply should return true when width unchanged on a width limit');
const limEnd = limBlock.indexOf('update(');
const preUpdate = limBlock.slice(0, limEnd);
assert.ok(!/settings\.currentSize\s*=/.test(preUpdate), 'limited path must not set currentSize');
console.log('ok');
