// Landing page motion, all tied to the scroll position (down and back up):
//   * [data-scroll] sections get --p / --e (see style.css)
//   * nothing is pinned: you scroll freely. Smart Care plays its three
//     moments by itself and the feature cards slide like a carousel, both
//     only while they are on screen.
//   * the tree trunk draws downward just ahead of you and each branch grows
//     out as soon as its step comes into view
//   * [data-reveal] text fades in quickly as it enters
// pg-connect.js handles the Connect / QR part.

const reduce = matchMedia('(prefers-reduced-motion: reduce)').matches;
const clamp = (v, a = 0, b = 1) => Math.max(a, Math.min(b, v));

// ---- Tree branches: drawn once, one per step ----
const NS = 'http://www.w3.org/2000/svg';
const sprite = document.querySelector('svg[aria-hidden="true"]');
sprite.insertAdjacentHTML('afterbegin', `
  <defs>
    <linearGradient id="barkG" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="#9a6e47"/><stop offset=".45" stop-color="#6e4829"/><stop offset="1" stop-color="#3a2414"/>
    </linearGradient>
    <linearGradient id="leafG" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0" stop-color="#b8e27c"/><stop offset=".55" stop-color="#6fae3c"/><stop offset="1" stop-color="#3d7a22"/>
    </linearGradient>
    <linearGradient id="leafG2" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0" stop-color="#9fd16a"/><stop offset="1" stop-color="#2f6519"/>
    </linearGradient>
    <linearGradient id="potG" x1="0" x2="1">
      <stop offset="0" stop-color="#9c4a22"/><stop offset=".4" stop-color="#d0743f"/><stop offset="1" stop-color="#8a3f1c"/>
    </linearGradient>
  </defs>
  <symbol id="leaf" viewBox="0 -12 34 24" overflow="visible">
    <path d="M0 0C5-9 18-12 34 0 18 12 5 9 0 0z"/>
    <path d="M1 0H31M10 0l5-4M17 0l5-4M10 0l5 4M17 0l5 4" fill="none" stroke="rgba(30,60,15,.55)" stroke-width=".9" stroke-linecap="round"/>
  </symbol>`);

// Branch drawn pointing right from the trunk at x=0 (viewBox 200 x 110).
// Left-hand steps flip it in CSS.
const BRANCH = `
  <g class="flip">
    <path fill="url(#barkG)" d="M-6 62C38 62 80 57 120 47C140 42 160 34 188 28C191 30 191 34 188 36C162 43 144 51 126 59C88 75 46 87 -6 90Z"/>
    <path fill="url(#barkG)" d="M94 58C102 44 112 30 127 15C130 15 132 18 130 20C118 33 111 47 106 61Z"/>
    <path fill="url(#barkG)" d="M52 72C58 82 66 90 78 96C79 97 78 99 76 98C64 93 54 85 47 75Z"/>
    <path d="M4 68C40 67 80 61 120 51M20 84C50 80 80 72 110 62" fill="none" stroke="rgba(255,255,255,.14)" stroke-width="1.3"/><path d="M30 76c6-1 10 0 14 2M70 70c5-1 9 0 12 2" fill="none" stroke="rgba(0,0,0,.25)" stroke-width="1.2" stroke-linecap="round"/>
    <g class="leafs">
      <g transform="translate(184 32) rotate(-18)"><use href="#leaf" width="44" height="31" x="0" y="-15.5" fill="url(#leafG)"/></g>
      <g transform="translate(176 34) rotate(28)"><use href="#leaf" width="38" height="27" x="0" y="-13.5" fill="url(#leafG2)"/></g>
      <g transform="translate(166 38) rotate(-62)"><use href="#leaf" width="36" height="25" x="0" y="-12.5" fill="url(#leafG)"/></g>
      <g transform="translate(128 17) rotate(-55)"><use href="#leaf" width="38" height="27" x="0" y="-13.5" fill="url(#leafG)"/></g>
      <g transform="translate(126 19) rotate(5)"><use href="#leaf" width="32" height="22" x="0" y="-11" fill="url(#leafG2)"/></g>
      <g transform="translate(140 46) rotate(48)"><use href="#leaf" width="32" height="22" x="0" y="-11" fill="url(#leafG)"/></g>
      <g transform="translate(77 97) rotate(30)"><use href="#leaf" width="32" height="22" x="0" y="-11" fill="url(#leafG2)"/></g>
      <g transform="translate(80 66) rotate(-40)"><use href="#leaf" width="28" height="20" x="0" y="-10" fill="url(#leafG)"/></g>
    </g>
  </g>`;

