// mdtest-test: tests/settings.md#Settings › default sizes
// mdtest-hash: df93c1eb58d73eca78502f31da849947ea23c1f156fb63bead934574dd09151e
// Compiled by mdtest from tests/settings.md:3. Edit the test, not this file.

import fs from 'node:fs';
import path from 'node:path';
import assert from 'node:assert/strict';
const src = fs.readFileSync(path.join(process.cwd(), 'Sources/Snaplet/Settings.swift'), 'utf8');
const m = src.match(/enabledSizes\s*=\s*\(d\.array\(forKey:\s*"enabledSizes"\)[^)]*\)\s*\?\?\s*\[([^\]]*)\]/);
assert.ok(m, 'default enabledSizes fallback not found in Settings.swift');
const vals = m[1].split(',').map(s => s.trim()).filter(Boolean).map(e => {
  assert.match(e, /^[\d.\s/]+$/, `unexpected default size expression: ${e}`);
  const parts = e.split('/').map(Number);
  return parts.length === 2 ? parts[0] / parts[1] : parts[0];
});
const expected = [1/2, 2/3, 1/3, 1.0];
assert.equal(vals.length, expected.length, `default sizes should be 1/2, 2/3, 1/3, 1.0; got ${m[1]}`);
vals.forEach((v, i) => assert.ok(Math.abs(v - expected[i]) < 1e-9, `default size #${i+1} should be ${expected[i]}, got ${v} (${m[1]})`));
console.log('ok', vals);
