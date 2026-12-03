// mdtest-test: tests/build.md#Build › builds without warnings
// mdtest-hash: 9ef05c12052ad8c05953b3c052632e5003161fb9da93e4ecfaae8e01f4be0838
// Compiled by mdtest from tests/build.md:7. Edit the test, not this file.

import { spawnSync } from 'node:child_process';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import assert from 'node:assert/strict';

const scratch = mkdtempSync(join(tmpdir(), 'snaplet-build-'));
try {
  // Fresh scratch path so cached builds can't hide warnings.
  const r = spawnSync('swift', ['build', '--scratch-path', scratch], {
    cwd: process.cwd(), encoding: 'utf8', maxBuffer: 64 * 1024 * 1024,
  });
  if (r.error) throw r.error;
  const out = (r.stdout || '') + (r.stderr || '');
  assert.equal(r.status, 0, `swift build failed (exit ${r.status}):\n${out}`);
  const warnings = out.split('\n').filter(l => l.includes('warning:') && l.includes('Sources/Snaplet/'));
  assert.deepEqual(warnings, [], `swift build printed warnings for Sources/Snaplet/:\n${warnings.join('\n')}`);
} finally {
  rmSync(scratch, { recursive: true, force: true });
}
