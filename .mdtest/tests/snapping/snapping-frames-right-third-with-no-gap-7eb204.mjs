// mdtest-test: tests/snapping.md#Snapping › frames › right third with no gap
// mdtest-hash: 784aba396843d9abd934f3c3961e7b9ef91075740d603244895a9d714c89904a
// Compiled by mdtest from tests/snapping.md:12. Edit the test, not this file.

import { readFileSync, mkdtempSync, writeFileSync, rmSync } from 'node:fs';
import { join } from 'node:path';
import os from 'node:os';
import { execFileSync } from 'node:child_process';
import assert from 'node:assert/strict';

const src = readFileSync(join(process.cwd(), 'Sources/Snaplet/WindowManager.swift'), 'utf8');
const sig = /func rect\(for dir: Command, in screen: NSScreen, size: Double\) -> CGRect \{/;
const m = sig.exec(src);
assert.ok(m, 'rect(for:in:size:) not found in WindowManager.swift');
let i = m.index + m[0].length, depth = 1;
while (depth > 0 && i < src.length) { if (src[i] === '{') depth++; else if (src[i] === '}') depth--; i++; }
let body = src.slice(m.index + m[0].length, i - 1);
body = body.replace(/settings\.gap/g, 'testGap').replace(/usableNoGap\(screen\)/g, 'testUsable');
assert.ok(!/settings\.|NSScreen|screen\b/.test(body.replace(/testUsable/g, '')), 'rect body uses unsupported dependencies:\n' + body);

const prog = `import CoreGraphics
enum Command { case left, right, top, bottom, maximize, center }
let testGap: CGFloat = 0
let testUsable = CGRect(x: 0, y: 25, width: 1440, height: 875)
func rect(for dir: Command, size: Double) -> CGRect {${body}}
let r = rect(for: .right, size: 1.0 / 3.0)
print("\\(r.minX) \\(r.minY) \\(r.width) \\(r.height) \\(r.maxX)")
`;
const dir = mkdtempSync(join(os.tmpdir(), 'snaplet-right-third-'));
try {
  const f = join(dir, 'main.swift');
  writeFileSync(f, prog);
  const out = execFileSync('swift', [f], { encoding: 'utf8', timeout: 120000, cwd: dir }).trim();
  const [x, y, w, h, maxX] = out.split(/\s+/).map(Number);
  assert.ok(Math.abs(maxX - 1440) <= 1, `right edge should be 1440 (±1), got ${maxX} (frame ${out})`);
  assert.ok(Math.abs(w - 480) <= 1, `width should be 480 (±1), got ${w} (frame ${out})`);
  console.log('ok', out);
} finally { rmSync(dir, { recursive: true, force: true }); }
