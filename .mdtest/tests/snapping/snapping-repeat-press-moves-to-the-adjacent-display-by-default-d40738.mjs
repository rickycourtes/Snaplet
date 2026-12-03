// mdtest-test: tests/snapping.md#Snapping › repeat press › moves to the adjacent display by default
// mdtest-hash: 611aafb71fbf74f2c6e93142280678e7a5c7e4142a9beb1a6c89e8990bfa3a41
// Compiled by mdtest from tests/snapping.md:40. Edit the test, not this file.

import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
const src = f => readFileSync(join(process.cwd(), 'Sources/Snaplet', f), 'utf8');
const s = src('Settings.swift'), w = src('WindowManager.swift');
const def = s.match(/repeatBehavior\s*=\s*RepeatBehavior\(rawValue:[^\n]*\?\?\s*\.(\w+)/);
assert.ok(def, 'default repeatBehavior assignment not found');
assert.equal(def[1], 'moveToDisplay', 'default repeatBehavior');
const opp = s.match(/var opposite: Command \{[\s\S]*?\n    \}/);
assert.ok(opp, 'Command.opposite not found');
assert.match(opp[0], /case \.left:\s*return \.right/, 'opposite of left should be right');
const c = w.match(/case \.moveToDisplay:([\s\S]*?)case \.cycleSize:/);
assert.ok(c, 'moveToDisplay case not found');
const body = c[1];
assert.match(body, /adjacentScreen\(from:\s*screen,\s*direction:\s*direction\)/, 'should look for display in the pressed direction: ' + body);
assert.match(body, /let (\w+) = direction\.opposite[\s\S]*rect\(for:\s*\1,\s*in:\s*next,\s*size:\s*size\)/, 'should snap to opposite side of next display at same size: ' + body);
const adj = w.match(/func adjacentScreen[\s\S]*?case \.left:\s*return ([^\n]+)/);
assert.ok(adj, 'adjacentScreen left case not found');
assert.match(adj[1], /f\.maxX <= cur\.minX/, 'left adjacent screen must be to the left: ' + adj[1]);
console.log('ok');
