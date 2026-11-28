// Dashboard: live readings from devices/<id>/state, the last 24 hours from
// devices/<id>/history and the plant from devices/<id>/profile.
//
// Nothing here rebuilds the page when data arrives. Numbers count to their
// new value, bars glide, labels cross-fade and the chart lines morph into
// their new shape, the same way the phone app animates.

import {
  ref, onValue, query, limitToLast,
} from 'https://www.gstatic.com/firebasejs/10.12.2/firebase-database.js';
import {
  db, requireLink, onProfile, cachedState, esc, fmtDate, fmtTime, daysAgo,
  tweenNumber, swapText, flash,
} from './pg-firebase.js';

let range = { mLow: 30, mHigh: 70, tLow: 18, tHigh: 30, hLow: 40, hHigh: 80 };
let lastState = null;
let historyRows = [];

function start({ link }) {
  const deviceId = link.deviceId;
  document.getElementById('today').textContent = fmtDate(new Date());

  if (!profileHooked) { profileHooked = true; onProfile(renderProfile); }

  onValue(ref(db, `devices/${deviceId}/state`), snap => {
    lastState = snap.val();
    if (lastState) renderState(lastState);
    else noData();
    chart.update(historyRows, lastState);
  }, showError);

  // Re-check "online" every 15 s even when no new data arrives.
  setInterval(() => { if (lastState) renderFreshness(lastState); }, 15000);

  onValue(query(ref(db, `devices/${deviceId}/history`), limitToLast(120)), snap => {
    const rows = [];
    snap.forEach(c => { const v = c.val(); if (v && v.t) rows.push(v); });
    historyRows = rows;
    chart.update(historyRows, lastState);
  }, showError);
}

// ---------------------------------------------------------------------------
// Profile + plant
// ---------------------------------------------------------------------------

function renderProfile(pr) {
  const plant = pr.plant || {};
  const first = String(pr.name).split(/\s+/)[0];
  swapText(document.querySelector('.welcome h1'), `Welcome back, ${first}!`);
  swapText(document.getElementById('welcome-sub'),
    plant.name ? `Here is how your ${plant.name} is doing.` : 'Here is how your plant is doing.');
  const av = document.querySelector('.welcome-av');
  if (av.getAttribute('src') !== pr.avatarSrc) av.src = pr.avatarSrc;

  range = {
    mLow: num(plant.moistureLow, 30), mHigh: num(plant.moistureHigh, 70),
    tLow: num(plant.tempLow, 18), tHigh: num(plant.tempHigh, 30),
    hLow: num(plant.humidityLow, 40), hHigh: num(plant.humidityHigh, 80),
  };
  setBand('moisture', range.mLow, range.mHigh, 100);
  setBand('temperature', range.tLow, range.tHigh, 50);
  setBand('humidity', range.hLow, range.hHigh, 100);
  if (lastState) renderState(lastState);

  // ---- plant card ----
  swapText(document.querySelector('.plant h2'), plant.name || 'My plant');
  swapText(document.querySelector('.plant .latin'), plant.scientific || '');
  document.getElementById('custom-badge').hidden = !plant.custom;
  const desc = document.getElementById('plant-desc');
  swapText(desc, plant.description || '');
  desc.hidden = !plant.description;

  const photo = document.querySelector('.plant-photo img');
  const art = document.querySelector('.plant-photo svg');
  if (plant.photo) {
    if (photo.getAttribute('src') !== plant.photo) {
      photo.classList.remove('in');
      photo.onload = () => photo.classList.add('in');
      photo.src = plant.photo;
    }
    photo.alt = plant.name || '';
    photo.hidden = false; art.style.display = 'none';
  } else {
    photo.hidden = true; art.style.display = '';
  }

  const chips = [
    ['Family', plant.family], ['Type', plant.type],
    ['Best location', plant.bestLocation], ['Origin', plant.origin],
    ['Care', plant.difficulty],
    ['Planted', plant.plantedOn ? daysAgo(plant.plantedOn) : ''],
    ['Last watered', plant.lastWatered ? daysAgo(plant.lastWatered) : ''],
  ].filter(([, v]) => v);
  const html = chips.map(([k, v]) => `<span class="chip">${esc(k)}: <b>${esc(v)}</b></span>`).join('');
  const box = document.querySelector('.plant .chips');
  if (box.innerHTML !== html) box.innerHTML = html;

  // ---- care guide ----
  const guide = [
    ['Light', plant.light, 'M12 7a5 5 0 1 0 0 10 5 5 0 0 0 0-10zM11 1h2v3h-2zm0 19h2v3h-2zM1 11h3v2H1zm19 0h3v2h-3zM4.2 5.6l1.4-1.4 2.1 2.1-1.4 1.4zm12.1 12.1 1.4-1.4 2.1 2.1-1.4 1.4zM4.2 18.4l2.1-2.1 1.4 1.4-2.1 2.1zM16.3 6.3l2.1-2.1 1.4 1.4-2.1 2.1z'],
    ['Water', plant.water, 'M12 2.5C8 8 5 11.2 5 15a7 7 0 0 0 14 0c0-3.8-3-7-7-12.5z'],
    ['Temperature', plant.temperature, 'M14 14.8V5a2 2 0 0 0-4 0v9.8a4 4 0 1 0 4 0z'],
    ['Humidity', plant.humidity, 'M12 2C9.6 5.4 8 7.5 8 9.6a4 4 0 0 0 8 0C16 7.5 14.4 5.4 12 2zM6.5 13.2c-1.6 2.2-2.5 3.4-2.5 4.7a2.5 2.5 0 0 0 5 0c0-1.3-.9-2.5-2.5-4.7zm11 0c-1.6 2.2-2.5 3.4-2.5 4.7a2.5 2.5 0 0 0 5 0c0-1.3-.9-2.5-2.5-4.7z'],
    ['Soil', plant.soil, 'M3 14h18v7H3zm4-4c0-2.2 2.2-4 5-4s5 1.8 5 4z'],
  ].filter(([, v]) => v);
  const cg = document.querySelector('.care-guide');
  cg.hidden = !guide.length;
  const grid = guide.map(([k, v, d]) =>
    `<div class="cg"><i><svg viewBox="0 0 24 24" aria-hidden="true"><path d="${d}"/></svg></i><small>${esc(k)}</small><p>${esc(v)}</p></div>`).join('');
  const gridEl = cg.querySelector('.care-grid');
  if (gridEl.innerHTML !== grid) gridEl.innerHTML = grid;
  swapText(cg.querySelector('.cg-meta'),
    `Ideal: moisture ${Math.round(range.mLow)}–${Math.round(range.mHigh)}% · ${Math.round(range.tLow)}–${Math.round(range.tHigh)}°C · humidity ${Math.round(range.hLow)}–${Math.round(range.hHigh)}%`);
  const imp = cg.querySelector('.cg-important');
  imp.hidden = !plant.important;
  swapText(imp, plant.important || '');
}

