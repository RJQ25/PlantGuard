// History: the readings the board saves every 15 minutes (devices/<id>/history).

import {
  ref, onValue, query, limitToLast,
} from 'https://www.gstatic.com/firebasejs/10.12.2/firebase-database.js';
import { db, requireLink, onProfile, esc, fmtTime, tweenNumber } from './pg-firebase.js';

const session = await requireLink();
if (session) start(session);

function start({ link }) {
  let low = (link.plant && link.plant.moistureLow) ?? 30;
  let rowsNow = [];
  onProfile(pr => {
    const l = Number(pr.plant && pr.plant.moistureLow);
    if (Number.isFinite(l) && l !== low) { low = l; setNote(); render(rowsNow, low); }
  });
  const setNote = () => {
    const note = document.querySelector('.note-box.wide');
    if (note) note.innerHTML = `<i>i</i>"Dry" means the soil moisture was below ${Math.round(low)}%, the level your plant needs. The pump waters automatically when the soil is dry and the tank has water.`;
  };

  document.querySelector('.hist-head p').textContent =
    'Readings saved by your PlantGuard every 15 minutes (last 7 days).';
  const titles = document.querySelectorAll('.box-title');
  const subs = document.querySelectorAll('.box-sub');
  if (titles[0]) titles[0].textContent = 'Readings History';
  if (subs[0]) subs[0].textContent = 'The most recent readings from your PlantGuard device.';
  setNote();

  onValue(query(ref(db, `devices/${link.deviceId}/history`), limitToLast(700)), snap => {
    const rows = [];
    snap.forEach(c => { const v = c.val(); if (v && v.t) rows.push(v); });
    const since = Date.now() / 1000 - 7 * 86400;
    rowsNow = rows.filter(r => r.t >= since).sort((a, b) => a.t - b.t);
    render(rowsNow, low);
  }, err => {
    console.warn(err);
    document.querySelector('.hist-head p').textContent =
      'Cannot read PlantGuard data - ask the owner to link this browser again.';
  });
}

let lastSig = '';

function render(rows, low) {
  const dry = rows.filter(r => Number(r.moisture) < low).length;
  const avg = rows.length ? rows.reduce((s, r) => s + Number(r.moisture || 0), 0) / rows.length : 0;

  const stats = document.querySelectorAll('.stat-tiles .stat');
  const setStat = (i, label, value, fmt = x => `${Math.round(x)}`) => {
    if (!stats[i]) return;
    stats[i].querySelector('p').textContent = label;
    tweenNumber(stats[i].querySelector('b'), value, fmt);
  };
  setStat(0, 'Total Readings', rows.length);
  setStat(1, 'Normal', rows.length - dry);
  setStat(2, 'Dry', dry);
  setStat(3, 'Avg Moisture', Math.round(avg), x => `${Math.round(x)}%`);

  const sig = `${rows.length}:${rows.length ? rows[rows.length - 1].t : 0}:${low}`;
  if (sig === lastSig) return;
  lastSig = sig;
  renderChart(rows, low);
  renderTable(rows, low);
}

function renderChart(rows, low) {
  const svg = document.querySelector('.chart-box svg');
  if (!svg) return;
  // One bar per day: average soil moisture. Green = above the plant's dry
  // level, red = below it.
  const days = [];
  for (let i = 6; i >= 0; i--) {
    const d = new Date(); d.setHours(0, 0, 0, 0); d.setDate(d.getDate() - i);
    days.push({ start: d.getTime() / 1000, label: d.toLocaleDateString('en-US', { month: 'short', day: 'numeric' }), vals: [] });
  }
  rows.forEach(r => {
    for (let i = days.length - 1; i >= 0; i--) {
      if (r.t >= days[i].start) { days[i].vals.push(Number(r.moisture || 0)); break; }
    }
  });
  const Y = v => 218 - (v / 100) * 190;
  const slot = 844 / 7;
  const grid = [0, 25, 50, 75, 100].map(v =>
    `<text x="46" y="${Y(v) + 4}" font-size="12" text-anchor="end" class="ax">${v}%</text><line class="gl" x1="56" x2="900" y1="${Y(v)}" y2="${Y(v)}"/>`).join('');
  const bars = days.map((d, i) => {
    const x = 56 + slot * i + slot / 2;
    const label = `<text x="${x}" y="240" font-size="12" text-anchor="middle">${d.label}</text>`;
    if (!d.vals.length) return label + `<text x="${x}" y="256" font-size="12" text-anchor="middle" class="ax">no data</text>`;
    const a = d.vals.reduce((s, v) => s + v, 0) / d.vals.length;
    return `<rect x="${x - 30}" y="${Y(a)}" width="60" height="${218 - Y(a)}" rx="6" class="bar-${a < low ? 'dry' : 'ok'}" style="--d:${i * 60}ms"/>`
      + `<text x="${x}" y="${Y(a) - 6}" font-size="12" text-anchor="middle" font-weight="600">${Math.round(a)}%</text>`
      + label + `<text x="${x}" y="256" font-size="12" text-anchor="middle" class="ax">${d.vals.length} readings</text>`;
  }).join('');
  svg.setAttribute('aria-label', 'Average soil moisture per day');
  svg.innerHTML = `
<text x="8" y="16" font-size="15" font-weight="600">Average Soil Moisture per Day</text>
<rect x="716" y="6" width="10" height="10" rx="2" class="bar-ok"/><text x="732" y="15" font-size="12">Normal</text>
<rect x="808" y="6" width="10" height="10" rx="2" class="bar-dry"/><text x="824" y="15" font-size="12">Dry</text>
${grid}${bars}
<line class="axis" x1="56" x2="900" y1="218" y2="218"/><line class="axis" x1="56" x2="56" y1="28" y2="218"/>`;
}

function renderTable(rows, low) {
  const table = document.querySelector('.table');
  if (!table) return;
  const head = '<div class="tr th"><span>Date</span><span>Time</span><span>Moisture</span><span>Temperature</span><span>Humidity</span><span>Status</span><span>Details</span></div>';
  const latest = rows.slice(-40).reverse();
  const body = latest.map(r => {
    const d = new Date(r.t * 1000);
    const m = Number(r.moisture || 0);
    const isDry = m < low;
    return `<div class="tr"><span>${esc(d.toLocaleDateString('en-US', { month: 'short', day: 'numeric', year: 'numeric' }))}</span>`
      + `<span>${esc(fmtTime(d))}</span><span>${Math.round(m)}%</span>`
      + `<span>${Number(r.temperature || 0).toFixed(1)}°C</span><span>${Math.round(Number(r.humidity || 0))}%</span>`
      + `<span><i class="pill2 ${isDry ? 'bad' : 'ok'}">${isDry ? 'Dry' : 'Normal'}</i></span>`
      + `<span>${isDry ? 'Soil was dry - watering needed' : 'Soil moisture was fine'}</span></div>`;
  }).join('');
  table.innerHTML = head + (body || '<div class="tr"><span>No readings yet - the board saves one every 15 minutes.</span></div>');
}
