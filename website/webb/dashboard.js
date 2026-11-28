// Pop-ups shared by the dashboard, settings and history pages.
// Menu items (Notifications, About, Contact) and the profile picture open a pop-up.
// A menu item gets the same highlight as the active page while its pop-up is open.
// The X / arrow, the dark background or Esc closes it and the page underneath is shown again.

const overlays = document.querySelectorAll('.overlay, .dropdown');
const currentItem = document.querySelector('.menu a.active'); // this page's own menu item
let openTrigger = null;   // the menu item that opened the pop-up (if any)
let lastFocus = null;     // where focus returns to after closing

function openPopup(event) {
  event.preventDefault();
  event.stopPropagation();
  const trigger = event.currentTarget;
  const overlay = document.getElementById(trigger.dataset.popup);
  // Clicking the bell again folds the notifications back up.
  if (!overlay.hidden && overlay.classList.contains('dropdown')) { closePopups(); return; }
  closePopups();
  trigger.setAttribute('aria-expanded', 'true');
  overlay.hidden = false;
  overlay.querySelector('[role="dialog"]').focus();
  lastFocus = trigger;
  if (trigger.closest('.menu')) {
    currentItem?.classList.remove('active');
    trigger.classList.add('active');
    openTrigger = trigger;
  }
}

function closePopups() {
  overlays.forEach(overlay => (overlay.hidden = true));
  document.querySelectorAll('[data-popup][aria-expanded]').forEach(t => t.setAttribute('aria-expanded', 'false'));
  if (openTrigger && openTrigger !== currentItem) openTrigger.classList.remove('active');
  currentItem?.classList.add('active');
  openTrigger = null;
  lastFocus?.focus();
  lastFocus = null;
}

document.querySelectorAll('[data-popup]').forEach(trigger => trigger.addEventListener('click', openPopup));
document.addEventListener('click', event => { if (event.target.closest('[data-close]')) closePopups(); });
overlays.forEach(overlay => overlay.addEventListener('click', event => { if (event.target === overlay) closePopups(); }));
document.addEventListener('keydown', event => { if (event.key === 'Escape') closePopups(); });
// The notifications drop-down has no dark background: any click outside it closes it.
document.addEventListener('click', event => {
  const open = document.querySelector('.dropdown:not([hidden])');
  if (open && !open.querySelector('section').contains(event.target)) closePopups();
});

// Sidebar: fixed on the left, icons only. It opens while the cursor is on it (or after a tap on touch screens)
// and closes when the cursor leaves, the page scrolls, or you tap elsewhere. The page margin follows in CSS.
const sidebar = document.querySelector('.sidebar');
let calm = false; // true after a scroll, until the cursor moves over the sidebar again

const openSidebar = () => sidebar.classList.add('is-open');
const closeSidebar = () => sidebar.classList.remove('is-open');

sidebar.addEventListener('pointerenter', event => { if (event.pointerType === 'mouse' && !calm) openSidebar(); });
sidebar.addEventListener('pointermove', event => { if (event.pointerType === 'mouse') { calm = false; openSidebar(); } });
sidebar.addEventListener('pointerleave', event => { if (event.pointerType === 'mouse') closeSidebar(); });
window.addEventListener('scroll', () => { calm = true; closeSidebar(); }, { passive: true });

// Touch: the first tap only opens the menu; the next tap on a link follows it. Tapping elsewhere closes it.
let tappedWhileClosed = false;
document.addEventListener('pointerdown', event => {
  if (event.pointerType === 'mouse') return;
  if (sidebar.contains(event.target)) tappedWhileClosed = !sidebar.classList.contains('is-open');
  else closeSidebar();
});
sidebar.addEventListener('click', event => {
  if (!tappedWhileClosed) return;
  tappedWhileClosed = false;
  event.preventDefault();
  openSidebar();
});

// Keyboard: tabbing into the menu opens it
sidebar.addEventListener('focusin', event => { if (event.target.matches(':focus-visible')) openSidebar(); });
sidebar.addEventListener('focusout', event => { if (!sidebar.contains(event.relatedTarget)) closeSidebar(); });
