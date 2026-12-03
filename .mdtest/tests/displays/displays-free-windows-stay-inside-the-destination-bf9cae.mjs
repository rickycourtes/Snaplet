// mdtest-test: tests/displays.md#Displays › free windows stay inside the destination
// mdtest-hash: f621e1ac07380f788ad316097c44b70db1c4441d399ac5f2fc72da4f938176b4
// Compiled by mdtest from tests/displays.md:11. Edit the test, not this file.

import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { execFileSync } from 'node:child_process';

const src = fs.readFileSync(path.join(process.cwd(), 'Sources/Snaplet/WindowManager.swift'), 'utf8');
const fn = src.match(/private func moveToNextDisplay\([\s\S]*?\n    \}\n/);
assert.ok(fn, 'moveToNextDisplay not found');
const body = fn[0];
const start = body.indexOf('let src = usableNoGap(screen)');
assert.ok(start >= 0, 'free-window branch (usableNoGap of source) not found');
const applyIdx = body.indexOf('apply(win, r', start);
assert.ok(applyIdx > start, 'final apply of r not found');
const code = body.slice(start, applyIdx);

const cases = [
  // [srcVisible, dstVisible, frame] all in AX space
  [[0, 25, 2560, 1415], [2560, 0, 1280, 775], [1600, 300, 900, 700]],
  [[0, 25, 2560, 1415], [2560, 0, 1280, 775], [100, 100, 2400, 1300]],
  [[0, 25, 2560, 1415], [2560, 0, 1280, 775], [2000, 1000, 500, 400]],
  [[0, 25, 1440, 875], [1440, -200, 2560, 1415], [200, 300, 600, 400]],
  [[0, 25, 1920, 1055], [-1024, 100, 1024, 743], [1500, 700, 800, 600]],
  [[0, 25, 1920, 1055], [-1024, 100, 1024, 743], [-50, -10, 3000, 2000]],
];
const swift = `import Foundation
import CoreGraphics
func run(_ s: CGRect, _ d: CGRect, _ frame: CGRect) -> CGRect {
  func usableNoGap(_ x: CGRect) -> CGRect { x }
  let screen = s, dest = d
${code}
  return r
}
${cases.map(([s, d, f]) => `do { let r = run(CGRect(x:${s[0]},y:${s[1]},width:${s[2]},height:${s[3]}), CGRect(x:${d[0]},y:${d[1]},width:${d[2]},height:${d[3]}), CGRect(x:${f[0]},y:${f[1]},width:${f[2]},height:${f[3]})); print("\\(r.minX) \\(r.minY) \\(r.width) \\(r.height)") }`).join('\n')}
`;
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'snaplet-displays-'));
let out;
try {
  const file = path.join(dir, 'main.swift');
  fs.writeFileSync(file, swift);
  execFileSync('swiftc', ['-O', file, '-o', path.join(dir, 'm')], { stdio: 'pipe' });
  out = execFileSync(path.join(dir, 'm'), { encoding: 'utf8' });
} finally { fs.rmSync(dir, { recursive: true, force: true }); }
const lines = out.trim().split('\n').map(l => l.split(' ').map(Number));
assert.equal(lines.length, cases.length);
const eps = 1e-6;
cases.forEach(([s, d, f], i) => {
  const [x, y, w, h] = lines[i];
  const tag = `case ${i} src=${s} dst=${d} frame=${f} -> ${lines[i]}`;
  assert.ok(x >= d[0] - eps && y >= d[1] - eps && x + w <= d[0] + d[2] + eps && y + h <= d[1] + d[3] + eps,
    `final frame must lie inside destination usable area: ${tag}`);
  // relative position: when no clamping is needed, the relative origin is preserved
  const ew = Math.min(f[2] * d[2] / s[2], d[2]), eh = Math.min(f[3] * d[3] / s[3], d[3]);
  const rx = d[0] + (f[0] - s[0]) / s[2] * d[2], ry = d[1] + (f[1] - s[1]) / s[3] * d[3];
  const ex = Math.max(d[0], Math.min(rx, d[0] + d[2] - ew)), ey = Math.max(d[1], Math.min(ry, d[1] + d[3] - eh));
  assert.ok(Math.abs(x - ex) < 1e-3 && Math.abs(y - ey) < 1e-3, `relative position must be kept (expected ${ex},${ey}): ${tag}`);
});
console.log('ok');
