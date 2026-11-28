// Shared pieces for the Soil, Water and Climate pages: live data, the
// numbers worked out from the last 7 days of history, and small SVG charts.

import {
  ref, onValue, query, limitToLast,
} from 'https://www.gstatic.com/firebasejs/10.12.2/firebase-database.js';
import { db, cachedState } from './pg-firebase.js';

/** Calls onState(state) live and onHistory(rows of the last 7 days, oldest first). */
export function liveData(deviceId, { onState, onHistory }) {
  const early = cachedState();
  if (early && onState) onState(early);
  if (onState) onValue(ref(db, `devices/${deviceId}/state`), s => onState(s.val()), e => console.warn(e));
  if (onHistory) {
    onValue(query(ref(db, `devices/${deviceId}/history`), limitToLast(700)), snap => {
      const rows = [];
      snap.forEach(c => { const v = c.val(); if (v && v.t) rows.push(v); });
      const since = Date.now() / 1000 - 7 * 86400;
      onHistory(rows.filter(r => r.t >= since).sort((a, b) => a.t - b.t));
    }, e => console.warn(e));
  }
}

export const num = (v, d = 0) => (v === null || v === undefined || v === '' || !Number.isFinite(Number(v)) ? d : Number(v));

/** min / max / average of a list of numbers (nulls when empty). */
export function stats(values) {
  const v = values.filter(Number.isFinite);
  if (!v.length) return { min: null, max: null, avg: null, n: 0 };
  return { min: Math.min(...v), max: Math.max(...v), avg: v.reduce((a, b) => a + b, 0) / v.length, n: v.length };
}

/** Share (0-1) of readings inside [lo, hi]. */
export function inRange(values, lo, hi) {
  const v = values.filter(Number.isFinite);
  return v.length ? v.filter(x => x >= lo && x <= hi).length / v.length : null;
}

/** Waterings found in the history: soil moisture jumping up by 8 points or more. */
export function waterings(rows) {
  const out = [];
  for (let i = 1; i < rows.length; i++) {
    const a = num(rows[i - 1].moisture, NaN), b = num(rows[i].moisture, NaN);
    if (b - a >= 8 && rows[i].t - rows[i - 1].t < 3 * 3600) out.push({ t: rows[i].t, from: a, to: b });
  }
  return out;
}

/** The last 7 calendar days, each with the rows that fall in it. */
export function byDay(rows) {
  const days = [];
  for (let i = 6; i >= 0; i--) {
    const d = new Date(); d.setHours(0, 0, 0, 0); d.setDate(d.getDate() - i);
    days.push({ start: d.getTime() / 1000, label: d.toLocaleDateString('en-US', { weekday: 'short' }), rows: [] });
  }
  rows.forEach(r => {
    for (let i = days.length - 1; i >= 0; i--) if (r.t >= days[i].start) { days[i].rows.push(r); break; }
  });
  return days;
}

export const fmtHours = s => {
  const h = s / 3600;
  return h < 1 ? `${Math.round(h * 60)} min` : `${h.toFixed(h < 10 ? 1 : 0)} h`;
};

/**
 * Line chart. series: [{ key, color, fmt, rows: [{t, v}] , band: [lo, hi] }]
 * All values share one y scale [yMin, yMax]. Re-drawn on each call; lines
 * draw themselves in the first time.
 */
