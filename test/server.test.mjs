import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtemp, rm } from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { createApp } from '../server.mjs';

async function fixture(t) {
  const dataDir = await mkdtemp(path.join(os.tmpdir(), 'homeguard-test-'));
  const app = createApp({ password: 'test-password', dataDir });
  await app.ready;
  await new Promise(resolve => app.server.listen(0, '127.0.0.1', resolve));
  const base = `http://127.0.0.1:${app.server.address().port}`;
  t.after(async () => { await new Promise(resolve => app.server.close(resolve)); await rm(dataDir, { recursive: true, force: true }); });
  let cookie = '';
  const request = async (route, body, headers = {}) => {
    const response = await fetch(base + route, { method: body === undefined ? 'GET' : 'POST', headers: { 'Content-Type': 'application/json', ...(cookie ? { cookie } : {}), ...headers }, ...(body !== undefined ? { body: JSON.stringify(body) } : {}) });
    if (response.headers.get('set-cookie')) cookie = response.headers.get('set-cookie').split(';')[0];
    return { status: response.status, body: await response.json() };
  };
  return { request, app, base, dataDir };
}
test('inventory and commands require login; incorrect login and cross-origin writes rejected', async t => {
  const { request } = await fixture(t);
  assert.equal((await request('/api/state')).status, 401);
  assert.equal((await request('/api/lights', { index: 0, on: true })).status, 401);
  assert.equal((await request('/api/login', { password: 'wrong' })).status, 401);
  assert.equal((await request('/api/login', { password: 'test-password' })).status, 200);
  const state = await request('/api/state');
  assert.equal(state.body.simulator, true);
  assert.ok(state.body.events.some(e => e.title === 'Sign-in rejected'));
  assert.equal((await request('/api/lights', { index: 0, on: true }, { origin: 'https://other.example' })).status, 403);
  await request('/api/logout', {});
  assert.equal((await request('/api/state')).status, 401);
});
test('mode behavior, validated controls, motion alert, approval, and demo scan', async t => {
  const { request } = await fixture(t);
  await request('/api/login', { password: 'test-password' });
  assert.equal((await request('/api/lights', { index: 0, on: 'true' })).status, 400);
  assert.equal((await request('/api/lights', { index: 0, on: true })).body.lights[0], true);
  await request('/api/mode', { mode: 'automatic' });
  assert.equal((await request('/api/lights', { index: 0, on: true })).status, 409);
  assert.deepEqual((await request('/api/demo/motion', {})).body.lights, [true, true]);
  assert.deepEqual((await request('/api/demo/motion', {})).body.lights, [false, false]);
  await request('/api/mode', { mode: 'armed' });
  const armed = await request('/api/demo/motion', {});
  assert.deepEqual(armed.body.lights, [false, false]);
  assert.equal(armed.body.events[0].title, 'Motion while armed');
  const approved = await request('/api/approve', { id: 'unknown-demo', approved: true });
  assert.ok(approved.body.devices.every(d => d.approved));
  assert.ok((await request('/api/demo/scan', {})).body.lastScan);
});
test('saved reviews survive restart while sessions do not', async t => {
  const { request, dataDir } = await fixture(t);
  await request('/api/login', { password: 'test-password' });
  await request('/api/approve', { id: 'unknown-demo', approved: true });
  const restarted = createApp({ password: 'test-password', dataDir });
  await restarted.ready;
  await new Promise(resolve => restarted.server.listen(0, '127.0.0.1', resolve));
  t.after(() => new Promise(resolve => restarted.server.close(resolve)));
  const base = `http://127.0.0.1:${restarted.server.address().port}`;
  assert.equal((await fetch(base + '/api/state')).status, 401);
  const login = await fetch(base + '/api/login', { method: 'POST', body: JSON.stringify({ password: 'test-password' }) });
  const response = await fetch(base + '/api/state', { headers: { cookie: login.headers.get('set-cookie').split(';')[0] } });
  assert.ok((await response.json()).devices.find(d => d.id === 'unknown-demo').approved);
});
test('static dashboard serves with security headers and no arbitrary file access', async t => {
  const { base } = await fixture(t);
  const response = await fetch(base);
  assert.equal(response.status, 200);
  assert.ok(response.headers.get('content-security-policy').includes("script-src 'self'"));
  assert.ok((await response.text()).includes('name="viewport"'));
  assert.equal((await fetch(base + '/server.mjs')).status, 404);
  assert.equal((await fetch(base + '/.env')).status, 404);
  assert.equal((await fetch(base + '/.data/state.json')).status, 404);
});
