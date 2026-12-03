// mdtest-test: tests/displays.md#Displays › next display wraps around
// mdtest-hash: 312cdf4cf2a0e6ae25376472428986568bd82feb49bb333b8be604cf0bffdda7
// Compiled by mdtest from tests/displays.md:3. Edit the test, not this file.

import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
// Swift AppKit code can't run headless; the expectation is checked against the function's source.
const src = readFileSync(join(process.cwd(), 'Sources/Snaplet/WindowManager.swift'), 'utf8');
const start = src.indexOf('func moveToNextDisplay(');
assert.ok(start >= 0, 'moveToNextDisplay not found');
const next = src.indexOf('\n    func ', start + 10), next2 = src.indexOf('\n    private func ', start + 10);
const end = Math.min(...[next, next2, src.length].filter(i => i > 0));
const body = src.slice(start, end).replace(/\s+/g, ' ');
// Screens sorted left to right: primary key frame.minX ascending
const sortM = body.match(/let (\w+) = NSScreen\.screens\.sorted \{ (.*?) \}/);
assert.ok(sortM, 'screens are not sorted in moveToNextDisplay: ' + body.slice(0, 300));
const cmp = sortM[2];
assert.match(cmp, /^\$0\.frame\.minX != \$1\.frame\.minX \? \$0\.frame\.minX < \$1\.frame\.minX|^\$0\.frame\.minX < \$1\.frame\.minX/, 'sort is not left-to-right by frame.minX: ' + cmp);
const arr = sortM[1];
// Destination wraps from last to first
const destM = body.match(new RegExp(`let dest = ${arr}\\[\\((\\w+) \\+ 1\\) % ${arr}\\.count\\]`));
assert.ok(destM, 'destination does not wrap with (idx + 1) % count: ' + (body.match(/let dest = [^\n]*?\]/) || ['?'])[0]);
assert.match(body, new RegExp(`let ${destM[1]} = ${arr}\\.firstIndex\\(of: screen\\)`), 'index is not the current screen in the sorted list');
console.log('ok');
