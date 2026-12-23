'use strict';
const demo = document.querySelector('[data-demo]');
if (demo) { const toggle = demo.querySelector('button[role=switch]'); const status = demo.querySelector('[data-state]'); const label = demo.querySelector('[data-source]'); toggle.addEventListener('click', () => { const on = toggle.getAttribute('aria-checked') !== 'true'; toggle.setAttribute('aria-checked', String(on)); demo.dataset.active = String(on); status.textContent = on ? 'Подмена активна' : 'Звук Spotify'; label.textContent = on ? 'Оригинальная версия' : 'Обычная версия'; }); }
for (const image of document.querySelectorAll('.shot img')) { const fallback = () => image.closest('.shot').classList.add('missing'); image.addEventListener('error',fallback); if(image.complete && image.naturalWidth===0) fallback(); }
