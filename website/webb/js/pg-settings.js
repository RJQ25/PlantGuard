// Settings: the shared parts (sign-in check, profile, log out) plus the
// plant's ranges from devices/<id>/profile, live.
import { requireLink, onProfile, swapText, daysAgo, fmtShort } from './pg-firebase.js';

if (await requireLink()) {
  onProfile(({ plant = {} }) => {
    const r = (lo, hi, unit) => (lo != null && hi != null ? `${Math.round(lo)}–${Math.round(hi)}${unit}` : '—');
    swapText(document.getElementById('set-plant'), plant.name || 'My Plant');
    swapText(document.getElementById('set-m'), r(plant.moistureLow, plant.moistureHigh, '%'));
    swapText(document.getElementById('set-t'), r(plant.tempLow, plant.tempHigh, '°C'));
    swapText(document.getElementById('set-h'), r(plant.humidityLow, plant.humidityHigh, '%'));
    swapText(document.getElementById('set-planted'), plant.plantedOn ? daysAgo(plant.plantedOn) : '—');
    swapText(document.getElementById('set-last'),
      plant.lastWatered ? `${daysAgo(plant.lastWatered)} · ${fmtShort(new Date(plant.lastWatered))}` : '—');
  });
}
