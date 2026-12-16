const paths = {
  overview: '<rect x="3" y="3" width="7" height="7" rx="1.5"/><rect x="14" y="3" width="7" height="7" rx="1.5"/><rect x="3" y="14" width="7" height="7" rx="1.5"/><rect x="14" y="14" width="7" height="7" rx="1.5"/>',
  devices: '<rect x="3" y="3" width="13" height="10" rx="2"/><path d="M7 17h5M10 13v4"/><rect x="16" y="10" width="5" height="11" rx="1.5"/>',
  bulb: '<path d="M9 18h6M10 21h4M8.5 14.5a6 6 0 1 1 7 0c-1 .7-1 1.5-1 2.5h-5c0-1-.1-1.8-1-2.5Z"/>',
  shield: '<path d="m12 3 8 3v6c0 5-8 9-8 9s-8-4-8-9V6l8-3Z"/><path d="m8.5 11.5 2.5 2.5 4.5-5"/>',
  warning: '<path d="m10.3 4.6-8 14A1.6 1.6 0 0 0 3.7 21h16.6a1.6 1.6 0 0 0 1.4-2.4l-8-14a2 2 0 0 0-3.4 0Z"/><path d="M12 9v5M12 17h.01"/>',
  activity: '<path d="M3 12h4l3-8 4 16 3-8h4"/>',
  search: '<circle cx="10.5" cy="10.5" r="6.5"/><path d="m16 16 5 5"/>',
  refresh: '<path d="M20 7v5h-5M4 17v-5h5"/><path d="M6.5 6.5a8 8 0 0 1 13 3M4.5 14.5a8 8 0 0 0 13 3"/>',
  scan: '<path d="M8 3H3v5M16 3h5v5M3 16v5h5M21 16v5h-5M3 12h18"/>',
  lock: '<rect x="5" y="10" width="14" height="11" rx="2"/><path d="M8 10V7a4 4 0 0 1 8 0v3M12 14v3"/>',
  motion: '<circle cx="12" cy="5" r="2"/><path d="m9 21 3-6 3 6M6 10l4-2h4l4 2M12 8v7M3 5a12 12 0 0 0 0 12M21 5a12 12 0 0 1 0 12"/>',
  mic: '<rect x="9" y="2" width="6" height="12" rx="3"/><path d="M5 10v2a7 7 0 0 0 14 0v-2M12 19v3M8 22h8"/>',
  check: '<path d="m5 12 4 4L19 6"/>',
  info: '<circle cx="12" cy="12" r="9"/><path d="M12 11v6M12 7h.01"/>',
  download: '<path d="M12 3v12m-5-5 5 5 5-5M4 16v4h16v-4"/>',
  logout: '<path d="M9 4H4v16h5M13 7l5 5-5 5M8 12h13"/>',
  laptop: '<rect x="5" y="4" width="14" height="12" rx="1"/><path d="m5 16-3 4h20l-3-4"/>',
  phone: '<rect x="7" y="2" width="10" height="20" rx="2"/><path d="M11 18h2"/>',
  chip: '<rect x="6" y="6" width="12" height="12" rx="2"/><path d="M9 2v4M15 2v4M9 18v4M15 18v4M2 9h4M2 15h4M18 9h4M18 15h4"/>'
};
const icon = name => `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${paths[name] || paths.devices}</svg>`;
document.querySelectorAll('[data-icon]').forEach(el => { el.innerHTML = icon(el.dataset.icon); });
const $ = s => document.querySelector(s);
const esc = value => String(value).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
let state, toastTimer, busy = false, poll;
function toast(message) { $('#toast').textContent = message; $('#toast').hidden = false; clearTimeout(toastTimer); toastTimer = setTimeout(() => { $('#toast').hidden = true; }, 5000); }
async function api(route, body) {
  const response = await fetch(`/api/${route}`, { method: body === undefined ? 'GET' : 'POST', headers: { 'Content-Type': 'application/json' }, ...(body !== undefined ? { body: JSON.stringify(body) } : {}) });
  const result = await response.json();
  if (!response.ok) { if (response.status === 401 && route !== 'login') showLogin(); throw new Error(result.error || 'Request failed'); }
  return result;
}
function showLogin() { clearInterval(poll); $('#workspace').hidden = true; $('#login').hidden = false; }
async function load() { state = await api('state'); $('#login').hidden = true; $('#workspace').hidden = false; render(); }
function startPolling() { clearInterval(poll); poll = setInterval(() => { if (!busy && !document.hidden && !$('#workspace').hidden) load().catch(() => { $('.connection').textContent = 'Connection unavailable'; }); }, 15000); }
function deviceIcon(d) { return d.kind === 'Computer' ? 'laptop' : d.kind === 'Mobile device' ? 'phone' : d.kind === 'Microcontroller' ? 'chip' : 'devices'; }
function status(d) { return `<span class="status ${d.approved ? '' : 'unknown'}"><i></i>${d.approved ? 'Approved' : 'Unknown'}</span>`; }
function deviceName(d) { return `<div class="device-name"><span class="device-icon">${icon(deviceIcon(d))}</span><div><strong>${esc(d.name)}</strong><small>${esc(d.kind)}</small></div></div>`; }
function renderDevices() {
  const query = $('#search').value.trim().toLowerCase(), filter = $('#status-filter').value;
  const devices = state.devices.filter(d => `${d.name} ${d.ip} ${d.mac}`.toLowerCase().includes(query) && (filter === 'all' || d.approved === (filter === 'approved')));
  $('#device-rows').innerHTML = devices.map(d => `<tr><td>${deviceName(d)}</td><td class="ip">${esc(d.ip)}</td><td>${status(d)}</td><td><button class="details-button" data-device="${esc(d.id)}" aria-label="View ${esc(d.name)} details">Details ↗</button></td></tr>`).join('');
  $('#device-cards').innerHTML = devices.map(d => `<article class="device-card">${deviceName(d)}${status(d)}<span class="ip">${esc(d.ip)}</span><button class="details-button" data-device="${esc(d.id)}" aria-label="View ${esc(d.name)} details">Details ↗</button></article>`).join('');
  $('#empty-devices').hidden = devices.length > 0;
}
function ago(time) { const sec = Math.max(0, Math.floor((Date.now() - new Date(time)) / 1000)); return sec < 60 ? 'Just now' : sec < 3600 ? `${Math.floor(sec / 60)}m ago` : sec < 86400 ? `${Math.floor(sec / 3600)}h ago` : new Date(time).toLocaleDateString(); }
function render() {
  const unknown = state.devices.filter(d => !d.approved).length;
  $('#total-count').textContent = state.devices.length;
  $('#approved-count').textContent = state.devices.length - unknown;
  $('#unknown-count').textContent = unknown;
  $('#unknown-caption').textContent = unknown ? 'Awaiting your review' : 'All sample devices reviewed';
  $('#lights-count').textContent = state.lights.filter(Boolean).length;
  $('#device-badge').textContent = state.devices.length;
  $('#nav-device-count').textContent = state.devices.length;
  $('#scan-time').textContent = state.lastScan ? `Sample refresh ${ago(state.lastScan)}` : 'Sample scan not yet run';
  $('.connection').innerHTML = '<i></i> Local server connected';
  $('#mode-description').textContent = { manual: 'You’re in control', automatic: 'Motion controls lighting', armed: 'Motion raises an alert' }[state.mode];
  document.querySelectorAll('[data-mode]').forEach(b => { b.classList.toggle('active', b.dataset.mode === state.mode); b.setAttribute('aria-pressed', String(b.dataset.mode === state.mode)); });
  $('#light-controls').innerHTML = state.lights.map((on, index) => `<div class="light-row ${on ? 'on' : ''}"><span class="light-icon">${icon('bulb')}</span><div class="light-name"><strong>${index === 0 ? 'Living room' : 'Bedroom'}</strong><small>${on ? 'On' : 'Off'} · Simulated LED ${index + 1}</small></div><button class="toggle" role="switch" aria-label="${index === 0 ? 'Living room' : 'Bedroom'} light" aria-checked="${on}" data-light="${index}" ${state.mode !== 'manual' ? 'disabled title="Select Manual mode to control lights"' : ''}></button></div>`).join('');
  $('#motion-status').textContent = state.motion ? state.mode === 'armed' ? 'Motion detected · alert raised' : 'Movement detected' : 'No movement';
  $('#motion').innerHTML = `${icon('motion')}${state.motion ? 'Clear simulated motion' : 'Simulate motion'}`;
  $('#motion-dot').classList.toggle('alert-dot', state.motion);
  $('#activity-list').innerHTML = state.events.slice(0, 8).map(e => `<article class="event"><span class="event-icon ${esc(e.type)}">${icon(e.type === 'danger' || e.type === 'warning' ? 'warning' : e.type === 'success' ? 'check' : 'activity')}</span><div class="event-text"><strong>${esc(e.title)}</strong><p>${esc(e.detail)}</p></div><time datetime="${esc(e.at)}" title="${esc(new Date(e.at).toLocaleString())}">${ago(e.at)}</time></article>`).join('');
  renderDevices();
}
async function command(route, body, message) {
  if (busy) return; busy = true;
  try { state = await api(route, body); render(); if (message) toast(message); }
  catch (error) { toast(error.message); } finally { busy = false; }
}
$('#login-form').addEventListener('submit', async e => {
  e.preventDefault(); const button = e.submitter; button.disabled = true; $('#login-error').textContent = '';
  try { await api('login', { password: $('#password').value }); $('#password').value = ''; await load(); startPolling(); }
  catch (error) { $('#login-error').textContent = error.message; } finally { button.disabled = false; }
});
async function logout() { try { await api('logout', {}); showLogin(); } catch (error) { toast(error.message); } }
$('#logout').addEventListener('click', logout); $('#mobile-logout').addEventListener('click', logout);
$('#refresh').addEventListener('click', () => load().then(() => toast('Dashboard refreshed')).catch(e => toast(e.message)));
$('#scan').addEventListener('click', () => command('demo/scan', {}, 'Sample inventory refreshed. No real network scan was performed.'));
$('#motion').addEventListener('click', () => command('demo/motion', {}));
document.querySelectorAll('[data-mode]').forEach(b => b.addEventListener('click', () => command('mode', { mode: b.dataset.mode })));
$('#light-controls').addEventListener('click', e => { const b = e.target.closest('[data-light]'); if (b) { const index = Number(b.dataset.light); command('lights', { index, on: !state.lights[index] }); } });
$('#search').addEventListener('input', renderDevices); $('#status-filter').addEventListener('change', renderDevices);
function details(d) {
  $('#dialog-title').textContent = d.name;
  $('#dialog-body').innerHTML = `<p>Sample inventory record. Approval marks a device as reviewed; it does not block or permit network traffic.</p><dl><dt>Device type</dt><dd>${esc(d.kind)}</dd><dt>IP address</dt><dd>${esc(d.ip)}</dd><dt>MAC address</dt><dd>${esc(d.mac)}</dd><dt>Status</dt><dd>${status(d)}</dd><dt>Last sample</dt><dd>${esc(new Date(d.lastSeen).toLocaleString())}</dd></dl><button id="approve-device" class="button ${d.approved ? 'secondary' : 'primary'}">${d.approved ? 'Remove approval' : 'Approve this device'}</button>`;
  $('#approve-device').addEventListener('click', async () => { $('#details-dialog').close(); await command('approve', { id: d.id, approved: !d.approved }, 'Device review updated. Router access is unchanged.'); });
  $('#details-dialog').showModal();
}
document.addEventListener('click', e => { const b = e.target.closest('[data-device]'); if (b) { const d = state.devices.find(d => d.id === b.dataset.device); if (d) details(d); } });
$('#close-dialog').addEventListener('click', () => $('#details-dialog').close());
$('#details-dialog').addEventListener('click', e => { if (e.target === $('#details-dialog')) { const r = e.target.getBoundingClientRect(); if (e.clientX < r.left || e.clientX > r.right || e.clientY < r.top || e.clientY > r.bottom) e.target.close(); } });
$('#demo-info').addEventListener('click', () => {
  $('#dialog-title').textContent = 'Your prototype workspace';
  $('#dialog-body').innerHTML = '<p>The browser is connected to a real local Node.js server. Login, device approval, event history, search, filtering and log export work.</p><p>The inventory is sample data. LED commands and PIR input use a software simulator. ESP32 hardware, live network discovery, voice control and Firebase are not connected in this milestone.</p><p>Changes are saved on this laptop. There is no network firewall enforcement.</p>';
  $('#details-dialog').showModal();
});
$('#export').addEventListener('click', () => { const blob = new Blob([JSON.stringify({ source: 'HomeGuard simulator', exportedAt: new Date().toISOString(), events: state.events }, null, 2)], { type: 'application/json' }); const link = document.createElement('a'); link.href = URL.createObjectURL(blob); link.download = 'homeguard-demo-events.json'; link.click(); setTimeout(() => URL.revokeObjectURL(link.href), 1000); });
document.querySelectorAll('[data-nav]').forEach(a => a.addEventListener('click', () => { document.querySelectorAll('[data-nav]').forEach(n => n.classList.toggle('active', n.dataset.nav === a.dataset.nav)); }));
load().then(startPolling).catch(error => { if (!error.message.includes('Sign in')) $('#login-error').textContent = error.message; });
