// mdtest-test: tests/settings.md#Settings › current size stays valid
// mdtest-hash: 9a8665e5d3b2132eb459526c487428839dffc7a3e6f6d2e4af029a53ab2649e9
// Compiled by mdtest from tests/settings.md:11. Edit the test, not this file.

import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import assert from 'node:assert/strict';

const src = readFileSync(join(process.cwd(), 'Sources/Snaplet/Settings.swift'), 'utf8');

// 1. enabledSizes has a didSet observer that calls a fixer function.
const decl = src.match(/var\s+enabledSizes\s*:\s*\[Double\]\s*\{\s*didSet\s*\{([^\n]*)\}\s*\}/);
assert.ok(decl, 'enabledSizes should be declared with a didSet observer');
const calls = [...decl[1].matchAll(/(\w+)\(\)/g)].map(m => m[1]);
assert.ok(calls.length > 0, `enabledSizes didSet should call a function; body: ${decl[1]}`);

// 2. One of the called functions resets currentSize to enabledSizes[0] when it isn't contained.
let ok = false; const bodies = [];
for (const fn of calls) {
  const m = src.match(new RegExp(`func\\s+${fn}\\s*\\(\\s*\\)\\s*\\{([\\s\\S]*?)\\n    \\}`));
  if (!m) continue;
  const body = m[1]; bodies.push(body);
  const guard = /if\s+!\s*enabledSizes\.contains\s*(\(\s*where:\s*\{[^}]*currentSize[^}]*\}\s*\)|\{[^}]*currentSize[^}]*\}|\(\s*currentSize\s*\))\s*\{\s*currentSize\s*=\s*enabledSizes(\[0\]|\.first!?)/;
  if (guard.test(body)) ok = true;
}
assert.ok(ok, `enabledSizes didSet should set currentSize = enabledSizes[0] when currentSize isn't enabled; got: ${bodies.join('\n---\n')}`);
console.log('ok');
