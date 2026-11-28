// Soil page: live moisture, 7-day statistics and charts.
import { requireLink, onProfile, tweenNumber, swapText, daysAgo, fmtShort } from './pg-firebase.js';
import { liveData, num, stats, inRange, waterings, byDay, lineChart, barChart, setRing } from './pg-monitor.js';

const session = await requireLink();
if (session) {
  let plant = {}, rows = [], st = null, hours = 24;
  const lo = () => num(plant.moistureLow, 30), hi = () => num(plant.moistureHigh, 70);
  const $ = id => document.getElementById(id);

  function paintNow() {
    if (!st) return;
    const m = num((st.sensors || {}).moisture, NaN);
    if (!Number.isFinite(m)) return;
    tweenNumber($('now'), Math.round(m), x => `${Math.round(x)}%`);
    const tone = m < lo() ? 'warn' : m > hi() ? 'high' : 'ok';
    setRing($('ring'), m, tone);
    swapText($('now-label'), { warn: 'Too dry', high: 'Very wet', ok: 'Just right' }[tone]);
    swapText($('now-note'), st.pumpOn ? 'The pump is watering right now.'
      : tone === 'warn' ? 'Below the ideal range. Watering will start by itself.'
      : tone === 'high' ? 'Above the ideal range. Let it dry out a little.'
      : 'Inside the ideal range for your plant.');
  }

  function paintHistory() {
    const day = rows.filter(r => r.t >= Date.now() / 1000 - 86400).map(r => num(r.moisture, NaN));
    const week = rows.map(r => num(r.moisture, NaN));
    const s1 = stats(day), s7 = stats(week), share = inRange(week, lo(), hi());
    tweenNumber($('k-avg'), s1.avg == null ? NaN : Math.round(s1.avg), x => `${Math.round(x)}%`);
    tweenNumber($('k-min'), s7.min == null ? NaN : Math.round(s7.min), x => `${Math.round(x)}%`);
    tweenNumber($('k-max'), s7.max == null ? NaN : Math.round(s7.max), x => `${Math.round(x)}%`);
    tweenNumber($('k-in'), share == null ? NaN : Math.round(share * 100), x => `${Math.round(x)}%`);
    swapText($('k-avg-sub'), `${s1.n} readings today`);
    swapText($('k-in-sub'), `ideal ${Math.round(lo())}–${Math.round(hi())}%`);
    lineChart($('chart-m'), [{ key: 'm', color: '#4a95ec', fmt: v => `${Math.round(v)}%`, band: [lo(), hi()], rows: rows.map(r => ({ t: r.t, v: num(r.moisture, NaN) })).concat(st && st.updatedAt ? [{ t: st.updatedAt, v: num((st.sensors || {}).moisture, NaN) }] : []) }], { hours, unit: '%' });
    barChart($('bars'), byDay(rows).map(d => {
      const a = stats(d.rows.map(r => num(r.moisture, NaN))).avg;
      return { label: d.label, v: a, sub: d.rows.length ? `${d.rows.length} readings` : 'no data', tone: a != null && a < lo() ? 'bad' : 'ok' };
    }), { fmt: v => `${Math.round(v)}%` });
    swapText($('r-dry'), `${week.filter(v => v < lo()).length} of ${week.length}`);
    const w = waterings(rows);
    const last = plant.lastWatered || (w.length ? w[w.length - 1].t * 1000 : null);
    swapText($('r-last'), last ? `${daysAgo(last)} · ${fmtShort(new Date(last))}` : '—');
  }

  onProfile(pr => {
    plant = pr.plant || {};
    document.querySelectorAll('.pname').forEach(e => { e.textContent = plant.name || 'your plant'; });
    swapText($('range-chip'), `Ideal ${Math.round(lo())}–${Math.round(hi())}%`);
    paintNow(); paintHistory();
  });
  liveData(session.link.deviceId, {
    onState: s => { st = s; paintNow(); paintHistory(); },
    onHistory: r => { rows = r; paintHistory(); },
  });
  document.querySelectorAll('.seg button').forEach(b => b.addEventListener('click', () => {
    b.parentElement.querySelectorAll('button').forEach(x => x.classList.toggle('on', x === b));
    hours = Number(b.dataset.h); $('chart-m').dataset.drawn = ''; paintHistory();
  }));
}
