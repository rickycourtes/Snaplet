// mdtest-test: tests/snapping.md#Snapping › frames › bottom quarter with no gap
// mdtest-hash: 9643bd74dd73bbd08fa7ad751642828c2942fa9b6cb92aa347ce8c913e955d33
// Compiled by mdtest from tests/snapping.md:16. Edit the test, not this file.

import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { execFileSync } from 'node:child_process';

// Extract the real rect(for:in:size:) body from WindowManager.swift and run it with the swift interpreter.
const src = fs.readFileSync(path.join(process.cwd(), 'Sources/Snaplet/WindowManager.swift'), 'utf8');
const start = src.search(/func rect\(for dir: Command, in screen: NSScreen, size: Double\) -> CGRect \{/);
assert.ok(start >= 0, 'rect(for:in:size:) not found in WindowManager.swift');
const open = src.indexOf('{', start);
let depth = 0, end = -1;
for (let i = open; i < src.length; i++) {
  if (src[i] === '{') depth++;
  else if (src[i] === '}') { depth--; if (depth === 0) { end = i; break; } }
}
assert.ok(end > 0, 'could not extract rect(for:in:size:) body');
const body = src.slice(open + 1, end)
  .replace(/settings\.gap/g, 'gapSetting')
  .replace(/usableNoGap\(screen\)/g, 'usableArea');

const swift = `
import CoreGraphics
enum Command { case left, right, top, bottom, other }
let gapSetting: CGFloat = 0
let usableArea = CGRect(x: 0, y: 25, width: 1440, height: 875)
func rect(for dir: Command, size: Double) -> CGRect {${body}}
let r = rect(for: .bottom, size: 0.25)
print("\\(Double(r.minX)) \\(Double(r.minY)) \\(Double(r.width)) \\(Double(r.height))")
`;
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'snaplet-bottomq-'));
try {
  const f = path.join(dir, 'main.swift');
  fs.writeFileSync(f, swift);
  const out = execFileSync('swift', [f], { encoding: 'utf8', cwd: dir, timeout: 120000 }).trim();
  const [, y, , h] = out.split(/\s+/).map(Number);
  assert.ok(Number.isFinite(y) && Number.isFinite(h), `could not parse frame: ${out}`);
  const bottom = y + h;
  assert.ok(Math.abs(bottom - 900) <= 1, `bottom edge should be 900 (±1), got ${bottom} (frame ${out})`);
  assert.ok(Math.abs(h - 219) <= 1, `height should be 219 (±1), got ${h} (frame ${out})`);
  console.log('ok', out);
} finally {
  fs.rmSync(dir, { recursive: true, force: true });
}
