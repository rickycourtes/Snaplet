// mdtest-test: tests/settings.md#Settings › at least one size
// mdtest-hash: e66a8049f010053079625c3389a001e66fa2aa60c2bdfbce3a6d0f15670eb7db
// Compiled by mdtest from tests/settings.md:7. Edit the test, not this file.

import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import assert from 'node:assert/strict';

const src = path.join(process.cwd(), 'Sources/Snaplet');
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'snaplet-sizes-'));
try {
  const harness = `
import Foundation
let s = Settings.shared
var failures: [String] = []
func check(_ ctx: String) { if s.enabledSizes.isEmpty { failures.append(ctx) } }
let all = Settings.sizeOptions.map(\\.value)
// Enable everything, then disable all in several orders.
for order in [all, all.reversed(), [all.last!] + all.dropLast()] {
    for v in all { s.setSize(v, enabled: true) }
    for v in order { s.setSize(v, enabled: false); check("disable \\(v) -> \\(s.enabledSizes)") }
    for v in order { s.setSize(v, enabled: false); check("again \\(v) -> \\(s.enabledSizes)") }
}
// Single size left: disabling it (and unknown values) keeps it.
s.enabledSizes = [all[0]]
s.setSize(all[0], enabled: false); check("last one")
s.setSize(0.123, enabled: false); check("unknown")
// Duplicate entries case.
s.enabledSizes = [0.5, 0.5]
s.setSize(0.5, enabled: false); check("duplicates -> \\(s.enabledSizes)")
print("FINAL", s.enabledSizes)
if let id = Bundle.main.bundleIdentifier { UserDefaults.standard.removePersistentDomain(forName: id) }
for k in ["enabledSizes","currentSize","hotkeys","lastDirection","gap","showHUD","repeatBehavior"] { UserDefaults.standard.removeObject(forKey: k) }
if failures.isEmpty { print("OK") } else { print("EMPTY:", failures); exit(1) }
`;
  fs.writeFileSync(path.join(dir, 'main.swift'), harness);
  const bin = path.join(dir, 'snaplet_sizes_harness_' + process.pid);
  execFileSync('swiftc', ['-o', bin, path.join(src, 'Settings.swift'), path.join(src, 'SnapIcon.swift'), path.join(dir, 'main.swift'), '-framework', 'Carbon'], { stdio: 'pipe', timeout: 240000 });
  let out, code = 0;
  try { out = execFileSync(bin, { encoding: 'utf8', timeout: 30000 }); }
  catch (e) { out = String(e.stdout) + String(e.stderr); code = e.status ?? 1; }
  assert.equal(code, 0, `setSize(_:enabled:) left enabledSizes empty: ${out}`);
  assert.match(out, /OK/, `harness did not confirm: ${out}`);
} finally {
  fs.rmSync(dir, { recursive: true, force: true });
}