const num = (v, d) => (Number.isFinite(Number(v)) && v !== null && v !== '' ? Number(v) : d);

/** The plant's ideal range drawn as a faint band behind each bar. */
function setBand(key, lo, hi, max) {
  const b = document.querySelector(`.metric[data-key="${key}"] .band`);
  if (!b) return;
  b.style.left = `${clamp(lo / max * 100)}%`;
  b.style.width = `${clamp((hi - lo) / max * 100)}%`;
}

// ---------------------------------------------------------------------------
// Live readings
// ---------------------------------------------------------------------------

const clamp = v => Math.max(0, Math.min(100, v));

function level(v, lo, hi) {
  if (v < lo) return 'low';
  if (v > hi) return 'high';
  return 'ok';
}

function setMetric(key, value, fmt, pct, label, tone) {
  const card = document.querySelector(`.metric[data-key="${key}"]`);
  const v = card.querySelector('.value');
  const changed = v.dataset.v !== String(value);
  tweenNumber(v, value, fmt);
  card.querySelector('.bar i').style.width = `${clamp(pct)}%`;
  card.dataset.tone = tone;
  swapText(card.querySelector('.tag'), label, tone === 'ok' ? 'ok' : 'warn');
  if (changed && v.dataset.seen) flash(card);
  v.dataset.seen = '1';
}

