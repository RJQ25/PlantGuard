// Water & Pump page: tank, pump, battery and the waterings found in the history.
import { requireLink, onProfile, tweenNumber, swapText, daysAgo, fmtShort, fmtTime, esc } from './pg-firebase.js';
import { liveData, num, waterings, byDay, barChart } from './pg-monitor.js';

const session = await requireLink();
if (session) {
  let plant = {}, rows = [], st = null;
  const $ = id => document.getElementById(id);

  function paintNow() {
    if (!st) return;
    const ok = num((st.water || {}).litres, 0) > 5;
    $('tank').dataset.tank = ok ? 'ok' : 'low';
    $('tank').classList.toggle('pumping', !!st.pumpOn);
    swapText($('tank-txt'), ok ? 'Water OK' : 'Refill needed');
    swapText($('tank-note'), ok ? 'Water is above the level sensor, so automatic watering can run.' : 'Water is below the level sensor. The pump will not run until you refill it.');
    swapText($('range-chip'), ok ? 'Tank OK' : 'Tank low', ok ? 'ok' : 'warn');
    const pump = $('pump');
    pump.dataset.on = st.pumpOn ? '1' : '0';
    swapText(pump.querySelector('span:last-child'), st.pumpOn ? 'Pump running' : 'Pump idle');
    const bat = st.solar && st.solar.battery != null ? num(st.solar.battery, NaN) : NaN;
    tweenNumber($('k-bat'), bat, x => `${Math.round(x)}%`);
    swapText($('k-bat-sub'), Number.isFinite(bat) ? (bat < 25 ? 'Low: charge soon' : 'Backup battery') : 'Not reported');
  }

  function paintHistory() {
    const w = waterings(rows);
    tweenNumber($('k-count'), w.length, x => `${Math.round(x)}`);
    swapText($('k-count-sub'), 'last 7 days');
    const last = plant.lastWatered || (w.length ? w[w.length - 1].t * 1000 : null);
    swapText($('k-last'), last ? daysAgo(last) : '—');
    swapText($('k-last-sub'), last ? fmtShort(new Date(last)) : 'none this week');
    const gain = w.length ? w.reduce((s, x) => s + (x.to - x.from), 0) / w.length : NaN;
    tweenNumber($('k-gain'), Number.isFinite(gain) ? Math.round(gain) : NaN, x => `+${Math.round(x)}%`);
    swapText($('k-gain-sub'), 'soil moisture per watering');
    const days = byDay(rows);
    const counts = days.map(d => w.filter(x => x.t >= d.start && x.t < d.start + 86400).length);
    barChart($('bars'), days.map((d, i) => ({ label: d.label, v: d.rows.length ? counts[i] : null, tone: 'water' })), { max: Math.max(3, ...counts), fmt: v => `${v}` });
    const html = w.slice(-8).reverse().map(x => `<li><span class="tl-dot"></span><div><b>${esc(daysAgo(x.t * 1000))}, ${esc(fmtTime(new Date(x.t * 1000)))}</b><small>Soil ${Math.round(x.from)}% → ${Math.round(x.to)}%</small></div></li>`).join('');
    $('timeline').innerHTML = html || '<li class="tl-empty">No waterings detected this week yet.</li>';
  }

  onProfile(pr => { plant = pr.plant || {}; paintHistory(); });
  liveData(session.link.deviceId, {
    onState: s => { st = s; paintNow(); },
    onHistory: r => { rows = r; paintHistory(); },
  });
}