// Trunk: an organic, tapering trunk with bark lines and a leafy crown,
// redrawn to the tree's real height (it grows upward with the scroll).
const trunkBox = document.querySelector('.trunk');
function drawTrunk() {
  if (!trunkBox) return;
  const H = Math.round(trunkBox.clientHeight);
  const W = 60, c = 30;
  const wob = y => 3.2 * Math.sin(y / 95) + 1.6 * Math.sin(y / 37);
  const half = y => { const t = y / H; return 7 + t * 9 + (t > .88 ? Math.pow((t - .88) / .12, 2) * 22 : 0); };  // flares into roots at the base
  const L = [], R = [];
  for (let y = 0; y <= H; y += 8) { L.push([c - half(y) + wob(y), y]); R.push([c + half(y) + wob(y), y]); }
  const pts = L.concat(R.reverse()).map(([x, y]) => `${x.toFixed(1)},${y}`).join(' ');
  let bark = '';
  [-.55, -.2, .15, .5].forEach((o, i) => {
    let d = '';
    for (let y = 10 + i * 23; y < H - 10; y += 6) {
      const x = c + o * half(y) + wob(y) + Math.sin(y / (14 + i * 3)) * 1.2;
      d += `${d ? 'L' : 'M'}${x.toFixed(1)} ${y}`;
    }
    bark += `<path d="${d}" fill="none" stroke="rgba(30,15,5,.38)" stroke-width="${1.6 - i * .2}" stroke-dasharray="${18 + i * 7} ${9 + i * 4}"/>`;
  });
  // Small leafy sprouts along the trunk so it looks alive before any branch grows
  let sprouts = '';
  for (let y = 70, k = 0; y < H - 90; y += 95, k++) {
    const side = k % 2 ? 1 : -1;
    const x = c + side * (half(y) - 1) + wob(y);
    sprouts += `<g transform="translate(${x.toFixed(1)} ${y}) rotate(${side > 0 ? -35 : -145})"><g class="sprout"><use href="#leaf" width="22" height="15" x="0" y="-7.5" fill="url(#leafG${k % 2 ? '' : '2'})"/></g></g>`;
  }
  // Roots spreading into the grass
  const roots = [[-1, 26], [-1, 40], [1, 30], [1, 44]].map(([sd, len]) => {
    const y0 = H - 6, x0 = c + sd * 10;
    return `<path d="M${x0} ${y0 - 14} Q${x0 + sd * len * .5} ${y0 - 2} ${x0 + sd * len} ${y0 + 6}" fill="none" stroke="#5b3a21" stroke-width="5" stroke-linecap="round"/>`;
  }).join('');
  const crown = [[-46, -4, -160], [-40, -18, -135], [-28, -30, -115], [-12, -38, -97], [6, -40, -80], [22, -32, -60], [34, -18, -40], [40, -4, -20], [-30, 6, 175], [28, 8, 5], [-14, -16, -110], [10, -20, -70], [-2, -8, -90]]
    .map(([x, y, r], i) => `<g transform="translate(${c + x} ${y}) rotate(${r})"><use href="#leaf" width="44" height="30" x="0" y="-15" fill="url(#leafG${i % 2 ? '' : '2'})"/></g>`).join('');
  trunkBox.innerHTML = `<svg viewBox="0 0 ${W} ${H}" width="${W}" height="${H}">
    <defs><linearGradient id="barkV" x1="0" x2="1"><stop offset="0" stop-color="#2e1c0f"/><stop offset=".3" stop-color="#6e4829"/><stop offset=".55" stop-color="#9a6e47"/><stop offset=".8" stop-color="#5b3a21"/><stop offset="1" stop-color="#2a190d"/></linearGradient></defs>
    ${roots}<polygon points="${pts}" fill="url(#barkV)"/>${bark}${sprouts}
    <g class="crown">${crown}</g></svg>
    <div class="falling"><i></i><i></i><i></i></div>`;
}
drawTrunk();
let rt; addEventListener('resize', () => { clearTimeout(rt); rt = setTimeout(drawTrunk, 150); });

const steps = [...document.querySelectorAll('.steps li')];
steps.forEach((li, i) => {
  const b = document.createElement('div');
  b.className = 'branch';
  b.setAttribute('aria-hidden', 'true');
  b.innerHTML = `<svg viewBox="0 0 200 110" preserveAspectRatio="xMidYMid meet">${BRANCH}</svg><span class="num">${i + 1}</span>`;
  li.prepend(b);
});

// ---- Quick reveal: as soon as it enters, resets when scrolled back above ----
const reveal = new IntersectionObserver(entries => {
  entries.forEach(e => {
    if (e.isIntersecting) e.target.classList.add('in');
    else if (e.boundingClientRect.top > 0) e.target.classList.remove('in');
  });
}, { threshold: 0, rootMargin: '0px 0px -6% 0px' });
document.querySelectorAll('[data-reveal]').forEach(el => reveal.observe(el));