function renderState(st) {
  const s = st.sensors || {};
  const m = Number(s.moisture ?? 0), t = Number(s.temperature ?? 0), h = Number(s.humidity ?? 0);
  const r = range;

  const mL = level(m, r.mLow, r.mHigh), tL = level(t, r.tLow, r.tHigh), hL = level(h, r.hLow, r.hHigh);
  setMetric('moisture', Math.round(m), x => `${Math.round(x)}%`, m,
    { low: 'Dry - needs water', ok: 'Normal', high: 'Very wet' }[mL], mL);
  setMetric('temperature', Math.round(t * 10) / 10, x => `${x.toFixed(1)}°C`, (t / 50) * 100,
    { low: 'Too cold', ok: 'Good', high: 'Too hot' }[tL], tL);
  setMetric('humidity', Math.round(h), x => `${Math.round(x)}%`, h,
    { low: 'Too dry', ok: 'Optimal', high: 'Very humid' }[hL], hL);

  const w = st.water || {};
  const tankOk = Number(w.litres ?? 0) > 5;

  const statusText = st.pumpOn ? 'Watering now'
    : mL === 'low' ? 'Needs water'
    : (tL !== 'ok' || hL !== 'ok') ? 'Check conditions' : 'Healthy';
  const good = statusText === 'Healthy' || statusText === 'Watering now';
  const statusCard = document.querySelector('.metric.status');
  statusCard.dataset.tone = st.pumpOn ? 'water' : good ? 'ok' : 'warn';
  swapText(statusCard.querySelector('.status-text'), statusText);
  swapText(statusCard.querySelector('.status-sub'),
    st.pumpOn ? 'The pump is running'
      : mL === 'low' ? (tankOk ? 'Watering will start by itself' : 'Refill the water tank')
      : tL !== 'ok' ? `Best between ${Math.round(r.tLow)}–${Math.round(r.tHigh)}°C`
      : hL !== 'ok' ? `Best between ${Math.round(r.hLow)}–${Math.round(r.hHigh)}% humidity`
      : 'Everything looks good');

  // ---- water tank ----
  const mon = document.querySelector('.monitor');
  mon.dataset.tank = tankOk ? 'ok' : 'low';
  mon.classList.toggle('pumping', !!st.pumpOn);
  swapText(mon.querySelector('.big'), tankOk ? 'Water OK' : 'Refill');
  mon.querySelector('.bar i').style.width = tankOk ? '100%' : '12%';
  const stats = mon.querySelectorAll('.stats > div b');
  swapText(stats[0], tankOk ? 'Above sensor' : 'Below sensor');
  swapText(stats[1], st.pumpOn ? 'Watering' : 'Idle');

  const tiles = mon.querySelectorAll('.tiles .tile');
  const bat = st.solar && st.solar.battery != null ? Number(st.solar.battery) : NaN;
  tweenNumber(tiles[0].querySelector('b'), bat, x => `${Math.round(x)}%`);
  swapText(tiles[1].querySelector('em'), tankOk ? 'Normal' : 'Low - refill', tankOk ? 'ok' : 'warn');
  swapText(tiles[2].querySelector('em'), statusText, good ? 'ok' : 'warn');

  renderFreshness(st);
}

function renderFreshness(st) {
  const at = new Date((st.updatedAt || 0) * 1000);
  const stats = document.querySelectorAll('.monitor .stats > div b');
  const html = `${esc(fmtDate(at))}<em>${esc(fmtTime(at))}</em>`;
  if (stats[2] && stats[2].innerHTML !== html) stats[2].innerHTML = html;

  const ageS = Date.now() / 1000 - (st.updatedAt || 0);
  const live = ageS < 120;
  const pill = document.getElementById('live-pill');
  pill.dataset.live = live ? '1' : '0';
  swapText(pill.querySelector('span'), live ? 'Live' : `Offline · last seen ${fmtTime(at)}`);
  const tag = document.querySelector('.topbar .search span');
  if (tag) tag.textContent = `${fmtDate(new Date())} · ${live ? '● Live' : 'Offline'}`;
}

function showError(err) {
  console.warn(err);
  const pill = document.getElementById('live-pill');
  pill.dataset.live = '0';
  swapText(pill.querySelector('span'), 'Cannot read data - link this browser again');
}

function noData() {
  const pill = document.getElementById('live-pill');
  pill.dataset.live = '0';
  swapText(pill.querySelector('span'), 'Waiting for the first reading');
  document.querySelectorAll('.metric[data-key]').forEach(card => {
    card.querySelector('.value').textContent = '—';
    swapText(card.querySelector('.tag'), 'No data yet', 'ok');
  });
  swapText(document.querySelector('.metric.status .status-text'), 'Waiting for the device');
}

// ---------------------------------------------------------------------------
// Chart: built once, then morphed. Each line is resampled to the same number
// of points, so the old and new shapes can be blended frame by frame.
// ---------------------------------------------------------------------------

