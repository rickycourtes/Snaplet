// mdtest-test: tests/snapping.md#Snapping › frames › left half with no gap
// mdtest-hash: c27a04a1e431595c8e0935736d2ab6a0c43097ceef386f248072d188258b73f3
// Compiled by mdtest from tests/snapping.md:8. Edit the test, not this file.

import { readFileSync, mkdtempSync, writeFileSync, rmSync } from 'node:fs';
import { join } from 'node:path';
import { tmpdir } from 'node:os';
import { execFileSync } from 'node:child_process';
import assert from 'node:assert/strict';

const src = readFileSync(join(process.cwd(), 'Sources/Snaplet/WindowManager.swift'), 'utf8');
const start = src.search(/(private\s+)?func rect\(for /);
assert.ok(start >= 0, 'rect(for:in:size:) not found in WindowManager.swift');
// extract the function by brace matching
let i = src.indexOf('{', start), depth = 0, end = -1;
for (; i < src.length; i++) {
  if (src[i] === '{') depth++;
  else if (src[i] === '}') { depth--; if (depth === 0) { end = i + 1; break; } }
}
assert.ok(end > 0, 'could not extract rect(for:in:size:)');
const fn = src.slice(start, end).replace(/^private\s+/, '');

const harness = `import Foundation
import CoreGraphics
typealias NSScreen = Int
enum Command { case left, right, top, bottom, maximize, center, cycleSize, nextDisplay }
final class FakeSettings { var gap: Double = 0 }
final class H {
  let settings = FakeSettings()
  func usableNoGap(_ s: NSScreen) -> CGRect { CGRect(x: 0, y: 25, width: 1440, height: 875) }
  ${fn}
}
let h = H()
h.settings.gap = 0
let r = h.rect(for: .left, in: 0, size: 0.5)
print("\\(Double(r.minX)) \\(Double(r.minY)) \\(Double(r.width)) \\(Double(r.height))")
`;
const dir = mkdtempSync(join(tmpdir(), 'snaplet-left-half-'));
try {
  const file = join(dir, 'main.swift');
  writeFileSync(file, harness);
  const bin = join(dir, 'main');
  execFileSync('swiftc', ['-o', bin, file], { stdio: ['ignore', 'pipe', 'pipe'] });
  const out = execFileSync(bin, { encoding: 'utf8' }).trim();
  const [x, y, w, h] = out.split(/\s+/).map(Number);
  assert.deepEqual({ x, y, width: w, height: h }, { x: 0, y: 25, width: 720, height: 875 },
    `left at size 1/2 with gap 0 should be x 0, y 25, w 720, h 875; got ${out}`);
} finally {
  rmSync(dir, { recursive: true, force: true });
}
