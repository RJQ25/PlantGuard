// PlantGuard web <-> Firebase. Shared by every page.
//
// How the website signs in (no password): the browser signs in to Firebase
// anonymously and shows its own uid as a QR code. The PlantGuard app scans it
// (Settings > Link web dashboard) and writes webLinks/<uid> with the owner's
// device id, name and plant. From then on this browser may read that one board.
//
// The app also keeps devices/<id>/profile up to date (name, profile photo,
// the chosen plant with its photo and care guide). Every page listens to it,
// so a change made on the phone shows up here within a few seconds.

import { initializeApp } from 'https://www.gstatic.com/firebasejs/10.12.2/firebase-app.js';
import {
  getAuth, signInAnonymously, onAuthStateChanged, signOut,
} from 'https://www.gstatic.com/firebasejs/10.12.2/firebase-auth.js';
import {
  getDatabase, ref, get, remove, onValue,
} from 'https://www.gstatic.com/firebasejs/10.12.2/firebase-database.js';

const firebaseConfig = {
  apiKey: 'AIzaSyBUthkqHO0AkHG3qM6E0jHt7F2iwDpGG3M',
  authDomain: 'plantguard-27d5f.firebaseapp.com',
  databaseURL: 'https://plantguard-27d5f-default-rtdb.asia-southeast1.firebasedatabase.app',
  projectId: 'plantguard-27d5f',
  storageBucket: 'plantguard-27d5f.firebasestorage.app',
  messagingSenderId: '551031147190',
  appId: '1:551031147190:web:c5d6422435f005cf753417',
};

export const app = initializeApp(firebaseConfig);
export const auth = getAuth(app);
export const db = getDatabase(app);

/** The signed-in browser user, or null (waits for Firebase to restore it). */
export function currentUser() {
  return new Promise(resolve => {
    const off = onAuthStateChanged(auth, user => { off(); resolve(user); });
  });
}

/** An anonymous user for this browser, created the first time. */
export async function ensureUser() {
  return (await currentUser()) || (await signInAnonymously(auth)).user;
}

/** This browser's link record, or null when the app has not linked it yet. */
export async function getLink(user) {
  const snap = await get(ref(db, `webLinks/${user.uid}`));
  return snap.exists() ? snap.val() : null;
}

/** Forget the link and the anonymous user, back to the landing page. */
export async function logout() {
  try { sessionStorage.removeItem(SHELL_CACHE); } catch (e) { /* ignore */ }
  const user = auth.currentUser;
  if (user) {
    try { await remove(ref(db, `webLinks/${user.uid}`)); } catch (e) { console.warn(e); }
    await signOut(auth);
  }
  location.href = 'index.html';
}

