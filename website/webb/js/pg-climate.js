// Climate page: temperature and humidity against the plant's ranges.
import { requireLink, onProfile, tweenNumber, swapText } from './pg-firebase.js';
import { liveData, num, stats, lineChart, setRing } from './pg-monitor.js';

const session = await requireLink();
if (session) {
  let plant = {}, rows = [], st = null;
  const hours = { t: 24, h: 24 };
  const $ = id => document.getElementById(id);
  const r = () => ({ tl: num(plant.tempLow, 18), th: num(plant.tempHigh, 30), hl: num(plant.humidityLow, 40), hh: num(plant.humidityHigh, 80) });

  function paintNow() {
    if (!st) return;
    const s = st.sensors || {}, R = r();
    const t = num(s.temperature, NaN), h = num(s.humidity, NaN);
    tweenNumber($('now-t'), Math.round(t * 10) / 10, x => `${x.toFixed(1)}°`);
    tweenNumber($('now-h'), Math.round(h), x => `${Math.round(x)}%`);
    const tt = t < R.tl ? 'warn' : t > R.th ? 'high' : 'ok', ht = h < R.hl ? 'warn' : h > R.hh ? 'high' : 'ok';
    setRing($('ring-t'), (t / 50) * 100, tt); setRing($('ring-h'), h, ht);
    swapText($('lab-t'), { warn: 'Too cold', high: 'Too hot', ok: 'Comfortable' }[tt]);
    swapText($('lab-h'), { warn: 'Too dry', high: 'Very humid', ok: 'Comfortable' }[ht]);
    swapText($('note-t'), tt === 'high' ? 'Move it out of direct sun or away from heat.' : tt === 'warn' ? 'Keep it away from cold drafts and A/C.' : 'Temperature suits your plant.');
    swapText($('note-h'), ht === 'warn' ? 'Mist the leaves or group plants together.' : ht === 'high' ? 'Give it more airflow to avoid mould.' : 'Humidity suits your plant.');
    const bad = tt !== 'ok' || ht !== 'ok';
    swapText($('range-chip'), bad ? 'Check conditions' : 'Comfortable', bad ? 'warn' : 'ok');
  }

  function paintHistory() {
    const R = r(), now = Date.now() / 1000;
    const day = rows.filter(x => x.t >= now - 86400);
    const st1 = stats(day.map(x => num(x.temperature, NaN))), sh1 = stats(day.map(x => num(x.humidity, NaN)));
    tweenNumber($('k-tmin'), st1.min == null ? NaN : st1.min, x => `${x.toFixed(1)}°C`);
    tweenNumber($('k-tmax'), st1.max == null ? NaN : st1.max, x => `${x.toFixed(1)}°C`);
    tweenNumber($('k-hav'), sh1.avg == null ? NaN : Math.round(sh1.avg), x => `${Math.round(x)}%`);
    const both = rows.filter(x => Number.isFinite(num(x.temperature, NaN)));
    const ok = both.filter(x => num(x.temperature) >= R.tl && num(x.temperature) <= R.th && num(x.humidity) >= R.hl && num(x.humidity) <= R.hh).length;
    tweenNumber($('k-comfort'), both.length ? Math.round((ok / both.length) * 100) : NaN, x => `${Math.round(x)}%`);
    swapText($('k-comfort-sub'), 'temperature and humidity both in range');
    swapText($('k-tmin-sub'), `ideal from ${Math.round(R.tl)}°C`);
    swapText($('k-tmax-sub'), `ideal up to ${Math.round(R.th)}°C`);
    swapText($('k-hav-sub'), `ideal ${Math.round(R.hl)}–${Math.round(R.hh)}%`);
    const live = st && st.updatedAt ? [{ t: st.updatedAt, s: st.sensors || {} }] : [];
    const T = rows.map(x => ({ t: x.t, v: num(x.temperature, NaN) })).concat(live.map(x => ({ t: x.t, v: num(x.s.temperature, NaN) })));
    const H = rows.map(x => ({ t: x.t, v: num(x.humidity, NaN) })).concat(live.map(x => ({ t: x.t, v: num(x.s.humidity, NaN) })));
    lineChart($('chart-t'), [{ color: '#2bb486', fmt: v => `${v.toFixed(1)}°`, band: [R.tl, R.th], rows: T }], { hours: hours.t, yMin: 0, yMax: 50, unit: '°' });
    lineChart($('chart-h'), [{ color: '#e0703f', fmt: v => `${Math.round(v)}%`, band: [R.hl, R.hh], rows: H }], { hours: hours.h, unit: '%' });
  }

  onProfile(pr => {
    plant = pr.plant || {};
    document.querySelectorAll('.pname').forEach(e => { e.textContent = plant.name || 'your plant'; });
    const R = r();
    swapText($('ideal-t'), `${Math.round(R.tl)}–${Math.round(R.th)}°C`);
    swapText($('ideal-h'), `${Math.round(R.hl)}–${Math.round(R.hh)}%`);
    paintNow(); paintHistory();
  });
  liveData(session.link.deviceId, {
    onState: s => { st = s; paintNow(); paintHistory(); },
    onHistory: x => { rows = x; paintHistory(); },
  });
  document.querySelectorAll('.seg').forEach(seg => seg.querySelectorAll('button').forEach(b => b.addEventListener('click', () => {
    seg.querySelectorAll('button').forEach(x => x.classList.toggle('on', x === b));
    hours[seg.dataset.chart] = Number(b.dataset.h);
    $(`chart-${seg.dataset.chart}`).dataset.drawn = '';
    paintHistory();
  })));
}
