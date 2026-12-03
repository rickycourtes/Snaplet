// mdtest-test: tests/snapping.md#Snapping › repeat press › falls back to cycling when there is no display that way
// mdtest-hash: e11e64c653158f723e0c5ed7f4decfa2083b933dc5de353032f7725288f2d9a8
// Compiled by mdtest from tests/snapping.md:44. Edit the test, not this file.

import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import assert from 'node:assert/strict';
const root = process.cwd();
const wm = readFileSync(join(root, 'Sources/Snaplet/WindowManager.swift'), 'utf8');
const st = readFileSync(join(root, 'Sources/Snaplet/Settings.swift'), 'utf8');
const strip = s => s.replace(/\/\/[^\n]*/g, '');

// Extract snap(...) body
const start = wm.indexOf('private func snap(');
assert.ok(start >= 0, 'snap(_:frame:screen:direction:) function not found');
let i = wm.indexOf('{', start), depth = 0, end = -1;
for (let j = i; j < wm.length; j++) { if (wm[j] === '{') depth++; else if (wm[j] === '}') { depth--; if (depth === 0) { end = j; break; } } }
const body = strip(wm.slice(i, end + 1));

// moveToDisplay case: up to next case
const mm = body.match(/case\s+\.moveToDisplay\s*:([\s\S]*?)case\s+\.(\w+)\s*:([\s\S]*?)(?=case\s+\.\w+\s*:|default\s*:|\}\s*\}\s*$)/);
assert.ok(mm, 'repeatBehavior switch with .moveToDisplay case not found in snap()');
const [, moveCase, nextCaseName, nextCase] = mm;
assert.match(moveCase, /if\s+let\s+\w+\s*=\s*adjacentScreen\([^)]*\)\s*\{[\s\S]*?return\s*\}/, 'moveToDisplay should only move (and return) when an adjacent screen exists');
// After the if-block, falls through to cycling
const afterIf = moveCase.replace(/if\s+let\s+\w+\s*=\s*adjacentScreen\([^)]*\)\s*\{[\s\S]*?return\s*\}/, '');
assert.match(afterIf, /\bfallthrough\b/, `moveToDisplay without adjacent display must fall through to cycling; got: ${afterIf.trim()}`);
assert.equal(nextCaseName, 'cycleSize', `case after .moveToDisplay should be .cycleSize, got .${nextCaseName}`);
assert.match(nextCase, /(\w+)\s*=\s*settings\.advanceSize\(\)/, 'cycleSize case should advance the size');
const nv = nextCase.match(/(\w+)\s*=\s*settings\.advanceSize\(\)/)[1];
assert.match(nextCase, new RegExp(`apply\\([^,]+,\\s*rect\\(for:\\s*direction,\\s*in:\\s*screen,\\s*size:\\s*${nv}\\)`), 'cycleSize case should re-snap with the new size on the same screen');

// advanceSize cycles to next enabled size
assert.match(strip(st), /func advanceSize\(\)[\s\S]*?let list = enabledSizes[\s\S]*?firstIndex \{ abs\(\$0 - currentSize\) < 0\.001 \} \?\? -1[\s\S]*?currentSize = list\[\(idx \+ 1\) % list\.count\]/, 'advanceSize should pick the next enabled size, wrapping');
console.log('ok');
