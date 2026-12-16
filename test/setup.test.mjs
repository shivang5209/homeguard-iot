import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtemp, readFile, writeFile, rm, copyFile } from 'node:fs/promises';
import { spawnSync } from 'node:child_process';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { configure } from '../scripts/configure.mjs';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
async function temporary(t) {
  const dir = await mkdtemp(path.join(os.tmpdir(), 'homeguard-setup-test-'));
  t.after(() => rm(dir, { recursive: true, force: true }));
  return dir;
}
test('setup generates a unique password and never replaces existing local configuration or saved data', async t => {
  const dir = await temporary(t);
  await copyFile(path.join(root, '.env.example'), path.join(dir, '.env.example'));
  assert.equal((await configure(dir)).created, true);
  const content = await readFile(path.join(dir, '.env'), 'utf8');
  assert.match(content, /^DASHBOARD_PASSWORD=[\w-]{32}$/m);
  await writeFile(path.join(dir, '.data', 'state.json'), '{"keep":true}');
  await writeFile(path.join(dir, '.env'), 'PORT=4312\nDASHBOARD_PASSWORD=custom\n');
  assert.equal((await configure(dir)).created, false);
  assert.equal(await readFile(path.join(dir, '.env'), 'utf8'), 'PORT=4312\nDASHBOARD_PASSWORD=custom\n');
  assert.equal(await readFile(path.join(dir, '.data', 'state.json'), 'utf8'), '{"keep":true}');
});
test('runtime loads .env from the project root and honors terminal overrides without exposing passwords', async t => {
  const dir = await temporary(t);
  await copyFile(path.join(root, 'config.mjs'), path.join(dir, 'config.mjs'));
  await writeFile(path.join(dir, '.env'), 'HOST=127.0.0.1\nPORT=4312\nDASHBOARD_PASSWORD="example with spaces"\n');
  await writeFile(path.join(dir, 'check.mjs'), "import {loadConfiguration} from './config.mjs'; const c=loadConfiguration(import.meta.dirname); console.log(JSON.stringify({host:c.host,port:c.port,hasPassword:c.password==='example with spaces'}));");
  const env = { ...process.env }; delete env.HOST; delete env.PORT; delete env.DASHBOARD_PASSWORD;
  let result = spawnSync(process.execPath, [path.join(dir, 'check.mjs')], { env, encoding: 'utf8', cwd: os.tmpdir() });
  assert.equal(result.status, 0, result.stderr);
  assert.deepEqual(JSON.parse(result.stdout), { host: '127.0.0.1', port: 4312, hasPassword: true });
  result = spawnSync(process.execPath, [path.join(dir, 'check.mjs')], { env: { ...env, PORT: '4313' }, encoding: 'utf8' });
  assert.equal(result.status, 0, result.stderr); assert.equal(JSON.parse(result.stdout).port, 4313);
  result = spawnSync(process.execPath, [path.join(dir, 'check.mjs')], { env: { ...env, PORT: '3000oops' }, encoding: 'utf8' });
  assert.notEqual(result.status, 0); assert.match(result.stderr, /PORT must be a whole number/);
});