const chart = (() => {
  const svg = document.querySelector('.chart svg');
  const NS = 'http://www.w3.org/2000/svg';
  const L = 64, R = 892, T = 24, B = 262;      // plot box
  const N = 96;                                 // samples per line
  const SERIES = [
    { key: 'moisture', color: 'var(--s-moisture)', fmt: v => `${Math.round(v)}%` },
    { key: 'temperature', color: 'var(--s-temperature)', fmt: v => `${v.toFixed(1)}°` },
    { key: 'humidity', color: 'var(--s-humidity)', fmt: v => `${Math.round(v)}%` },
  ];
  const Y = v => B - (Math.max(0, Math.min(100, v)) / 100) * (B - T);
  const el = (tag, attrs, parent = svg) => {
    const e = document.createElementNS(NS, tag);
    Object.entries(attrs).forEach(([k, v]) => e.setAttribute(k, v));
    parent.appendChild(e);
    return e;
  };

  // Static parts
  const grid = el('g', { class: 'grid' });
  [0, 25, 50, 75, 100].forEach(v => {
    el('line', { x1: L, x2: R, y1: Y(v), y2: Y(v) }, grid);
    el('text', { x: L - 10, y: Y(v) + 4, 'text-anchor': 'end' }, grid).textContent = v;
  });
  const xl = el('g', { class: 'xlabels' });
  const xLabels = Array.from({ length: 7 }, () => el('text', { y: B + 26, 'text-anchor': 'middle' }, xl));

  const lines = {};
  SERIES.forEach(s => {
    const g = el('g', { class: 'series', 'data-series': s.key, style: `--c:${s.color}` });
    lines[s.key] = {
      area: el('path', { class: 'area' }, g),
      path: el('path', { class: 'line' }, g),
      dot: el('circle', { class: 'dot', r: 4.5 }, g),
      halo: el('circle', { class: 'halo', r: 4.5 }, g),
      label: el('text', { class: 'end' }, g),
      cur: null,         // [{x,y,v}] currently drawn
      fmt: s.fmt,
    };
  });
  const empty = el('text', { class: 'empty', x: (L + R) / 2, y: (T + B) / 2, 'text-anchor': 'middle' });

  // Hover read-out
  const hover = el('g', { class: 'hover', style: 'display:none' });
  const hLine = el('line', { y1: T, y2: B }, hover);
  const hDots = SERIES.map(s => el('circle', { r: 4, style: `fill:${s.color}` }, hover));
  const tip = document.createElement('div');
  tip.className = 'chart-tip';
  svg.parentElement.appendChild(tip);

  let anim = 0;
  let span = [0, 1];

  function sample(rows, key, t0, t1) {
    if (rows.length < 1) return null;
    const out = [];
    let j = 0;
    for (let i = 0; i < N; i++) {
      const t = rows.length === 1 ? rows[0].t : t0 + ((t1 - t0) * i) / (N - 1);
      while (j < rows.length - 2 && rows[j + 1].t < t) j++;
      const a = rows[j], b = rows[Math.min(j + 1, rows.length - 1)];
      const va = Number(a[key] ?? 0), vb = Number(b[key] ?? 0);
      const k = b.t === a.t ? 0 : Math.max(0, Math.min(1, (t - a.t) / (b.t - a.t)));
      out.push({ t, v: va + (vb - va) * k });
    }
    return out;
  }

  function pathFor(pts) {
    if (!pts) return '';
    return pts.map((p, i) => `${i ? 'L' : 'M'}${p.x.toFixed(1)},${p.y.toFixed(1)}`).join('');
  }

  function draw(key, pts) {
    const ln = lines[key];
    ln.cur = pts;
    if (!pts) {
      ['path', 'area'].forEach(k => ln[k].setAttribute('d', ''));
      ln.dot.setAttribute('r', 0); ln.halo.setAttribute('r', 0);
      ln.label.textContent = '';
      return;
    }
    const d = pathFor(pts);
    ln.path.setAttribute('d', d);
    ln.area.setAttribute('d', `${d}L${pts[pts.length - 1].x.toFixed(1)},${B}L${pts[0].x.toFixed(1)},${B}Z`);
    const last = pts[pts.length - 1];
    [ln.dot, ln.halo].forEach(c => { c.setAttribute('cx', last.x); c.setAttribute('cy', last.y); c.setAttribute('r', 4.5); });
    ln.label.setAttribute('x', last.x + 10);
    ln.label.setAttribute('y', last.y + 4);
    ln.label.textContent = ln.fmt(last.v);
  }

  function update(rows, st) {
    const end = Date.now() / 1000;
    const startT = end - 24 * 3600;
    const X = t => L + ((t - startT) / (end - startT)) * (R - L);
    span = [startT, end];

    let pts = rows.filter(r => r.t >= startT).sort((a, b) => a.t - b.t)
      .map(r => ({ t: r.t, moisture: r.moisture, temperature: r.temperature, humidity: r.humidity }));
    // The live reading extends the line to "now" between 15-minute saves.
    if (st && st.updatedAt && st.sensors && st.updatedAt >= startT
        && (!pts.length || st.updatedAt > pts[pts.length - 1].t)) {
      pts.push({ t: st.updatedAt, ...st.sensors });
    }

    xLabels.forEach((tx, i) => {
      const t = startT + i * 4 * 3600;
      tx.setAttribute('x', X(t));
      tx.textContent = new Date(t * 1000).toLocaleTimeString('en-US', { hour: 'numeric' });
    });
    empty.textContent = pts.length ? '' : 'No readings in the last 24 hours yet - the board saves one every 15 minutes.';

    const t0 = pts.length ? pts[0].t : 0, t1 = pts.length ? pts[pts.length - 1].t : 0;
    const target = {};
    SERIES.forEach(s => {
      const sm = sample(pts, s.key, t0, t1);
      target[s.key] = sm && sm.map(p => ({ x: X(p.t), y: Y(p.v), v: p.v, t: p.t }));
    });

    // Morph from what is drawn now to the new shape.
    cancelAnimationFrame(anim);
    const from = {};
    SERIES.forEach(s => { from[s.key] = lines[s.key].cur; });
    const reduce = matchMedia('(prefers-reduced-motion: reduce)').matches;
    const tStart = performance.now(), ms = 900;
    const frame = now => {
      const k = reduce ? 1 : Math.min(1, (now - tStart) / ms);
      const e = 1 - Math.pow(1 - k, 3);
      SERIES.forEach(s => {
        const a = from[s.key], b = target[s.key];
        if (!b) return draw(s.key, null);
        if (!a) {
          // First time: rise up from the baseline.
          return draw(s.key, b.map(p => ({ ...p, y: B + (p.y - B) * e, v: p.v })));
        }
        draw(s.key, b.map((p, i) => ({
          x: a[i].x + (p.x - a[i].x) * e,
          y: a[i].y + (p.y - a[i].y) * e,
          v: a[i].v + (p.v - a[i].v) * e,
          t: p.t,
        })));
      });
      if (k < 1) anim = requestAnimationFrame(frame);
      else SERIES.forEach(s => { lines[s.key].cur = target[s.key]; });
    };
    anim = requestAnimationFrame(frame);
  }

  // Hover / touch read-out
  function onMove(ev) {
    const rect = svg.getBoundingClientRect();
    const x = ((ev.clientX - rect.left) / rect.width) * 960;
    const ref0 = SERIES.map(s => lines[s.key].cur).find(Boolean);
    if (!ref0 || x < L - 10 || x > R + 10) { hover.style.display = 'none'; tip.style.opacity = 0; return; }
    let i = 0, best = Infinity;
    ref0.forEach((p, j) => { const d = Math.abs(p.x - x); if (d < best) { best = d; i = j; } });
    const px = ref0[i].x;
    hover.style.display = '';
    hLine.setAttribute('x1', px); hLine.setAttribute('x2', px);
    const parts = [];
    SERIES.forEach((s, k) => {
      const ln = lines[s.key];
      const visible = !svg.querySelector(`.series[data-series="${s.key}"]`).classList.contains('off');
      if (!ln.cur || !visible) { hDots[k].style.display = 'none'; return; }
      hDots[k].style.display = '';
      hDots[k].setAttribute('cx', ln.cur[i].x); hDots[k].setAttribute('cy', ln.cur[i].y);
      parts.push(`<span><i style="background:${s.color}"></i>${s.key[0].toUpperCase() + s.key.slice(1)} <b>${ln.fmt(ln.cur[i].v)}</b></span>`);
    });
    const t = ref0[i].t || span[0];
    tip.innerHTML = `<small>${fmtTime(new Date(t * 1000))}</small>${parts.join('')}`;
    const left = (px / 960) * rect.width;
    tip.style.left = `${Math.min(rect.width - 170, Math.max(0, left + 14))}px`;
    tip.style.opacity = 1;
  }
  svg.addEventListener('pointermove', onMove);
  svg.addEventListener('pointerleave', () => { hover.style.display = 'none'; tip.style.opacity = 0; });

  // Legend toggles a line on and off (fades, does not redraw).
  document.querySelectorAll('.legend .lg').forEach(btn => btn.addEventListener('click', () => {
    const on = btn.getAttribute('aria-pressed') !== 'true';
    btn.setAttribute('aria-pressed', String(on));
    svg.querySelector(`.series[data-series="${btn.dataset.series}"]`).classList.toggle('off', !on);
  }));

  return { update };
})();

// Start last, once every helper above is defined.
// Coming from another dashboard page: paint the remembered plant and reading
// straight away, before Firebase has even reconnected.
let profileHooked = false;
const cached = cachedState();
if (cached) {
  profileHooked = true;
  onProfile(renderProfile);
  lastState = cached;
  renderState(cached);
}
const session = await requireLink();
if (session) start(session);
