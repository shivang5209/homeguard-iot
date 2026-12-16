import http from 'node:http';
import { readFile, mkdir, writeFile, rename } from 'node:fs/promises';
import { randomBytes, timingSafeEqual } from 'node:crypto';
import { fileURLToPath } from 'node:url';
import path from 'node:path';
import { loadConfiguration } from './config.mjs';

const root = path.dirname(fileURLToPath(import.meta.url));
const equal = (a, b) => typeof a === 'string' && typeof b === 'string' && Buffer.byteLength(a) === Buffer.byteLength(b) && timingSafeEqual(Buffer.from(a), Buffer.from(b));
const now = () => new Date().toISOString();
export function createApp({ password = randomBytes(12).toString('base64url'), dataDir = path.join(root, '.data') } = {}) {
  const sessions = new Map();
  let state;
  let writes = Promise.resolve();
  const persist = () => {
    const snapshot = JSON.stringify(state, null, 2);
    writes = writes.catch(() => {}).then(async () => {
      await mkdir(dataDir, { recursive: true });
      await writeFile(path.join(dataDir, 'state.tmp'), snapshot);
      await rename(path.join(dataDir, 'state.tmp'), path.join(dataDir, 'state.json'));
    });
    return writes;
  };
  function event(type, title, detail) {
    state.events.unshift({ id: randomBytes(8).toString('hex'), type, title, detail, at: now() });
    state.events = state.events.slice(0, 100);
  }
  const ready = (async () => {
    try { state = JSON.parse(await readFile(path.join(dataDir, 'state.json'), 'utf8')); }
    catch (error) {
      if (error.code !== 'ENOENT') throw error;
      state = {
        mode: 'manual', motion: false, lights: [false, false], lastScan: null,
        simulator: true,
        devices: [
          { id: 'esp32-demo', name: 'Living room ESP32', kind: 'Microcontroller', ip: '192.168.1.42', mac: '02:00:00:00:00:42', approved: true, online: true, lastSeen: now() },
          { id: 'laptop-demo', name: 'Home laptop', kind: 'Computer', ip: '192.168.1.10', mac: '02:00:00:00:00:10', approved: true, online: true, lastSeen: now() },
          { id: 'phone-demo', name: 'Personal phone', kind: 'Mobile device', ip: '192.168.1.18', mac: '02:00:00:00:00:18', approved: true, online: true, lastSeen: now() },
          { id: 'unknown-demo', name: 'Unrecognized device', kind: 'Unidentified', ip: '192.168.1.67', mac: '02:00:00:00:00:67', approved: false, online: true, lastSeen: now() }
        ], events: []
      };
      event('info', 'Demo workspace ready', 'Sample devices and simulated ESP32 controls. No network has been scanned.');
    }
  })();
  const attempts = new Map();
  const send = (res, code, body) => { res.writeHead(code, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' }); res.end(JSON.stringify(body)); };
  const server = http.createServer(async (req, res) => {
    res.setHeader('X-Content-Type-Options', 'nosniff');
    res.setHeader('Referrer-Policy', 'same-origin');
    res.setHeader('X-Frame-Options', 'DENY');
    res.setHeader('Content-Security-Policy', "default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self' data:; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'self'");
    try {
      await ready;
      const url = new URL(req.url, 'http://localhost');
      if (!url.pathname.startsWith('/api/')) {
        const files = { '/': ['index.html', 'text/html'], '/app.js': ['app.js', 'text/javascript'], '/styles.css': ['styles.css', 'text/css'], '/favicon.svg': ['favicon.svg', 'image/svg+xml'] };
        const file = files[url.pathname];
        if (!file || req.method !== 'GET') return send(res, 404, { error: 'Not found' });
        res.writeHead(200, { 'Content-Type': file[1], 'Cache-Control': 'no-cache' });
        return res.end(await readFile(path.join(root, 'public', file[0])));
      }
      if (!['GET', 'POST'].includes(req.method)) return send(res, 405, { error: 'Method not allowed' });
      if (req.method === 'POST' && req.headers.origin && req.headers.origin !== `http://${req.headers.host}` && req.headers.origin !== `https://${req.headers.host}`) return send(res, 403, { error: 'Cross-origin request rejected' });
      let body = {};
      if (req.method === 'POST') {
        let raw = '';
        for await (const chunk of req) { raw += chunk; if (raw.length > 8192) return send(res, 413, { error: 'Request too large' }); }
        try { body = JSON.parse(raw || '{}'); } catch { return send(res, 400, { error: 'Invalid JSON' }); }
      }
      if (req.method === 'POST' && url.pathname === '/api/login') {
        const key = req.socket.remoteAddress;
        const attempt = attempts.get(key) || { count: 0, until: Date.now() + 60000 };
        if (attempt.until < Date.now()) { attempt.count = 0; attempt.until = Date.now() + 60000; }
        if (attempt.count >= 10) return send(res, 429, { error: 'Too many attempts. Try again in one minute.' });
        if (!equal(body.password, password)) {
          attempt.count++; attempts.set(key, attempt);
          event('danger', 'Sign-in rejected', 'An incorrect workspace password was submitted.'); await persist();
          return send(res, 401, { error: 'Incorrect workspace password' });
        }
        attempts.delete(key);
        const token = randomBytes(32).toString('hex'); sessions.set(token, Date.now() + 8 * 3600000);
        res.setHeader('Set-Cookie', `homeguard=${token}; HttpOnly; SameSite=Strict; Path=/; Max-Age=28800`);
        return send(res, 200, { ok: true });
      }
      const token = req.headers.cookie?.split(';').map(x => x.trim()).find(x => x.startsWith('homeguard='))?.slice(10);
      if (!sessions.has(token) || sessions.get(token) < Date.now()) {
        sessions.delete(token);
        return send(res, 401, { error: 'Sign in to your workspace' });
      }
      if (req.method === 'POST' && url.pathname === '/api/logout') {
        sessions.delete(token); res.setHeader('Set-Cookie', 'homeguard=; HttpOnly; SameSite=Strict; Path=/; Max-Age=0');
        return send(res, 200, { ok: true });
      }
      if (req.method === 'GET' && url.pathname === '/api/state') return send(res, 200, state);
      if (req.method !== 'POST') return send(res, 404, { error: 'Not found' });
      if (url.pathname === '/api/lights') {
        if (![0, 1].includes(body.index) || typeof body.on !== 'boolean') return send(res, 400, { error: 'Invalid light command' });
        if (state.mode !== 'manual') return send(res, 409, { error: 'Switch to Manual mode to control individual lights' });
        state.lights[body.index] = body.on;
        event('success', 'Simulated command acknowledged', `${body.index === 0 ? 'Living room' : 'Bedroom'} light turned ${body.on ? 'on' : 'off'} in simulator.`);
      } else if (url.pathname === '/api/mode') {
        if (!['manual', 'automatic', 'armed'].includes(body.mode)) return send(res, 400, { error: 'Invalid mode' });
        state.mode = body.mode; state.lights = [false, false]; state.motion = false;
        event('info', 'Home mode changed', `${body.mode[0].toUpperCase() + body.mode.slice(1)} mode enabled. Simulated lights reset to off.`);
      } else if (url.pathname === '/api/approve') {
        const device = state.devices.find(x => x.id === body.id);
        if (!device || typeof body.approved !== 'boolean') return send(res, 400, { error: 'Invalid device' });
        device.approved = body.approved;
        event(body.approved ? 'success' : 'warning', 'Device approval updated', `${device.name} marked ${body.approved ? 'approved' : 'unknown'}. This does not change router access.`);
      } else if (url.pathname === '/api/demo/motion') {
        state.motion = !state.motion;
        if (state.mode === 'automatic') state.lights = [state.motion, state.motion];
        event(state.mode === 'armed' && state.motion ? 'danger' : 'info', state.mode === 'armed' && state.motion ? 'Motion while armed' : 'Simulated motion changed', `PIR simulator: ${state.motion ? 'movement detected' : 'motion cleared'}.`);
      } else if (url.pathname === '/api/demo/scan') {
        state.lastScan = now(); state.devices.forEach(x => { x.lastSeen = state.lastScan; });
        const unknown = state.devices.filter(x => !x.approved).length;
        event(unknown ? 'warning' : 'success', 'Sample scan refreshed', `${state.devices.length} sample devices; ${unknown} unapproved. This was not a real LAN scan.`);
      } else return send(res, 404, { error: 'Not found' });
      await persist(); return send(res, 200, state);
    } catch (error) { console.error(error); if (!res.headersSent) send(res, 500, { error: 'Unable to complete request' }); else res.end(); }
  });
  return { server, ready, password };
}
if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  let configuration;
  try { configuration = loadConfiguration(root); }
  catch (error) { console.error(`Configuration error: ${error.message}`); process.exit(1); }
  const { host, port, password } = configuration;
  const app = createApp({ password });
  app.server.on('error', error => {
    if (error.code === 'EADDRINUSE') {
      console.error(`Port ${port} is already in use. Stop the earlier dashboard with Ctrl+C, then run npm start again.`);
      console.error(`To use another port in PowerShell: $env:PORT = '${port + 1}'; npm start`);
    } else console.error(`Unable to start dashboard: ${error.message}`);
    process.exitCode = 1;
  });
  await app.ready;
  app.server.listen(port, host, () => {
    console.log(`HomeGuard dashboard: http://${host === '0.0.0.0' ? 'localhost' : host}:${port}`);
    console.log(`Workspace password: ${app.password}`);
    console.log('Simulator mode: no physical device connected; no real network scanning.');
  });
}
