// mdtest-test: tests/settings.md#Settings › gap range
// mdtest-hash: 67f86bf1d47ed44b68b21a2b06298ddcb66cfba9cb180bcace876357c61918d9
// Compiled by mdtest from tests/settings.md:19. Edit the test, not this file.

import { readFileSync } from 'node:fs';
import path from 'node:path';
import assert from 'node:assert/strict';
const root = process.cwd();
const view = readFileSync(path.join(root, 'Sources/Snaplet/SettingsView.swift'), 'utf8');
const readme = readFileSync(path.join(root, 'README.md'), 'utf8');
const m = view.match(/Slider\(\s*value:\s*\$settings\.gap\s*,\s*in:\s*([\d.]+)\s*\.\.\.\s*([\d.]+)/);
assert.ok(m, 'SettingsView.swift should have a Slider bound to $settings.gap with a closed range');
const lo = Number(m[1]), hi = Number(m[2]);
assert.equal(lo, 0, `gap slider lower bound should be 0, got ${lo}`);
assert.equal(hi, 40, `gap slider upper bound should be 40, got ${hi}`);
const r = readme.match(/gap[^\n]*?\((\d+)\s*[–-]\s*(\d+)\s*pt\)/i);
assert.ok(r, 'README should state the gap range in pt');
assert.deepEqual([Number(r[1]), Number(r[2])], [lo, hi], `README range ${r[1]}–${r[2]} should match UI range ${lo}–${hi}`);
console.log('ok');
