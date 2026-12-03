// mdtest-test: tests/snapping.md#Snapping › frames › gap between halves
// mdtest-hash: ce566635fd1838f44351fccd0c2bcf43dd39781064b03dfce7d0d3a02117f6c3
// Compiled by mdtest from tests/snapping.md:20. Edit the test, not this file.

import { readFileSync } from 'node:fs';
import path from 'node:path';
import assert from 'node:assert/strict';

const src = readFileSync(path.join(process.cwd(), 'Sources/Snaplet/WindowManager.swift'), 'utf8');
const m = src.match(/func rect\(for dir: Command, in screen: NSScreen, size: Double\) -> CGRect \{/);
assert.ok(m, 'rect(for:in:size:) not found in WindowManager.swift');
let i = m.index + m[0].length, depth = 1, j = i;
for (; j < src.length && depth > 0; j++) { if (src[j] === '{') depth++; else if (src[j] === '}') depth--; }
const body = src.slice(i, j - 1);

// Translate the Swift body to JS
const lines = body.split('\n').map((l) => {
  let s = l.trim();
  if (!s) return '';
  s = s.replace(/^var (\w+): CGRect$/, 'let $1');
  s = s.replace(/^(let|var) /, 'let ');
  s = s.replace(/settings\.gap/g, 'gap').replace(/usableNoGap\(screen\)/g, 'usable');
  s = s.replace(/CGRect\(x:/g, 'R(').replace(/,\s*(y|width|height):/g, ',');
  s = s.replace(/insetBy\(dx:/g, 'insetBy(').replace(/,\s*dy:/g, ',');
  s = s.replace(/\.integral\b/g, '.integral()');
  s = s.replace(/^switch (\w+) \{$/, 'switch ($1) {');
  const c = s.match(/^case ([.\w,\s]+):(.*)$/);
  if (c) s = c[1].split(',').map((x) => `case '${x.trim().slice(1)}':`).join(' ') + c[2] + '; break;';
  else if (/^default:/.test(s)) s += '; break;';
  return s;
});
const js = lines.join('\n');

class Rect {
  constructor(x, y, w, h) { this.x = x; this.y = y; this.width = w; this.height = h; }
  get minX() { return this.x; } get minY() { return this.y; }
  get maxX() { return this.x + this.width; } get maxY() { return this.y + this.height; }
  insetBy(dx, dy) { return new Rect(this.x + dx, this.y + dy, this.width - 2 * dx, this.height - 2 * dy); }
  integral() { const x = Math.floor(this.x), y = Math.floor(this.y); return new Rect(x, y, Math.ceil(this.maxX) - x, Math.ceil(this.maxY) - y); }
}
const R = (x, y, w, h) => new Rect(x, y, w, h);
let fn;
try { fn = new Function('dir', 'size', 'gap', 'usable', 'R', js); }
catch (e) { throw new Error('Could not translate rect(for:in:size:) to JS: ' + e.message + '\n' + js); }

const usable = R(0, 25, 1440, 875);
const gap = 10;
const L = fn('left', 0.5, gap, usable, R);
const Rt = fn('right', 0.5, gap, usable, R);
const show = (r) => JSON.stringify({ x: r.x, y: r.y, w: r.width, h: r.height });

assert.equal(Rt.minX - L.maxX, 10, `left/right halves should be 10 apart; left ${show(L)} right ${show(Rt)}`);
for (const [name, r] of [['left', L], ['right', Rt]]) {
  assert.equal(r.minY - usable.minY, 10, `${name} half top edge gap: ${show(r)}`);
  assert.equal(usable.maxY - r.maxY, 10, `${name} half bottom edge gap: ${show(r)}`);
}
assert.equal(L.minX - usable.minX, 10, `left half left edge gap: ${show(L)}`);
assert.equal(usable.maxX - Rt.maxX, 10, `right half right edge gap: ${show(Rt)}`);
console.log('ok', show(L), show(Rt));
