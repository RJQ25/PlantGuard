// Landing page "Connect": shows a QR code for the PlantGuard app to scan.
// Once the app approves it (writes webLinks/<this browser's uid>), the
// dashboard opens by itself.
//
// Not linked yet: no top bar; every [data-connect] button opens the QR.
// Linked: the glass top bar appears and the buttons open the dashboard.

import { ref, onValue } from 'https://www.gstatic.com/firebasejs/10.12.2/firebase-database.js';
import { db, ensureUser, currentUser, getLink } from './pg-firebase.js';

window.pgConnectReady = true;   // script.js checks this before showing its fallback
const buttons = document.querySelectorAll('[data-connect]');
const overlay = document.getElementById('qr-overlay');
const qrBox = document.getElementById('qr-code');
const status = document.getElementById('qr-status');
const topnav = document.getElementById('topnav');
let stopListening = null;
let linked = false;

function setStatus(text, kind = '') {
  status.className = `qr-status ${kind}`;
  status.querySelector('.txt').textContent = text;
}

function close() {
  overlay.hidden = true;
  document.body.classList.remove('qr-open');
  if (stopListening) { stopListening(); stopListening = null; }
}

async function open() {
  overlay.hidden = false;
  document.body.classList.add('qr-open');
  overlay.querySelector('[role="dialog"]').focus();
  qrBox.innerHTML = '';
  setStatus('Preparing your code…');
  try {
    const user = await ensureUser();
    // eslint-disable-next-line no-undef
    new QRCode(qrBox, {
      text: `plantguard-link:${user.uid}`,
      width: 440,
      height: 440,
      colorDark: '#17361a',
      colorLight: '#ffffff',
      correctLevel: QRCode.CorrectLevel.M,
    });
    setStatus('Waiting for the app to scan…');
    stopListening = onValue(ref(db, `webLinks/${user.uid}`), snap => {
      if (!snap.exists()) return;
      setStatus('Linked! Opening your dashboard…', 'ok');
      setTimeout(() => { location.href = 'dashboard.html'; }, 700);
    }, err => {
      console.warn(err);
      setStatus('Could not reach PlantGuard. Check your internet and try again.', 'err');
    });
  } catch (err) {
    console.warn(err);
    setStatus('Could not start. Check your internet and try again.', 'err');
  }
}

buttons.forEach(b => b.addEventListener('click', event => {
  event.preventDefault();
  if (linked) { location.href = 'dashboard.html'; return; }
  open();
}));
overlay.addEventListener('click', event => {
  if (event.target === overlay || event.target.closest('[data-qr-close]')) close();
});
document.addEventListener('keydown', event => { if (event.key === 'Escape' && !overlay.hidden) close(); });

// Already linked in this browser? Show the top bar and point the buttons at
// the dashboard instead of the QR code.
(async () => {
  const user = await currentUser();
  if (user && await getLink(user).catch(() => null)) {
    linked = true;
    document.body.classList.add('linked');
    topnav.hidden = false;
    buttons.forEach(b => {
      const label = b.querySelector('span');
      if (label) label.textContent = 'Open my dashboard';
    });
    requestAnimationFrame(() => window.pgOnScroll && window.pgOnScroll());
  } else if (location.hash === '#connect') {
    open();
  }
})();
