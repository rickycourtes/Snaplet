// mdtest-test: tests/build.md#Build › compiles
// mdtest-hash: acc44f432b61f3ebfe6844171a8aed06e4da07da82e00a61794f1992739abd93
// Compiled by mdtest from tests/build.md:3. Edit the test, not this file.

import { spawnSync } from 'node:child_process';
import assert from 'node:assert/strict';
const r = spawnSync('swift', ['build'], { cwd: process.cwd(), encoding: 'utf8', timeout: 540000 });
if (r.error) throw r.error;
const out = (r.stdout || '') + (r.stderr || '');
assert.equal(r.status, 0, `swift build should exit 0, got ${r.status}\n${out.slice(-3000)}`);
const errs = out.split('\n').filter(l => /\berror:/.test(l));
assert.equal(errs.length, 0, `swift build should report no errors:\n${errs.join('\n')}`);
console.log('swift build OK');