export function lineChart(svg, series, { yMin = 0, yMax = 100, hours = 24, unit = '' } = {}) {
  const W = 900, H = 260, L = 46, R = 862, T = 14, B = 226;
  const end = Date.now() / 1000, start = end - hours * 3600;
  const X = t => L + ((t - start) / (end - start)) * (R - L);
  const Y = v => B - ((Math.max(yMin, Math.min(yMax, v)) - yMin) / (yMax - yMin)) * (B - T);
  const ticks = 4;
  let g = '';
  for (let i = 0; i <= ticks; i++) {
    const v = yMin + ((yMax - yMin) * i) / ticks;
    g += `<line class="gl" x1="${L}" x2="${R}" y1="${Y(v)}" y2="${Y(v)}"/><text class="ax" x="${L - 8}" y="${Y(v) + 4}" text-anchor="end">${Math.round(v)}${unit}</text>`;
  }
  const steps = hours <= 24 ? 6 : 7;
  for (let i = 0; i <= steps; i++) {
    const t = start + ((end - start) * i) / steps;
    const d = new Date(t * 1000);
    const lab = hours <= 24 ? d.toLocaleTimeString('en-US', { hour: 'numeric' }) : d.toLocaleDateString('en-US', { weekday: 'short' });
    g += `<text class="ax" x="${X(t)}" y="${B + 22}" text-anchor="middle">${lab}</text>`;
  }
  let bands = '', lines = '';
  series.forEach(s => {
    if (s.band) bands += `<rect class="band" style="--c:${s.color}" x="${L}" y="${Y(s.band[1])}" width="${R - L}" height="${Math.max(0, Y(s.band[0]) - Y(s.band[1]))}"/>`;
    const pts = s.rows.filter(r => r.t >= start && Number.isFinite(r.v));
    if (!pts.length) return;
    const d = pts.map((p, i) => `${i ? 'L' : 'M'}${X(p.t).toFixed(1)},${Y(p.v).toFixed(1)}`).join('');
    const last = pts[pts.length - 1];
    lines += `<path class="area" style="--c:${s.color}" d="${d}L${X(last.t).toFixed(1)},${B}L${X(pts[0].t).toFixed(1)},${B}Z"/>`
      + `<path class="ln" pathLength="1" style="--c:${s.color}" d="${d}"/>`
      + `<circle class="dot" style="--c:${s.color}" cx="${X(last.t)}" cy="${Y(last.v)}" r="4.5"/>`
      + `<text class="end" style="--c:${s.color}" x="${Math.min(X(last.t) + 8, W - 30)}" y="${Y(last.v) + 4}">${s.fmt(last.v)}</text>`;
  });
  const empty = series.every(s => !s.rows.some(r => r.t >= start))
    ? `<text class="ax" x="${(L + R) / 2}" y="${(T + B) / 2}" text-anchor="middle">No readings in this period yet</text>` : '';
  svg.setAttribute('viewBox', `0 0 ${W} ${H}`);
  const first = !svg.dataset.drawn;
  svg.innerHTML = g + bands + lines + empty;
  svg.classList.toggle('draw', first);
  svg.dataset.drawn = '1';
}

/** Bar chart: bars [{ label, v, sub, tone }] scaled to max. */
export function barChart(svg, bars, { max = 100, fmt = v => `${Math.round(v)}` } = {}) {
  const W = 900, H = 230, L = 20, R = 880, B = 182;
  const slot = (R - L) / bars.length;
  const bw = Math.min(64, slot * .55);
  svg.setAttribute('viewBox', `0 0 ${W} ${H}`);
  svg.innerHTML = `<line class="axis" x1="${L}" x2="${R}" y1="${B}" y2="${B}"/>` + bars.map((b, i) => {
    const x = L + slot * i + slot / 2;
    const h = b.v == null ? 0 : Math.max(3, (Math.min(b.v, max) / max) * 150);
    return (b.v == null ? `<text class="ax" x="${x}" y="${B - 8}" text-anchor="middle">–</text>`
      : `<rect class="bc-bar ${b.tone || 'ok'}" style="--d:${i * 60}ms" x="${x - bw / 2}" y="${B - h}" width="${bw}" height="${h}" rx="8"/>`
        + `<text class="val" x="${x}" y="${B - h - 8}" text-anchor="middle">${fmt(b.v)}</text>`)
      + `<text class="ax" x="${x}" y="${B + 20}" text-anchor="middle">${b.label}</text>`
      + (b.sub ? `<text class="ax small" x="${x}" y="${B + 38}" text-anchor="middle">${b.sub}</text>` : '');
  }).join('');
}

/** Sets a ring gauge (.ring-g with --v 0-100) and its label. */
export function setRing(el, pct, tone) {
  if (!el) return;
  el.style.setProperty('--v', Math.max(0, Math.min(100, pct)).toFixed(1));
  el.dataset.tone = tone;
}
