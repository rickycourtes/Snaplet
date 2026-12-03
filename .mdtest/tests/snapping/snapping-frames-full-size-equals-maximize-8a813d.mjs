// mdtest-test: tests/snapping.md#Snapping › frames › full size equals maximize
// mdtest-hash: 4a6dd1436b14b83edd49344cc7a192230ae7ba2afbe405cb18d9c1c682ef4a1c
// Compiled by mdtest from tests/snapping.md:24. Edit the test, not this file.

import fs from 'node:fs';
import path from 'node:path';
import os from 'node:os';
import { execFileSync } from 'node:child_process';
import assert from 'node:assert/strict';

const src = fs.readFileSync(path.join(process.cwd(), 'Sources/Snaplet/WindowManager.swift'), 'utf8');
function extract(sig) {
  const i = src.indexOf(sig);
  assert.ok(i >= 0, `function not found: ${sig}`);
  let j = src.indexOf('{', i), depth = 0, k = j;
  for (; k < src.length; k++) {
    if (src[k] === '{') depth++;
    else if (src[k] === '}') { depth--; if (depth === 0) break; }
  }
  return src.slice(i, k + 1).replace(/^\s*private\s+/, '');
}
const usableFn = extract('private func usable(_ screen: NSScreen)');
const rectFn = extract('private func rect(for dir: Command, in screen: NSScreen, size: Double)');

const swift = `
import CoreGraphics
typealias NSScreen = Int
enum Command { case left, right, top, bottom, maximize }
final class S { var gap: Double = 0 }
final class WM {
  let settings = S()
  func usableNoGap(_ screen: NSScreen) -> CGRect { CGRect(x: 0, y: 25, width: 1440, height: 875) }
  ${usableFn}
  ${rectFn}
}
let wm = WM()
var bad: [String] = []
let gaps: [Double] = [0, 0.5, 1, 2, 3, 4, 5, 7, 8, 10, 12.5, 15, 16, 20, 25, 33, 40, 50]
for g in gaps {
  wm.settings.gap = g
  let u = wm.usable(0)
  for (name, d) in [("left", Command.left), ("right", .right), ("top", .top), ("bottom", .bottom)] {
    let r = wm.rect(for: d, in: 0, size: 1.0)
    if abs(r.minX - u.minX) > 1 || abs(r.minY - u.minY) > 1 || abs(r.width - u.width) > 1 || abs(r.height - u.height) > 1 {
      bad.append("gap \\(g) \\(name): rect \\(r) vs usable \\(u)")
    }
  }
}
print(bad.isEmpty ? "OK" : bad.joined(separator: "\\n"))
`;
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'snaplet-fullsize-'));
try {
  const f = path.join(dir, 'check.swift');
  fs.writeFileSync(f, swift);
  const out = execFileSync('swift', [f], { encoding: 'utf8', cwd: dir, timeout: 120000 }).trim();
  assert.equal(out, 'OK', `size 1.0 frames should equal usable(_:) within 1pt for every gap/direction:\n${out}`);
} finally {
  fs.rmSync(dir, { recursive: true, force: true });
}