// Runs fn(visible) whenever el comes on or goes off screen.
function onScreen(el, fn) {
  new IntersectionObserver(([e]) => fn(e.isIntersecting), { threshold: 0.35 }).observe(el);
}

// ---- Smart Care: three moments that play by themselves ----
const smart = document.getElementById('smart');
const moments = [...document.querySelectorAll('.moments li')];
const gVal = document.querySelector('.g-val');
const MOMENT_MS = 2600;
let smartOn = false, mIndex = 0, mStart = 0, smartRaf = 0;

function setMoment(i) {
  mIndex = i; mStart = performance.now();
  smart.dataset.m = i;
  smart.dataset.n = 1;
  moments.forEach((li, k) => li.classList.toggle('on', k === i));
}
function smartTick(now) {
  const t = Math.min(1, (now - mStart) / MOMENT_MS);
  // Moisture climbs while the pump runs, then stays healthy.
  const mo = mIndex === 0 ? Math.min(1, t / 0.8) : 1;
  smart.style.setProperty('--mo', mo.toFixed(3));
  if (gVal) gVal.textContent = Math.round(22 + mo * 42);
  if (mIndex === 1) smart.dataset.n = t > 0.45 ? 2 : 1;
  smart.style.setProperty('--prog', ((mIndex + t) / 3).toFixed(4));
  if (t >= 1) setMoment((mIndex + 1) % 3);
  if (smartOn) smartRaf = requestAnimationFrame(smartTick);
}
if (smart) {
  moments.forEach((li, i) => {
    li.tabIndex = 0;
    li.addEventListener('click', () => setMoment(i));
    li.addEventListener('keydown', e => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); setMoment(i); } });
  });
  setMoment(0);
  onScreen(smart, vis => {
    smartOn = vis && !reduce;
    cancelAnimationFrame(smartRaf);
    if (smartOn) { setMoment(0); smartRaf = requestAnimationFrame(smartTick); }
  });
  if (reduce) { smart.style.setProperty('--mo', 1); setMoment(2); }
}

// ---- Feature carousel: an endless loop that keeps sliding ----
// The cards are doubled so the track can slide by exactly one set and start
// over without a jump. It pauses on hover / touch and while off screen.
const fView = document.querySelector('.f-viewport');
const fTrack = document.querySelector('.f-track');
if (fTrack) {
  [...fTrack.children].forEach(c => {
    const copy = c.cloneNode(true);
    copy.setAttribute('aria-hidden', 'true');
    fTrack.appendChild(copy);
  });
  const speed = () => fTrack.style.setProperty('--dur', `${Math.round(fTrack.scrollWidth / 2 / 70)}s`);  // ~70 px a second
  speed(); addEventListener('load', speed); addEventListener('resize', speed);
  fView.addEventListener('pointerdown', () => fTrack.classList.add('paused'));
  addEventListener('pointerup', () => fTrack.classList.remove('paused'));
  onScreen(fView, vis => { fTrack.style.animationPlayState = vis ? '' : 'paused'; });
}

// ---- Android download: only live once the APK has been put on the site ----
const dl = document.getElementById('dl-android');
if (dl) {
  fetch(dl.getAttribute('href'), { method: 'HEAD' }).then(r => {
    if (!r.ok) throw new Error(r.status);
  }).catch(() => {
    dl.classList.add('soon');
    dl.removeAttribute('href');
    dl.querySelector('small').textContent = 'Coming soon for';
  });
}

// ---- Scroll-linked variables ----
const sections = [...document.querySelectorAll('[data-scroll]')];
const tree = document.querySelector('.tree');
const hero = document.getElementById('hero');
const fab = document.getElementById('fab');
const topnav = document.getElementById('topnav');
const lastSection = document.getElementById('mobile');
let ticking = false;

function frame() {
  ticking = false;
  const vh = innerHeight;

  sections.forEach(s => {
    const r = s.getBoundingClientRect();
    if (r.bottom < -vh || r.top > vh * 2) return;
    s.style.setProperty('--p', clamp((vh - r.top) / (vh + r.height)).toFixed(4));
    s.style.setProperty('--e', clamp((vh - r.top) / (vh * 0.6)).toFixed(4));
    // Slower version: reaches 1 only when the section's top is near the top of the screen
    s.style.setProperty('--e2', clamp((vh - r.top) / (vh * 0.9)).toFixed(4));
  });

  if (tree) {
    const r = tree.getBoundingClientRect();
    // The trunk is drawn downward, a little ahead of the branches.
    const g = clamp((vh * 0.95 - r.top) / r.height);
    tree.style.setProperty('--g', reduce ? 1 : g.toFixed(4));
    steps.forEach(li => {
      const lr = li.getBoundingClientRect();
      li.classList.toggle('grown', lr.top < vh * 0.82);
    });
  }

  const pastHero = hero.getBoundingClientRect().bottom < vh * 0.5;
  const atEnd = lastSection.getBoundingClientRect().top < vh * 0.5;
  const linked = document.body.classList.contains('linked');
  fab.classList.toggle('show', pastHero && !atEnd && !linked);
  if (topnav && !topnav.hidden) topnav.classList.add('show');
}

