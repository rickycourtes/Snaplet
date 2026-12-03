// mdtest-test: tests/snapping.md#Snapping › fixed-size windows › right snap keeps a refused width on the right edge
// mdtest-hash: cffe80e37d84c249af9b941d6fb292da8a3a26d65cc3211ce4c0faca504f7b42
// Compiled by mdtest from tests/snapping.md:30. Edit the test, not this file.

import fs from 'node:fs';
import path from 'node:path';
import assert from 'node:assert/strict';
const src = fs.readFileSync(path.join(process.cwd(), 'Sources/Snaplet/WindowManager.swift'), 'utf8');
const fn = src.match(/func anchoredOrigin\([^)]*\)\s*->\s*CGPoint\s*\{([\s\S]*?)\n    \}/);
assert.ok(fn, 'anchoredOrigin function not found in WindowManager.swift');
const right = fn[1].match(/case \.right:\s*return CGPoint\(x:\s*([^,]+),/);
assert.ok(right, `anchoredOrigin has no .right case: ${fn[1]}`);
const x = right[1].replace(/\s+/g, '');
assert.equal(x, 'r.maxX-size.width', `right snap origin x should be target right edge minus accepted width, got: ${right[1]}`);
// Numeric check: target right half of usable area 0,25,1440x875; app refuses width (keeps 500)
const r = { minX: 720, maxX: 1440 }; const size = { width: 500 };
const ox = new Function('r', 'size', `return ${right[1]};`)(r, size);
assert.equal(ox + size.width, r.maxX, `window right edge should sit on target right edge 1440, got ${ox + size.width}`);
// The final position after setting the size uses anchoredOrigin with the size the app accepted
assert.match(src, /anchoredOrigin\(r,\s*size:\s*frame\(of: win\)\?\.size[^)]*,\s*command: command\)[\s\S]{0,200}kAXPositionAttribute/, 'setFrame should position via anchoredOrigin using the accepted size');
assert.match(src, /anchoredOrigin\(r,\s*size:\s*actual\.size,\s*command: command\)/, 'final re-pin should use anchoredOrigin with the actual size');
console.log('ok');