const esc = s => String(s ?? '').replace(/[&<>"']/g, c =>
  ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
export { esc };

export const fmtDate = d => d.toLocaleDateString('en-US', { month: 'long', day: 'numeric', year: 'numeric' });
export const fmtTime = d => d.toLocaleTimeString('en-US', { hour: 'numeric', minute: '2-digit' });
export const fmtShort = d => `${d.toLocaleDateString('en-US', { month: 'short', day: 'numeric' })}, ${fmtTime(d)}`;

/** "2 days ago", "Today", ... for a millisecond timestamp. */
export function daysAgo(ms) {
  if (!ms) return '';
  const day = 86400000;
  const start = new Date(); start.setHours(0, 0, 0, 0);
  const n = Math.round((start.getTime() - new Date(ms).setHours(0, 0, 0, 0)) / day);
  if (n <= 0) return 'Today';
  if (n === 1) return 'Yesterday';
  return `${n} days ago`;
}

// ---------------------------------------------------------------------------
// Profile: who is signed in on the phone, their photo and their plant
// ---------------------------------------------------------------------------

/**
 * A round avatar with the person's initials, for when they have not set a
 * profile photo in the app. Returned as an SVG data URL so it works anywhere
 * an <img> does.
 */
export function initialsAvatar(name) {
  const parts = String(name || 'PlantGuard').trim().split(/[\s._-]+/).filter(Boolean);
  const initials = ((parts[0] || 'P')[0] + (parts.length > 1 ? parts[parts.length - 1][0] : '')).toUpperCase();
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 96 96">`
    + `<defs><linearGradient id="g" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#5f9a36"/><stop offset="1" stop-color="#1e3a17"/></linearGradient></defs>`
    + `<rect width="96" height="96" fill="url(#g)"/>`
    + `<text x="48" y="50" dy=".35em" text-anchor="middle" font-family="DM Sans, Inter, Arial, sans-serif" font-size="38" font-weight="700" fill="#e9f6dc">${esc(initials)}</text></svg>`;
  return `data:image/svg+xml;charset=utf-8,${encodeURIComponent(svg)}`;
}

let profile = null;
const profileListeners = new Set();

/** Runs cb now (if the profile is known) and every time it changes. */
export function onProfile(cb) {
  profileListeners.add(cb);
  if (profile) cb(profile);
  return () => profileListeners.delete(cb);
}

function mergeProfile(p, link) {
  p = p || {};
  const email = p.email || link.email || '';
  const name = p.name || link.name || (email ? email.split('@')[0] : 'PlantGuard user');
  const plant = (p.plant && p.plant.name) ? p.plant : (link.plant || {});
  return {
    name,
    email,
    avatar: p.avatar || null,
    avatarSrc: p.avatar || initialsAvatar(name),
    plant,
    deviceId: link.deviceId,
    linkedAt: link.linkedAt || null,
  };
}

/** Puts the profile into the parts every page shares (top bar + pop-up). */
function greeting() {
  const h = new Date().getHours();
  return h < 12 ? 'Good morning' : h < 18 ? 'Good afternoon' : 'Good evening';
}

function applyProfile(pr) {
  const first = String(pr.name).split(/\s+/)[0];
  const tn = document.getElementById('top-name');
  if (tn) tn.textContent = pr.name;
  const tg = document.getElementById('top-greet');
  if (tg) tg.textContent = `${greeting()}, ${first}`;
  const sp = document.getElementById('side-plant');
  if (sp) {
    sp.hidden = false;
    sp.querySelector('b').textContent = pr.plant.name || 'My plant';
    const img = sp.querySelector('img');
    if (pr.plant.photo) { if (img.getAttribute('src') !== pr.plant.photo) img.src = pr.plant.photo; img.hidden = false; }
    else img.hidden = true;
  }
  document.querySelectorAll('.topbar .avatar img').forEach(img => {
    if (img.getAttribute('src') !== pr.avatarSrc) img.src = pr.avatarSrc;
    img.alt = pr.name;
  });

  const box = document.querySelector('#profile .profile');
  if (!box) return;
  const rows = [
    ['Name', pr.name],
    ['Email', pr.email || '—'],
    ['My plant', pr.plant.name || '—'],
    ['Device', pr.deviceId || '—'],
    ['Linked', pr.linkedAt ? fmtShort(new Date(pr.linkedAt)) : '—'],
  ];
  box.innerHTML = `
    <header><h2 id="profile-title">Profile</h2><button type="button" data-close aria-label="Close profile">✕</button></header>
    <div class="pf-hero">
      <img src="${esc(pr.avatarSrc)}" alt="${esc(pr.name)}">
      <div><b>${esc(pr.name)}</b><span>Viewing from the web</span></div>
    </div>
    <dl>${rows.map(([k, v]) => `<div><dt>${esc(k)}</dt><dd>${esc(v)}</dd></div>`).join('')}</dl>
    <p class="pf-note">Change your name, photo or plant in the PlantGuard app. This page updates by itself.</p>
    <a class="pf-logout" href="#">Log out of this browser</a>`;
  box.querySelector('[data-close]').addEventListener('click', () => {
    document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape' }));
  });
  box.querySelector('.pf-logout').addEventListener('click', e => { e.preventDefault(); logout(); });
}

/**
 * For the inside pages: no link means back to the landing page with the QR
 * open. Otherwise fills the parts every page shares (date, profile, log out)
 * and keeps the profile live.
 */
export async function requireLink({ optional = false } = {}) {
  const user = await currentUser();
  const link = user ? await getLink(user).catch(() => null) : null;
  const dateEl = document.querySelector('.top-date .search');
  if (dateEl) dateEl.textContent = fmtDate(new Date());
  if (!user || !link) {
    if (optional) {
      document.body.classList.add('pg-ready', 'not-linked');
      const greet = document.getElementById('top-greet');
      if (greet) greet.textContent = 'PlantGuard';
      return null;
    }
    location.replace('index.html#connect');
    return null;
  }

  document.querySelectorAll('a.logout').forEach(a => a.addEventListener('click', event => {
    event.preventDefault();
    logout();
  }));

  // First paint with what the link already carries, then go live.
  profile = mergeProfile(null, link);
  applyProfile(profile);
  onValue(ref(db, `devices/${link.deviceId}/profile`), snap => {
    profile = mergeProfile(snap.val(), link);
    saveShell();
    applyProfile(profile);
    profileListeners.forEach(cb => cb(profile));
  }, err => console.warn('profile', err));

  watchDevice(link.deviceId);

  // Content fades in once it is real, instead of flashing the design text.
  requestAnimationFrame(() => document.body.classList.add('pg-ready'));

  return { user, link, get profile() { return profile; } };
}

// ---------------------------------------------------------------------------
// Live status for the shell: the Live pill, the plant card in the sidebar
// and the notifications drop-down are all built from the latest readings.
// ---------------------------------------------------------------------------

let lastState = null;
function watchDevice(deviceId) {
  onValue(ref(db, `devices/${deviceId}/state`), snap => {
    lastState = snap.val();
    saveShell();
    renderShell();
  }, err => console.warn('state', err));
  onProfile(() => renderShell());
  setInterval(renderShell, 30000);
}

function noteItem(icon, tone, title, text, when) {
  return `<article class="note ${tone}"><span class="n-ic">${icon}</span><div><b>${esc(title)}</b><p>${esc(text)}</p>${when ? `<small>${esc(when)}</small>` : ''}</div></article>`;
}

function renderShell() {
  const st = lastState;
  const plant = (profile && profile.plant) || {};
  const live = !!(st && st.updatedAt && Date.now() / 1000 - st.updatedAt < 120);
  const at = st && st.updatedAt ? new Date(st.updatedAt * 1000) : null;

  const pill = document.getElementById('top-live');
  if (pill) {
    pill.hidden = !st;
    pill.dataset.live = live ? '1' : '0';
    pill.querySelector('span').textContent = live ? 'Live' : 'Offline';
  }

  const notes = [];
  if (!st) notes.push(noteItem('⏳', 'info', 'Waiting for your PlantGuard', 'No readings have arrived yet.', ''));
  else {
    const s = st.sensors || {};
    const m = Number(s.moisture ?? 0), t = Number(s.temperature ?? 0), h = Number(s.humidity ?? 0);
    const lo = Number(plant.moistureLow ?? 30), hi = Number(plant.moistureHigh ?? 70);
    const tl = Number(plant.tempLow ?? 18), th = Number(plant.tempHigh ?? 30);
    const tankOk = Number((st.water || {}).litres ?? 0) > 5;
    const when = at ? fmtShort(at) : '';
    if (!live) notes.push(noteItem('📡', 'warn', 'PlantGuard is offline', `No new readings since ${when}. Check its power and Wi-Fi.`, when));
    if (st.pumpOn) notes.push(noteItem('💧', 'water', 'Watering now', 'The pump is running until the soil is moist again.', when));
    if (m < lo) notes.push(noteItem('🌱', 'warn', 'Your plant is thirsty', `Soil moisture is ${Math.round(m)}%, below ${Math.round(lo)}%.`, when));
    if (m > hi) notes.push(noteItem('🌧', 'warn', 'Soil is very wet', `Soil moisture is ${Math.round(m)}%, above ${Math.round(hi)}%.`, when));
    if (!tankOk) notes.push(noteItem('🪣', 'warn', 'Low water supply', 'Refill the tank so automatic watering can work.', when));
    if (t > th) notes.push(noteItem('🌡', 'warn', 'Too hot', `It is ${t.toFixed(1)}°C; your plant prefers up to ${Math.round(th)}°C.`, when));
    if (t < tl) notes.push(noteItem('❄', 'warn', 'Too cold', `It is ${t.toFixed(1)}°C; your plant prefers at least ${Math.round(tl)}°C.`, when));
    if (!notes.length) notes.push(noteItem('✅', 'ok', 'All good', `Moisture ${Math.round(m)}% · ${t.toFixed(1)}°C · humidity ${Math.round(h)}%.`, when));
  }
  if (profile && profile.linkedAt) notes.push(noteItem('🔗', 'info', 'Browser linked', 'This browser can view your PlantGuard.', fmtShort(new Date(profile.linkedAt))));
  const list = document.getElementById('note-list');
  if (list && list.innerHTML !== notes.join('')) list.innerHTML = notes.join('');
  const warn = notes.some(n => n.includes('note warn'));
  document.querySelectorAll('.bell i').forEach(i => { i.hidden = !warn; });

  const sp = document.getElementById('side-plant');
  if (sp && st) {
    const m = Number((st.sensors || {}).moisture ?? 0);
    const lo = Number(plant.moistureLow ?? 30);
    const txt = !live ? 'Offline' : st.pumpOn ? 'Watering' : m < lo ? 'Needs water' : 'Healthy';
    sp.dataset.tone = !live || m < lo ? 'warn' : 'ok';
    const span = sp.querySelector('small span');
    if (span.textContent !== txt) span.textContent = txt;
  }
}

// ---------------------------------------------------------------------------
// Smooth updates: numbers count to their new value, text cross-fades
// ---------------------------------------------------------------------------

const running = new WeakMap();
const ease = k => 1 - Math.pow(1 - k, 3);

/** Counts el's number from its last value to `to` (first time: just sets it). */
export function tweenNumber(el, to, fmt, ms = 800) {
  if (!el) return;
  const from = Number(el.dataset.v);
  el.dataset.v = String(to);
  cancelAnimationFrame(running.get(el));
  if (!Number.isFinite(from) || !Number.isFinite(to) || from === to
      || matchMedia('(prefers-reduced-motion: reduce)').matches) {
    el.textContent = Number.isFinite(to) ? fmt(to) : '—';
    return;
  }
  const t0 = performance.now();
  const step = now => {
    const k = Math.min(1, (now - t0) / ms);
    el.textContent = fmt(from + (to - from) * ease(k));
    if (k < 1) running.set(el, requestAnimationFrame(step));
  };
  running.set(el, requestAnimationFrame(step));
}

/** Replaces el's text with a short fade, only when it actually changes. */
export function swapText(el, text, cls) {
  if (!el) return;
  if (cls !== undefined && el.dataset.cls !== cls) {
    if (el.dataset.cls) el.classList.remove(...el.dataset.cls.split(' ').filter(Boolean));
    if (cls) el.classList.add(...cls.split(' ').filter(Boolean));
    el.dataset.cls = cls;
  }
  if (el.textContent === text) return;
  el.textContent = text;
  el.classList.remove('swap');
  void el.offsetWidth; // restart the animation
  el.classList.add('swap');
}

/** Briefly highlights an element (a reading that just changed). */
export function flash(el) {
  if (!el) return;
  el.classList.remove('flash');
  void el.offsetWidth;
  el.classList.add('flash');
}


// ---------------------------------------------------------------------------
// Instant page switches: the profile and latest reading are kept for this tab
// session, so the next dashboard page paints them straight away while
// Firebase reconnects in the background (no blank, no "refresh" feeling).
// ---------------------------------------------------------------------------
const SHELL_CACHE = 'pg-shell';
let shellCache = null;
try { shellCache = JSON.parse(sessionStorage.getItem(SHELL_CACHE) || 'null'); } catch (e) { shellCache = null; }

function saveShell() {
  try { sessionStorage.setItem(SHELL_CACHE, JSON.stringify({ profile, state: lastState })); } catch (e) { /* storage full or blocked */ }
}

/** The last reading seen on the previous page, for an instant first paint. */
export const cachedState = () => (shellCache && shellCache.state) || null;

if (shellCache && shellCache.profile && document.querySelector('.topbar')) {
  profile = shellCache.profile;
  lastState = shellCache.state || null;
  applyProfile(profile);
  renderShell();
  const dateEl = document.querySelector('.top-date .search');
  if (dateEl) dateEl.textContent = fmtDate(new Date());
  document.body.classList.add('pg-ready', 'pg-warm');
}