addEventListener('scroll', () => {
  if (!ticking) { ticking = true; requestAnimationFrame(frame); }
}, { passive: true });
addEventListener('resize', frame);
addEventListener('load', frame);
frame();
// ---- Smooth scrolling with a gentle pull to each section ----
// The wheel no longer jumps the page: scrolling glides, and when you stop
// near the start of a section it eases the rest of the way so the whole
// section is in view. You can still scroll anywhere; nothing is locked.
// Touch screens and keyboards keep the browser's own scrolling.
(() => {
  if (reduce) return;
  const secs = () => [...document.querySelectorAll('.sec, .footer')];
  let target = scrollY, current = scrollY, running = false, idle = 0, ours = false;
  const maxY = () => document.documentElement.scrollHeight - innerHeight;

  function loop() {
    const d = target - current;
    current += d * 0.075;                       // lower = softer
    if (Math.abs(d) < 0.4) current = target;
    ours = true; scrollTo(0, current);
    if (current !== target) requestAnimationFrame(loop); else running = false;
  }
  function go() { if (!running) { running = true; requestAnimationFrame(loop); } }

  function settle() {
    // Ease to the nearest section edge when you stop close to one.
    const vh = innerHeight, y = target;
    // The very top and bottom of the page count as resting points too, so the
    // footer can be reached and is not pulled back up to the last section.
    let best = maxY(), bestD = Math.abs(maxY() - y);
    if (y < bestD) { best = 0; bestD = y; }
    secs().forEach(el => {
      const top = el.offsetTop, bottom = top + el.offsetHeight - vh;
      [top, Math.max(top, bottom)].forEach(edge => {
        const dd = Math.abs(edge - y);
        if (dd < bestD) { bestD = dd; best = edge; }
      });
    });
    if (best !== null && bestD < vh * 0.32) { target = Math.max(0, Math.min(maxY(), best)); go(); }
  }

  addEventListener('wheel', e => {
    if (e.ctrlKey || document.body.classList.contains('qr-open')) return;
    e.preventDefault();
    const step = e.deltaMode === 1 ? e.deltaY * 40 : e.deltaMode === 2 ? e.deltaY * innerHeight : e.deltaY;
    if (!running) current = scrollY;
    target = Math.max(0, Math.min(maxY(), target + step * 0.85));
    go();
    clearTimeout(idle);
    idle = setTimeout(settle, 260);
  }, { passive: false });

  // Keep in step with anything else that scrolls the page (keyboard, links, scrollbar).
  addEventListener('scroll', () => {
    if (ours) { ours = false; return; }
    if (!running) { target = current = scrollY; }
  }, { passive: true });

  // In-page links glide too.
  document.addEventListener('click', e => {
    const a = e.target.closest('a[href^="#"]');
    if (!a || a.getAttribute('href').length < 2) return;
    const el = document.querySelector(a.getAttribute('href'));
    if (!el) return;
    e.preventDefault();
    target = Math.min(maxY(), el.offsetTop); current = scrollY; go();
  });
})();
window.pgOnScroll = frame;

// ---- Connect fallback ----
// The QR login lives in a JavaScript module that browsers refuse to load
// when the page is opened straight from a file (file:///...), and Firebase
// also only accepts known web addresses. Instead of a dead button, explain.
document.querySelectorAll('[data-connect]').forEach(b => b.addEventListener('click', () => {
  if (window.pgConnectReady) return;
  const overlay = document.getElementById('qr-overlay');
  const status = document.getElementById('qr-status');
  overlay.hidden = false;
  document.body.classList.add('qr-open');
  document.getElementById('qr-code').innerHTML =
    '<p style="padding:1rem;color:#17361a;font-size:.85rem;text-align:center">QR code unavailable here</p>';
  status.className = 'qr-status err';
  status.querySelector('.txt').textContent = location.protocol === 'file:'
    ? 'This page was opened as a file. Open it with Live Server (http://127.0.0.1:5500/...) or the GitHub Pages link to connect.'
    : 'Could not load the connect code. Check your internet and refresh.';
  const close = () => { overlay.hidden = true; document.body.classList.remove('qr-open'); };
  overlay.onclick = e => { if (e.target === overlay || e.target.closest('[data-qr-close]')) close(); };
}));   // pg-connect.js calls this once it knows the link state
